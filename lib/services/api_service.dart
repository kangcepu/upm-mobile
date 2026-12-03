import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/storage_service.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  final String? rawBody;
  ApiException(this.statusCode, this.message, [this.rawBody]);
  @override
  String toString() => 'HTTP $statusCode: $message';
}

class NetworkException implements Exception {
  final String message;
  final String type;
  NetworkException(this.message, this.type);
  @override
  String toString() => '$type: $message';
}

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  String _baseUrl = '';
  String? _fallbackBaseUrl;
  String? _cachedToken;
  String? _preferredLoginStrategy;
  bool _preferredLoginStrategyLoaded = false;
  late final http.Client _httpClient = _buildHttpClient();
  final Map<String, String> _preferredIpv4ByHost = {};

  String get baseUrl => _baseUrl;

  void initialize(String url, {String? fallbackUrl}) {
    _baseUrl = url.replaceAll(RegExp(r'/+$'), '');
    _fallbackBaseUrl = fallbackUrl?.replaceAll(RegExp(r'/+$'), '');
    debugPrint('API initialized: $_baseUrl');
    if (_fallbackBaseUrl != null && _fallbackBaseUrl != _baseUrl) {
      debugPrint('API fallback initialized: $_fallbackBaseUrl');
    }
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');
  Uri _uriFromBase(String base, String path) =>
      Uri.parse('${base.replaceAll(RegExp(r"/+$"), "")}$path');
  bool _ok(int code) => code >= 200 && code < 300;

  String? resolveBackendUrl(String? input) {
    final raw = input?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (raw.startsWith('data:') || raw.startsWith('blob:')) return raw;

    final backendOrigin = _baseUrl.replaceAll(RegExp(r'/api/?$'), '');
    if (backendOrigin.isEmpty) return raw;

    if (raw.startsWith('//')) {
      final backend = Uri.tryParse(backendOrigin);
      if (backend == null) return raw;
      return '${backend.scheme}:$raw';
    }

    if (raw.startsWith('/')) {
      return '$backendOrigin$raw';
    }

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final source = Uri.tryParse(raw);
      final backend = Uri.tryParse(backendOrigin);
      if (source == null || backend == null) return raw;

      final sourceHost = source.host.toLowerCase();
      final sameHostDifferentPort =
          source.host == backend.host && source.port != backend.port;
      final privateOrLocal = sourceHost == 'localhost' ||
          sourceHost == '127.0.0.1' ||
          sourceHost == '::1' ||
          sourceHost.startsWith('10.') ||
          sourceHost.startsWith('192.168.') ||
          RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.').hasMatch(sourceHost);

      if (sameHostDifferentPort || privateOrLocal) {
        return source
            .replace(
              scheme: backend.scheme,
              host: backend.host,
              port: backend.hasPort ? backend.port : null,
            )
            .toString();
      }

      return raw;
    }

    return '$backendOrigin/$raw';
  }

  bool _shouldTryFailover(NetworkException e) {
    return e.type == 'TIMEOUT' ||
        e.type == 'CONNECTION_FAILED' ||
        e.type == 'DNS_LOOKUP_FAILED' ||
        e.type == 'CLIENT_ERROR';
  }

  static const Map<String, List<String>> _ipv4Hints = {
    'upm.padmoasm.com': [
      '104.21.37.100',
      '172.67.207.18',
    ],
  };

  Future<Socket> _connectSocketWithTimeout(
    dynamic host,
    int port, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final task = await Socket.startConnect(host, port);
    try {
      return await task.socket.timeout(
        timeout,
        onTimeout: () {
          task.cancel();
          throw TimeoutException('connect timeout for $host:$port', timeout);
        },
      );
    } catch (_) {
      task.cancel();
      rethrow;
    }
  }

  Future<void> _ensurePreferredLoginStrategyLoaded() async {
    if (_preferredLoginStrategyLoaded) return;
    _preferredLoginStrategyLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString('preferred_login_strategy');
      if (value != null && value.trim().isNotEmpty) {
        _preferredLoginStrategy = value.trim();
      }
    } catch (e) {
      debugPrint('API: failed loading preferred login strategy: $e');
    }
  }

  Future<void> _savePreferredLoginStrategy(String strategy) async {
    _preferredLoginStrategy = strategy;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('preferred_login_strategy', strategy);
    } catch (e) {
      debugPrint('API: failed saving preferred login strategy: $e');
    }
  }

  http.Client _buildHttpClient() {
    final rawClient =
        _createRawHttpClient(timeout: const Duration(seconds: 15));
    return IOClient(rawClient);
  }

  HttpClient _createRawHttpClient({required Duration timeout}) {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = timeout
      ..findProxy = (_) => 'DIRECT';

    client.connectionFactory = (uri, proxyHost, proxyPort) {
      return _openConnectionIpv4First(
        uri,
        proxyHost: proxyHost,
        proxyPort: proxyPort,
      );
    };

    return client;
  }

  Future<ConnectionTask<Socket>> _openConnectionIpv4First(
    Uri uri, {
    String? proxyHost,
    int? proxyPort,
  }) async {
    final isSecureDirect = uri.scheme == 'https' && proxyHost == null;
    final directHost = uri.host;
    final targetHost = proxyHost ?? directHost;
    final targetPort = proxyPort ??
        (uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80));

    final tried = <String>{};
    final candidates = <dynamic>[];

    final preferredIp = _preferredIpv4ByHost[targetHost];
    if (preferredIp != null &&
        preferredIp.isNotEmpty &&
        tried.add(preferredIp)) {
      candidates.add(InternetAddress(preferredIp));
    }

    for (final hinted in _ipv4Hints[targetHost] ?? const <String>[]) {
      if (tried.add(hinted)) {
        candidates.add(InternetAddress(hinted));
      }
    }

    try {
      final ipv4 = await InternetAddress.lookup(
        targetHost,
        type: InternetAddressType.IPv4,
      ).timeout(const Duration(seconds: 2));
      for (final addr in ipv4) {
        final ip = addr.address;
        if (tried.add(ip)) {
          candidates.add(addr);
        }
      }
    } catch (e) {
      debugPrint('API: IPv4 lookup failed for $targetHost:$targetPort => $e');
    }

    if (tried.add(targetHost)) {
      candidates.add(targetHost);
    }

    Object? lastError;
    StackTrace? lastStack;

    for (final candidate in candidates) {
      final candidateLabel = candidate is InternetAddress
          ? candidate.address
          : candidate.toString();
      try {
        final plainSocket = await _connectSocketWithTimeout(
          candidate,
          targetPort,
        );

        if (candidate is InternetAddress &&
            candidate.type == InternetAddressType.IPv4 &&
            isSecureDirect) {
          _preferredIpv4ByHost[directHost] = candidate.address;
        }

        if (!isSecureDirect) {
          return ConnectionTask.fromSocket(
            Future<Socket>.value(plainSocket),
            () => plainSocket.destroy(),
          );
        }

        final secureSocket = await SecureSocket.secure(
          plainSocket,
          host: directHost,
        ).timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            plainSocket.destroy();
            throw TimeoutException(
              'TLS handshake timeout for $candidateLabel:$targetPort',
              const Duration(seconds: 3),
            );
          },
        );

        return ConnectionTask.fromSocket(
          Future<Socket>.value(secureSocket),
          () => secureSocket.destroy(),
        );
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        debugPrint(
          'API: connect candidate failed $candidateLabel:$targetPort => $e',
        );
      }
    }

    Error.throwWithStackTrace(
      SocketException(
        'Unable to connect to $targetHost:$targetPort'
        '${lastError != null ? ' ($lastError)' : ''}',
      ),
      lastStack ?? StackTrace.current,
    );
  }

  Future<http.Response> _postWithHttpClient(
    Uri uri, {
    required Map<String, String> headers,
    String? body,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final client = _createRawHttpClient(timeout: timeout);

    try {
      final req = await client.postUrl(uri).timeout(
            timeout,
            onTimeout: () =>
                throw TimeoutException('postUrl timeout for $uri', timeout),
          );

      req.followRedirects = false;
      req.persistentConnection = false;

      headers.forEach((k, v) => req.headers.set(k, v));

      final payload = body ?? '';
      final bytes = utf8.encode(payload);
      req.contentLength = bytes.length;
      if (bytes.isNotEmpty) {
        req.add(bytes);
      }
      await req.flush().timeout(
            timeout,
            onTimeout: () =>
                throw TimeoutException('flush timeout for $uri', timeout),
          );

      final res = await req.close().timeout(
            timeout,
            onTimeout: () => throw TimeoutException(
                'request close timeout for $uri', timeout),
          );
      final resBody = await _readResponseBodyLenient(
        res,
        totalTimeout: timeout,
        idleTimeout: const Duration(seconds: 2),
      );

      final responseHeaders = <String, String>{};
      res.headers.forEach((name, values) {
        responseHeaders[name] = values.join(',');
      });

      return http.Response(
        resBody,
        res.statusCode,
        headers: responseHeaders,
        reasonPhrase: res.reasonPhrase,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _readResponseBodyLenient(
    HttpClientResponse response, {
    required Duration totalTimeout,
    Duration idleTimeout = const Duration(seconds: 2),
  }) async {
    final completer = Completer<List<int>>();
    final bytesBuilder = BytesBuilder(copy: false);
    StreamSubscription<List<int>>? subscription;
    Timer? idleTimer;
    Timer? hardTimer;
    var finished = false;

    void complete([Object? error, StackTrace? stackTrace]) {
      if (finished) return;
      finished = true;
      idleTimer?.cancel();
      hardTimer?.cancel();

      if (error != null) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
        return;
      }

      if (!completer.isCompleted) {
        completer.complete(bytesBuilder.takeBytes());
      }
    }

    void armIdleTimer() {
      idleTimer?.cancel();
      idleTimer = Timer(idleTimeout, () {
        debugPrint(
          'API: login response stream idle after ${idleTimeout.inMilliseconds}ms. Using partial body (${bytesBuilder.length} bytes).',
        );
        subscription?.cancel();
        complete();
      });
    }

    subscription = response.listen(
      (chunk) {
        bytesBuilder.add(chunk);
        armIdleTimer();
      },
      onError: (Object e, StackTrace st) {
        complete(e, st);
      },
      onDone: () {
        complete();
      },
      cancelOnError: true,
    );

    armIdleTimer();
    hardTimer = Timer(totalTimeout, () {
      debugPrint(
        'API: login response stream hard-timeout after ${totalTimeout.inMilliseconds}ms. Using partial body (${bytesBuilder.length} bytes).',
      );
      subscription?.cancel();
      complete();
    });

    final bytes = await completer.future;
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> _logLoginDiagnostics(Iterable<String?> bases) async {
    final checked = <String>{};
    for (final rawBase in bases) {
      if (rawBase == null || rawBase.trim().isEmpty) continue;
      final base = rawBase.replaceAll(RegExp(r'/+$'), '');
      if (!checked.add(base)) continue;

      final uri = _uriFromBase(base, '/login');
      final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);

      try {
        final addresses = await InternetAddress.lookup(
          uri.host,
          type: InternetAddressType.any,
        ).timeout(const Duration(seconds: 3));
        final ipv4 = addresses
            .where((a) => a.type == InternetAddressType.IPv4)
            .map((a) => a.address)
            .toList(growable: false);
        final ipv6 = addresses
            .where((a) => a.type == InternetAddressType.IPv6)
            .map((a) => a.address)
            .toList(growable: false);
        debugPrint(
          'API login DNS diagnostic: ${uri.host} ipv4=$ipv4 ipv6=$ipv6',
        );
      } catch (e) {
        debugPrint('API login DNS diagnostic failed: ${uri.host} => $e');
      }

      final tcpSw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(
          uri.host,
          port,
          timeout: const Duration(seconds: 3),
        );
        socket.destroy();
        debugPrint(
          'API login tcp diagnostic: ${uri.host}:$port OK (${tcpSw.elapsedMilliseconds}ms)',
        );
      } catch (e) {
        debugPrint(
          'API login tcp diagnostic failed: ${uri.host}:$port (${tcpSw.elapsedMilliseconds}ms) => $e',
        );
      }

      final sw = Stopwatch()..start();
      try {
        final res = await _httpClient.get(
          uri,
          headers: const {'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 5));
        debugPrint(
          'API login diagnostic: $uri status=${res.statusCode} (${sw.elapsedMilliseconds}ms)',
        );
      } catch (e) {
        debugPrint(
          'API login diagnostic failed: $uri (${sw.elapsedMilliseconds}ms) => $e',
        );
      }

      final postSw = Stopwatch()..start();
      try {
        final res = await _postWithHttpClient(
          uri,
          headers: const {
            'Accept': 'application/json',
            'Content-Type': 'application/x-www-form-urlencoded',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: '',
          timeout: const Duration(seconds: 5),
        );
        debugPrint(
          'API login POST diagnostic: $uri status=${res.statusCode} (${postSw.elapsedMilliseconds}ms)',
        );
      } catch (e) {
        debugPrint(
          'API login POST diagnostic failed: $uri (${postSw.elapsedMilliseconds}ms) => $e',
        );
      }
    }
  }

  void _promoteBaseUrl(String newBase) {
    final normalized = newBase.replaceAll(RegExp(r'/+$'), '');
    if (normalized == _baseUrl) return;

    final oldBase = _baseUrl;
    _baseUrl = normalized;
    if (_fallbackBaseUrl == null || _fallbackBaseUrl == _baseUrl) {
      _fallbackBaseUrl = oldBase;
    }

    debugPrint(
        'API failover switched base: $_baseUrl (fallback: $_fallbackBaseUrl)');
  }

  Future<String> _getToken() async {
    if (_cachedToken != null) return _cachedToken!;

    final storage = StorageService();
    _cachedToken = await storage.readToken();

    if (_cachedToken == null) {
      throw Exception('No authentication token found');
    }

    return _cachedToken!;
  }

  void setToken(String token) {
    _cachedToken = token;
  }

  void clearToken() {
    _cachedToken = null;
  }

  String _extractMessage(String body, {String fallback = 'Terjadi kesalahan'}) {
    try {
      final data = json.decode(body);
      if (data is Map) {
        return (data['message'] ?? data['error'] ?? data['detail'] ?? fallback)
            .toString();
      } else if (data is List && data.isNotEmpty) {
        return data.first.toString();
      }
    } catch (_) {}
    return fallback;
  }

  bool _isPaginationLinkMap(Map<String, dynamic> map) {
    if (map.isEmpty) return false;
    final keys = map.keys.map((k) => k.toString()).toSet();
    const allowed = {'url', 'label', 'active'};
    return keys.every(allowed.contains) && keys.contains('label');
  }

  List<Map<String, dynamic>> _extractMapList(
    dynamic decoded, {
    List<String> candidateKeys = const ['data', 'tickets', 'items', 'results'],
  }) {
    List<Map<String, dynamic>> walk(dynamic node, int depth) {
      if (node == null || depth > 6) return const [];

      if (node is List) {
        final direct = node
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final filtered = direct
            .where((m) => !_isPaginationLinkMap(m))
            .toList(growable: false);
        if (filtered.isNotEmpty) return filtered;
        if (direct.isNotEmpty && filtered.isEmpty) {
          // Only pagination-link objects found; treat as empty data list.
          return const [];
        }

        for (final item in node) {
          final nested = walk(item, depth + 1);
          if (nested.isNotEmpty) return nested;
        }
        return const [];
      }

      if (node is Map) {
        for (final key in candidateKeys) {
          if (node.containsKey(key)) {
            final value = node[key];
            final nested = walk(value, depth + 1);
            if (nested.isNotEmpty) return nested;

            // If backend explicitly provides an empty list under "data",
            // treat it as authoritative and don't fall through to meta.links.
            if (key == 'data' && value is List) return const [];
          }
        }

        for (final value in node.values) {
          final nested = walk(value, depth + 1);
          if (nested.isNotEmpty) return nested;
        }
      }

      return const [];
    }

    return walk(decoded, 0);
  }

  String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  Future<http.Response> _makeRequest(
    Future<http.Response> Function() request,
    String operation,
  ) async {
    try {
      final response = await request().timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          throw TimeoutException(
            'Request timeout untuk $operation',
            const Duration(seconds: 30),
          );
        },
      );
      return response;
    } on SocketException catch (e) {
      debugPrint('SocketException in $operation: $e');
      throw NetworkException(
        'Gagal terhubung ke server. Pastikan koneksi internet stabil.',
        'CONNECTION_FAILED',
      );
    } on TimeoutException catch (e) {
      debugPrint('TimeoutException in $operation: $e');
      throw NetworkException(
        'Request timeout. Server tidak merespons.',
        'TIMEOUT',
      );
    } on FormatException catch (e) {
      debugPrint('FormatException in $operation: $e');
      throw NetworkException(
        'Response dari server tidak valid.',
        'INVALID_RESPONSE',
      );
    } on http.ClientException catch (e) {
      debugPrint('ClientException in $operation: $e');
      if (e.message.contains('Failed host lookup')) {
        throw NetworkException(
          'Tidak dapat menemukan server. Periksa koneksi internet.',
          'DNS_LOOKUP_FAILED',
        );
      }
      throw NetworkException(
        'Koneksi ke server bermasalah: ${e.message}',
        'CLIENT_ERROR',
      );
    }
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    await _ensurePreferredLoginStrategyLoaded();

    Map<String, dynamic> parseLogin(http.Response res) {
      final data = jsonDecode(res.body);
      final token = data['access_token'];
      if (token == null || token.toString().isEmpty) {
        throw Exception('Token tidak ditemukan di response login');
      }
      setToken(token.toString());
      return {
        'token': token.toString(),
        'user': User.fromApiJson(data['user']),
      };
    }

    Future<http.Response> loginJson(String base) {
      final url = _uriFromBase(base, '/login');
      debugPrint('LOGIN[v4] (json) $url');
      return _makeRequest(
        () => _postWithHttpClient(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest',
            'Connection': 'close',
            'User-Agent': 'UPM-Mobile/1.0',
          },
          body: jsonEncode({
            'username': username,
            'email': username,
            'password': password,
          }),
          timeout: const Duration(seconds: 10),
        ),
        'login',
      );
    }

    Future<http.Response> loginJsonHttp(String base) {
      final url = _uriFromBase(base, '/login');
      debugPrint('LOGIN[v4] (json-http) $url');
      return _makeRequest(
        () => http
            .post(
              url,
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'X-Requested-With': 'XMLHttpRequest',
                'Connection': 'close',
                'User-Agent': 'UPM-Mobile/1.0',
              },
              body: jsonEncode({
                'username': username,
                'email': username,
                'password': password,
              }),
            )
            .timeout(const Duration(seconds: 12)),
        'login json http',
      );
    }

    Future<http.Response> loginForm(String base) {
      final url = _uriFromBase(base, '/login');
      debugPrint('LOGIN[v4] (form) $url');
      return _makeRequest(
        () => _postWithHttpClient(
          url,
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest',
            'Connection': 'close',
            'User-Agent': 'UPM-Mobile/1.0',
          },
          body: Uri(
            queryParameters: {
              'username': username,
              'email': username,
              'password': password,
            },
          ).query,
          timeout: const Duration(seconds: 10),
        ),
        'login form',
      );
    }

    Future<http.Response> loginFormHttp(String base) {
      final url = _uriFromBase(base, '/login');
      debugPrint('LOGIN[v4] (form-http) $url');
      return _makeRequest(
        () => _httpClient.post(
          url,
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest',
            'Connection': 'close',
            'User-Agent': 'UPM-Mobile/1.0',
          },
          body: {
            'username': username,
            'email': username,
            'password': password,
          },
        ).timeout(const Duration(seconds: 12)),
        'login form http',
      );
    }

    Future<http.Response> loginQueryPostHttp(String base) {
      final url = _uriFromBase(base, '/login').replace(
        queryParameters: {
          'username': username,
          'email': username,
          'password': password,
        },
      );
      debugPrint('LOGIN[v4] (query-post-http) $url');
      return _makeRequest(
        () => http
            .post(
              url,
              headers: {
                'Accept': 'application/json',
                'X-Requested-With': 'XMLHttpRequest',
                'Connection': 'close',
                'User-Agent': 'UPM-Mobile/1.0',
              },
              body: '',
            )
            .timeout(const Duration(seconds: 12)),
        'login query http',
      );
    }

    Future<http.Response> loginQueryPost(String base) {
      final url = _uriFromBase(base, '/login').replace(
        queryParameters: {
          'username': username,
          'email': username,
          'password': password,
        },
      );
      debugPrint('LOGIN[v4] (query-post) $url');
      return _makeRequest(
        () => _postWithHttpClient(
          url,
          headers: {
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest',
            'Connection': 'close',
            'User-Agent': 'UPM-Mobile/1.0',
          },
          body: '',
          timeout: const Duration(seconds: 10),
        ),
        'login query',
      );
    }

    Future<Map<String, dynamic>> tryBase(String base) async {
      NetworkException? lastNetworkError;
      ApiException? lastApiError;

      Future<Map<String, dynamic>?> attempt(
        String label,
        Future<http.Response> Function(String base) call,
      ) async {
        try {
          final res = await call(base);
          debugPrint('LOGIN $label -> ${res.statusCode}');
          if (_ok(res.statusCode)) {
            await _savePreferredLoginStrategy(label);
            return parseLogin(res);
          }

          lastApiError = ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Login gagal'),
            res.body,
          );
          return null;
        } on NetworkException catch (e) {
          debugPrint('LOGIN $label network failed: $e');
          lastNetworkError = e;
          return null;
        }
      }

      Future<Map<String, dynamic>?> runMatrix() async {
        // On some real devices, package:http POST can stall even when
        // HttpClient succeeds. Prefer raw HttpClient paths first.
        final matrix = <String, Future<http.Response> Function(String)>{
          'form': loginForm,
          'json': loginJson,
          'query-post': loginQueryPost,
          'form-http': loginFormHttp,
          'json-http': loginJsonHttp,
          'query-post-http': loginQueryPostHttp,
        };

        final order = <String>[
          if (_preferredLoginStrategy != null &&
              matrix.containsKey(_preferredLoginStrategy))
            _preferredLoginStrategy!,
          ...matrix.keys.where((k) => k != _preferredLoginStrategy),
        ];

        for (final label in order) {
          final result = await attempt(label, matrix[label]!);
          if (result != null) return result;
        }

        return null;
      }

      final firstPass = await runMatrix();
      if (firstPass != null) return firstPass;

      // Quick second pass for unstable mobile networks.
      if (lastNetworkError != null) {
        await Future.delayed(const Duration(milliseconds: 800));
        final secondPass = await runMatrix();
        if (secondPass != null) return secondPass;
      }

      if (lastApiError != null) throw lastApiError!;
      if (lastNetworkError != null) throw lastNetworkError!;
      throw Exception('Login gagal tanpa respons dari server');
    }

    try {
      try {
        return await tryBase(_baseUrl);
      } on NetworkException catch (e) {
        final fallback = _fallbackBaseUrl;
        if (_shouldTryFailover(e) &&
            fallback != null &&
            fallback.isNotEmpty &&
            fallback != _baseUrl) {
          debugPrint(
            'API: login primary failed ($e). Retrying with fallback: $fallback',
          );
          final result = await tryBase(fallback);
          _promoteBaseUrl(fallback);
          return result;
        }
        await _logLoginDiagnostics([_baseUrl, _fallbackBaseUrl]);
        rethrow;
      }
    } on NetworkException {
      await _logLoginDiagnostics([_baseUrl, _fallbackBaseUrl]);
      rethrow;
    } on ApiException {
      rethrow;
    } catch (e) {
      throw Exception('Login gagal: $e');
    }
  }

  Future<void> logout() async {
    try {
      final token = await _getToken();
      await _makeRequest(
        () => _httpClient.post(
          _uri('/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'logout',
      );
    } catch (e) {
      debugPrint('Logout error: $e');
    } finally {
      clearToken();
    }
  }

  Future<List<Map<String, dynamic>>> getProjects() async {
    final token = await _getToken();

    debugPrint('API: Getting projects from server');

    try {
      Future<http.Response> requestWithBase(String base) {
        return _makeRequest(
          () => _httpClient.get(
            _uriFromBase(base, '/projects'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          ),
          'get projects',
        );
      }

      http.Response res;
      try {
        res = await requestWithBase(_baseUrl);
      } on NetworkException catch (e) {
        final fallback = _fallbackBaseUrl;
        if (_shouldTryFailover(e) &&
            fallback != null &&
            fallback.isNotEmpty &&
            fallback != _baseUrl) {
          debugPrint(
            'API: getProjects primary failed ($e). Retrying with fallback: $fallback',
          );
          res = await requestWithBase(fallback);
          _promoteBaseUrl(fallback);
        } else {
          rethrow;
        }
      }

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final list = _extractMapList(decoded);
        debugPrint('API: Loaded ${list.length} projects');
        return list;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal memuat proyek'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> getProjectById(int projectId) async {
    final token = await _getToken();

    debugPrint('API: Getting project $projectId from server');

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/projects/$projectId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get project by id',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final projectData = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Loaded project $projectId');
        return projectData as Map<String, dynamic>;
      } else if (res.statusCode == 403 || res.statusCode == 404) {
        return null;
      } else {
        throw ApiException(res.statusCode, _extractMessage(res.body), res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createProject({
    required String name,
    required String prefix,
    String? description,
    int? ownerId,
    int? statusId,
    String? type,
    String? statusType,
    List<int>? userIds,
    String? userRole,
  }) async {
    final token = await _getToken();

    debugPrint('API: Creating project "$name"');

    try {
      final body = {
        'name': name,
        'prefix': prefix,
        if (description != null) 'description': description,
        if (ownerId != null) 'owner_id': ownerId,
        if (statusId != null) 'status_id': statusId,
        if (type != null) 'type': type,
        if (statusType != null) 'status_type': statusType,
        if (userIds != null && userIds.isNotEmpty) 'user_ids': userIds,
        if (userRole != null) 'user_role': userRole,
      };

      Future<http.Response> requestWithBase(String base) {
        return _makeRequest(
          () => _httpClient.post(
            _uriFromBase(base, '/projects'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          ),
          'create project',
        );
      }

      http.Response res;
      try {
        res = await requestWithBase(_baseUrl);
      } on NetworkException catch (e) {
        final fallback = _fallbackBaseUrl;
        if (_shouldTryFailover(e) &&
            fallback != null &&
            fallback.isNotEmpty &&
            fallback != _baseUrl) {
          debugPrint(
            'API: createProject "$name" primary failed ($e). Retrying with fallback: $fallback',
          );
          res = await requestWithBase(fallback);
          _promoteBaseUrl(fallback);
        } else {
          rethrow;
        }
      }

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Project created successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal membuat proyek'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateProject({
    required int projectId,
    String? name,
    String? description,
    List<int>? userIds,
    String? userRole,
  }) async {
    final token = await _getToken();

    debugPrint('API: Updating project $projectId');

    try {
      final body = {
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (userIds != null) 'user_ids': userIds,
        if (userRole != null) 'user_role': userRole,
      };

      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/projects/$projectId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'update project',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Project updated successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal update proyek'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> deleteProject(int projectId, {bool cascade = false}) async {
    final token = await _getToken();

    debugPrint('API: Deleting project $projectId (cascade: $cascade)');

    try {
      final uri = cascade
          ? _uri('/projects/$projectId?cascade=1')
          : _uri('/projects/$projectId');

      final res = await _makeRequest(
        () => _httpClient.delete(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'delete project',
      );

      if (_ok(res.statusCode) || res.statusCode == 204) {
        debugPrint('API: Project deleted successfully');
        return;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal hapus proyek'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getTickets(int projectId) async {
    final token = await _getToken();

    debugPrint('API: Getting tickets for project $projectId');

    try {
      Future<http.Response> requestWithBase(String base) {
        return _makeRequest(
          () => _httpClient.get(
            _uriFromBase(base, '/projects/$projectId/tickets'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          ),
          'get tickets',
        );
      }

      http.Response res;
      try {
        res = await requestWithBase(_baseUrl);
      } on NetworkException catch (e) {
        final fallback = _fallbackBaseUrl;
        if (_shouldTryFailover(e) &&
            fallback != null &&
            fallback.isNotEmpty &&
            fallback != _baseUrl) {
          debugPrint(
            'API: getTickets project=$projectId primary failed ($e). Retrying with fallback: $fallback',
          );
          res = await requestWithBase(fallback);
          _promoteBaseUrl(fallback);
        } else {
          rethrow;
        }
      }

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final list = _extractMapList(decoded);
        if (list.isEmpty) {
          final preview = res.body.length > 500
              ? '${res.body.substring(0, 500)}...'
              : res.body;
          debugPrint(
              'API: getTickets parsed empty list. Raw preview: $preview');
        }
        debugPrint('API: Loaded ${list.length} tickets');
        return list;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal memuat tickets'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getMyTickets() async {
    final token = await _getToken();

    debugPrint('API: Getting my assigned tickets');

    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    // Compatibility:
    // - old backend: /my-tickets
    // - current backend route sample: /me/tickets
    final candidates = ['/my-tickets', '/me/tickets'];
    http.Response? lastResponse;

    try {
      for (final path in candidates) {
        final res = await _makeRequest(
          () => _httpClient.get(_uri(path), headers: headers),
          'get my tickets',
        );
        lastResponse = res;

        if (_ok(res.statusCode)) {
          final decoded = jsonDecode(res.body);
          final list = _extractMapList(decoded);
          debugPrint('API: Loaded ${list.length} my tickets via $path');
          return list;
        }

        // stop trying alternative paths if auth is invalid
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Unauthorized'),
            res.body,
          );
        }
      }

      if (lastResponse != null) {
        throw ApiException(
          lastResponse.statusCode,
          _extractMessage(lastResponse.body, fallback: 'Gagal memuat tickets'),
          lastResponse.body,
        );
      }
      throw Exception('No my tickets endpoint matched');
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getTicketDetails(int ticketId) async {
    final token = await _getToken();

    debugPrint('API: Getting ticket $ticketId details');

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/tickets/$ticketId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get ticket details',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        debugPrint('✅ API Response decoded successfully');
        // Return full response (dengan key 'data' jika ada)
        return decoded as Map<String, dynamic>;
      } else if (res.statusCode == 404) {
        throw ApiException(404, 'Ticket not found');
      } else {
        throw ApiException(res.statusCode, _extractMessage(res.body), res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createTicket({
    required int projectId,
    required String name,
    String? content,
    required String priority,
    required String type,
    DateTime? estimation,
    List<int>? responsibleUserIds,
  }) async {
    final token = await _getToken();

    debugPrint('API: Creating ticket "$name" in project $projectId');

    try {
      final body = {
        'name': name,
        if (content != null) 'content': content,
        'priority': priority,
        'type': type,
        if (estimation != null) 'estimation': estimation.toIso8601String(),
        if (responsibleUserIds != null && responsibleUserIds.isNotEmpty)
          'responsible_user_ids': responsibleUserIds,
      };

      final res = await _makeRequest(
        () => _httpClient.post(
          _uri('/projects/$projectId/tickets'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'create ticket',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Ticket created successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal membuat ticket'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateTicket({
    required int ticketId,
    String? name,
    String? content,
    String? status,
    DateTime? estimation,
    List<int>? responsibleUserIds,
  }) async {
    final token = await _getToken();

    debugPrint('API: Updating ticket $ticketId');

    try {
      final body = {
        if (name != null) 'name': name,
        if (content != null) 'content': content,
        if (status != null) 'status': status,
        if (estimation != null) 'estimation': estimation.toIso8601String(),
        if (responsibleUserIds != null)
          'responsible_user_ids': responsibleUserIds,
      };

      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/tickets/$ticketId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'update ticket',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Ticket updated successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal update ticket'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> deleteTicket(int ticketId) async {
    final token = await _getToken();

    debugPrint('API: Deleting ticket $ticketId');

    try {
      final res = await _makeRequest(
        () => _httpClient.delete(
          _uri('/tickets/$ticketId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'delete ticket',
      );

      if (_ok(res.statusCode) || res.statusCode == 204) {
        debugPrint('API: Ticket deleted successfully');
        return;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal hapus ticket'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createComment({
    required int ticketId,
    required String content,
  }) async {
    final token = await _getToken();

    debugPrint('API: Creating comment for ticket $ticketId');

    try {
      final res = await _makeRequest(
        () => _httpClient.post(
          _uri('/tickets/$ticketId/comments'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'content': content}),
        ),
        'create comment',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Comment created successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal membuat comment'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createCommentWithImage({
    required int ticketId,
    required String content,
    required String imagePath,
  }) async {
    final token = await _getToken();

    debugPrint('API: Creating comment with image for ticket $ticketId');

    try {
      var request = http.MultipartRequest(
        'POST',
        _uri('/tickets/$ticketId/comments'),
      );

      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['content'] = content;

      var imageFile = await http.MultipartFile.fromPath(
        'image',
        imagePath,
        filename: imagePath.split('/').last,
      );
      request.files.add(imageFile);

      final streamedResponse = await _httpClient.send(request).timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          throw NetworkException(
              'Request timeout saat upload image', 'TIMEOUT');
        },
      );

      final res = await http.Response.fromStream(streamedResponse);

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map && decoded.containsKey('data')
            ? decoded['data']
            : decoded;
        debugPrint('API: Comment with image created successfully');
        return data as Map<String, dynamic>;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body,
                fallback: 'Gagal upload comment dengan gambar'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    } catch (e) {
      debugPrint('API: Error creating comment with image: $e');
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getComments(int ticketId,
      {int page = 1}) async {
    final token = await _getToken();

    debugPrint('API: Getting comments for ticket $ticketId (page $page)');

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/tickets/$ticketId/comments?page=$page'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get comments',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final list = _extractMapList(decoded);
        debugPrint('API: Loaded ${list.length} comments');
        return list;
      } else {
        throw ApiException(
            res.statusCode,
            _extractMessage(res.body, fallback: 'Gagal memuat comments'),
            res.body);
      }
    } on NetworkException {
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> searchUsers({String query = ''}) async {
    final token = await _getToken();

    debugPrint('API: Searching users with query: "$query"');

    final headers = {
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    final candidates = <Uri>[
      if (query.isEmpty) _uri('/users'),
      _uri('/users').replace(queryParameters: {'search': query}),
      _uri('/users').replace(queryParameters: {'q': query}),
      _uri('/users').replace(queryParameters: {'name': query}),
    ];

    http.Response? last;
    try {
      for (final url in candidates) {
        final res = await _makeRequest(
          () => _httpClient.get(url, headers: headers),
          'search users',
        );
        last = res;

        if (_ok(res.statusCode)) {
          final decoded = jsonDecode(res.body);
          final list = _extractMapList(decoded);

          var users = list;

          if (query.isNotEmpty && users.isNotEmpty) {
            users = users.where((user) {
              final name = (user['name'] ?? '').toString().toLowerCase();
              final email = (user['email'] ?? '').toString().toLowerCase();
              return name.contains(query.toLowerCase()) ||
                  email.contains(query.toLowerCase());
            }).toList();
          }

          debugPrint('API: Found ${users.length} users');
          return users;
        }
      }

      if (last != null) {
        throw ApiException(
            last.statusCode,
            _extractMessage(last.body, fallback: 'Gagal mencari user'),
            last.body);
      }
      throw Exception('Endpoint users tidak ditemukan');
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getNotifications({
    int perPage = 20,
    bool unreadOnly = false,
    int recentDays = 14,
  }) async {
    final token = await _getToken();
    final params = <String, String>{
      'per_page': perPage.toString(),
      'unread_only': unreadOnly.toString(),
      'recent_days': recentDays.toString(),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/notifications').replace(queryParameters: params),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get notifications',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return {'data': _extractMapList(decoded)};
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat inbox'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> markNotificationAsRead(
      String notificationId) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.patch(
          _uri('/notifications/$notificationId/read'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'mark notification as read',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return {'data': decoded};
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal menandai notifikasi sebagai dibaca',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> markAllNotificationsAsRead() async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.patch(
          _uri('/notifications/read-all'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'mark all notifications as read',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return {'data': decoded};
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal menandai semua notifikasi sebagai dibaca',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> updateMyPassword({
    String? currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    final token = await _getToken();
    final body = <String, dynamic>{
      'password': password,
      'password_confirmation': passwordConfirmation,
      if (currentPassword != null && currentPassword.trim().isNotEmpty)
        'current_password': currentPassword.trim(),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/me/password'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'update my password',
      );

      if (_ok(res.statusCode)) {
        return;
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memperbarui password'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateMyProfile({
    required String name,
    required String email,
    String? phoneNumber,
  }) async {
    final token = await _getToken();
    final body = <String, dynamic>{
      'name': name.trim(),
      'email': email.trim(),
      'wa': phoneNumber == null || phoneNumber.trim().isEmpty
          ? null
          : phoneNumber.trim(),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/me/profile'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'update my profile',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        throw Exception('Response profile tidak valid');
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memperbarui profile'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateMyAvatar({
    required String imagePath,
  }) async {
    final token = await _getToken();

    try {
      final request = http.MultipartRequest('POST', _uri('/me/avatar'));
      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';
      request.files.add(
        await http.MultipartFile.fromPath(
          'avatar',
          imagePath,
          filename: imagePath.split(RegExp(r'[\\/]')).last,
        ),
      );

      final streamedResponse = await _httpClient.send(request).timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          throw NetworkException(
            'Request timeout saat upload foto profile',
            'TIMEOUT',
          );
        },
      );

      final res = await http.Response.fromStream(streamedResponse);

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        return _extractUserMap(
          decoded,
          candidateKeys: const ['data', 'user'],
        );
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memperbarui foto profile'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    } catch (e) {
      debugPrint('API: Error updating avatar: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> lookupEmployee(String identifier) async {
    final token = await _getToken();
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) return null;

    final params = <String, String>{'search': trimmed, 'limit': '20'};

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/employee-directory').replace(queryParameters: params),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'lookup employee',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        final rows = _extractMapList(decoded, candidateKeys: const ['data']);
        if (rows.isEmpty) return null;

        final needle = trimmed.toLowerCase();

        bool isExactMatch(Map<String, dynamic> row) {
          final fullname = (row['fullname'] ?? '').toString().trim().toLowerCase();
          final employeecode =
              (row['employeecode'] ?? '').toString().trim().toLowerCase();
          final email = (row['email'] ?? '').toString().trim().toLowerCase();
          final mobilephone =
              (row['mobilephone'] ?? '').toString().trim().toLowerCase();
          return fullname == needle ||
              employeecode == needle ||
              email == needle ||
              mobilephone == needle;
        }

        for (final row in rows) {
          if (isExactMatch(row)) return row;
        }

        return rows.first;
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat data employee'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Map<String, dynamic> _extractUserMap(
    dynamic decoded, {
    List<String> candidateKeys = const [],
  }) {
    if (decoded is Map<String, dynamic>) {
      for (final key in candidateKeys) {
        final candidate = decoded[key];
        if (candidate is Map<String, dynamic>) {
          return candidate;
        }
      }
      return decoded;
    }
    throw Exception('Response user tidak valid');
  }

  Future<List<Map<String, dynamic>>> getMeetingLocations({
    String search = '',
  }) async {
    final token = await _getToken();
    final params = <String, String>{
      if (search.trim().isNotEmpty) 'search': search.trim(),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/meeting-locations').replace(queryParameters: params),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get meeting locations',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        return _extractMapList(decoded);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat lokasi meeting'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getGeneralSettings() async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/settings/general'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get general settings',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat pengaturan umum'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getScheduledMeetings({
    String scope = 'current',
    String status = 'active',
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    final token = await _getToken();
    final params = <String, String>{
      'scope': scope,
      'status': status,
      if (dateFrom != null) 'date_from': _dateOnly(dateFrom),
      if (dateTo != null) 'date_to': _dateOnly(dateTo),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/scheduled-meetings').replace(queryParameters: params),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get scheduled meetings',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        return _extractMapList(decoded);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal memuat scheduled meetings',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getScheduledMeeting(int meetingId) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/scheduled-meetings/$meetingId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get scheduled meeting detail',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal memuat detail scheduled meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createScheduledMeeting(
    Map<String, dynamic> payload,
  ) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.post(
          _uri('/scheduled-meetings'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        ),
        'create scheduled meeting',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal membuat scheduled meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateScheduledMeeting(
    int meetingId,
    Map<String, dynamic> payload,
  ) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/scheduled-meetings/$meetingId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        ),
        'update scheduled meeting',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal mengubah scheduled meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateScheduledMeetingAttendance(
    int meetingId,
    Map<String, dynamic> payload,
  ) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.patch(
          _uri('/scheduled-meetings/$meetingId/attendance'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        ),
        'update scheduled meeting attendance',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal menyimpan attendance meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> generateScheduledMeetings({
    int? days,
  }) async {
    final token = await _getToken();
    final body = <String, dynamic>{
      if (days != null) 'days': days,
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.post(
          _uri('/scheduled-meetings/generate'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'generate scheduled meetings',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal generate scheduled meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> deleteScheduledMeeting(int meetingId) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.delete(
          _uri('/scheduled-meetings/$meetingId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'delete scheduled meeting',
      );

      if (_ok(res.statusCode)) {
        return;
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal menonaktifkan scheduled meeting',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getContentPlannerItems({
    DateTime? focusDate,
    String view = 'month',
    int? projectId,
    int? ownerId,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final token = await _getToken();

    final params = <String, String>{
      'view': view,
      if (focusDate != null) 'focus_date': focusDate.toIso8601String(),
      if (projectId != null) 'project_id': projectId.toString(),
      if (ownerId != null) 'owner_id': ownerId.toString(),
      if (status != null && status.isNotEmpty) 'status': status,
      if (startDate != null) 'start_date': startDate.toIso8601String(),
      if (endDate != null) 'end_date': endDate.toIso8601String(),
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/content-planner/items').replace(queryParameters: params),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get content planner items',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return {'data': _extractMapList(decoded)};
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat content planner'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createContentPlannerItem({
    required int projectId,
    required String title,
    required String status,
    required DateTime plannedFor,
    int? ownerId,
    String? channel,
    String? content,
    String? contentLink,
    String? assetLink,
    String? caption,
    String? resultNote,
  }) async {
    final token = await _getToken();

    final body = {
      'project_id': projectId,
      'title': title,
      'status': status,
      'planned_for': plannedFor.toIso8601String(),
      if (ownerId != null) 'owner_id': ownerId,
      if (channel != null && channel.isNotEmpty) 'channel': channel,
      if (content != null) 'content': content,
      if (contentLink != null && contentLink.isNotEmpty)
        'content_link': contentLink,
      if (assetLink != null && assetLink.isNotEmpty) 'asset_link': assetLink,
      if (caption != null) 'caption': caption,
      if (resultNote != null) 'result_note': resultNote,
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.post(
          _uri('/content-planner/items'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'create content planner item',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal membuat item content planner',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateContentPlannerItem({
    required int itemId,
    int? projectId,
    int? ownerId,
    String? title,
    String? channel,
    String? status,
    DateTime? plannedFor,
    String? content,
    String? contentLink,
    String? assetLink,
    String? caption,
    String? resultNote,
  }) async {
    final token = await _getToken();

    final body = {
      if (projectId != null) 'project_id': projectId,
      if (ownerId != null) 'owner_id': ownerId,
      if (title != null) 'title': title,
      if (channel != null) 'channel': channel,
      if (status != null) 'status': status,
      if (plannedFor != null) 'planned_for': plannedFor.toIso8601String(),
      if (content != null) 'content': content,
      if (contentLink != null) 'content_link': contentLink,
      if (assetLink != null) 'asset_link': assetLink,
      if (caption != null) 'caption': caption,
      if (resultNote != null) 'result_note': resultNote,
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/content-planner/items/$itemId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'update content planner item',
      );

      if (_ok(res.statusCode)) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded.containsKey('data')) {
          return Map<String, dynamic>.from(decoded['data']);
        }
        return Map<String, dynamic>.from(decoded as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal mengubah item content planner',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> deleteContentPlannerItem(int itemId) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.delete(
          _uri('/content-planner/items/$itemId'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'delete content planner item',
      );

      if (_ok(res.statusCode) || res.statusCode == 204) {
        return;
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(
          res.body,
          fallback: 'Gagal menghapus item content planner',
        ),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getTicketChecklist(int ticketId) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri('/tickets/$ticketId/checklist'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'get ticket checklist',
      );

      if (_ok(res.statusCode)) {
        return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal memuat checklist ticket'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> toggleTicketChecklistItem({
    required int ticketId,
    required int lineIndex,
  }) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.patch(
          _uri('/tickets/$ticketId/checklist/toggle'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'line_index': lineIndex}),
        ),
        'toggle ticket checklist item',
      );

      if (_ok(res.statusCode)) {
        return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal update checklist'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> replaceTicketChecklist({
    required int ticketId,
    required List<Map<String, dynamic>> items,
    List<String>? notes,
  }) async {
    final token = await _getToken();
    final body = {
      'items': items
          .map((e) => {
                'text': (e['text'] ?? '').toString(),
                'checked': e['checked'] == true,
              })
          .toList(),
      if (notes != null) 'notes': notes,
    };

    try {
      final res = await _makeRequest(
        () => _httpClient.put(
          _uri('/tickets/$ticketId/checklist'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ),
        'replace ticket checklist',
      );

      if (_ok(res.statusCode)) {
        return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal menyimpan checklist'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> uploadChecklistAttachment({
    required int ticketId,
    required String itemId,
    required String filePath,
  }) async {
    final token = await _getToken();

    try {
      final request = http.MultipartRequest(
        'POST',
        _uri('/tickets/$ticketId/checklist/$itemId/attachments'),
      );
      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';
      request.files.add(await http.MultipartFile.fromPath(
        'attachment',
        filePath,
        filename: filePath.split('/').last,
      ));

      final streamedResponse = await _httpClient.send(request).timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw NetworkException(
              'Request timeout saat upload lampiran', 'TIMEOUT');
        },
      );
      final res = await http.Response.fromStream(streamedResponse);

      if (_ok(res.statusCode)) {
        return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal mengunggah lampiran'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> replaceChecklistAttachment({
    required int ticketId,
    required String itemId,
    required String attachmentId,
    required String filePath,
  }) async {
    final token = await _getToken();

    try {
      final request = http.MultipartRequest(
        'POST',
        _uri('/tickets/$ticketId/checklist/$itemId/attachments/$attachmentId'),
      );
      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';
      request.files.add(await http.MultipartFile.fromPath(
        'attachment',
        filePath,
        filename: filePath.split('/').last,
      ));

      final streamedResponse = await _httpClient.send(request).timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw NetworkException(
              'Request timeout saat mengganti lampiran', 'TIMEOUT');
        },
      );
      final res = await http.Response.fromStream(streamedResponse);

      if (_ok(res.statusCode)) {
        return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal mengganti lampiran'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<void> deleteChecklistAttachment({
    required int ticketId,
    required String itemId,
    required String attachmentId,
  }) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.delete(
          _uri(
              '/tickets/$ticketId/checklist/$itemId/attachments/$attachmentId'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
        'delete checklist attachment',
      );

      if (_ok(res.statusCode)) return;

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal menghapus lampiran'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }

  Future<List<int>> downloadChecklistAttachment({
    required int ticketId,
    required String itemId,
    required String attachmentId,
  }) async {
    final token = await _getToken();

    try {
      final res = await _makeRequest(
        () => _httpClient.get(
          _uri(
              '/tickets/$ticketId/checklist/$itemId/attachments/$attachmentId/download'),
          headers: {
            'Authorization': 'Bearer $token',
          },
        ),
        'download checklist attachment',
      );

      if (_ok(res.statusCode)) {
        return res.bodyBytes;
      }

      throw ApiException(
        res.statusCode,
        _extractMessage(res.body, fallback: 'Gagal mengunduh lampiran'),
        res.body,
      );
    } on NetworkException {
      rethrow;
    }
  }
}
