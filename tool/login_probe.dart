import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

Future<void> test(String base) async {
  final uri = Uri.parse('$base/login');
  final sw = Stopwatch()..start();
  try {
    final res = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: jsonEncode({
            'username': 'invalid',
            'email': 'invalid',
            'password': 'invalid',
          }),
        )
        .timeout(const Duration(seconds: 30));

    final body = res.body.length > 160 ? '${res.body.substring(0, 160)}...' : res.body;
    print('$base => status=${res.statusCode} time=${sw.elapsedMilliseconds}ms body=$body');
  } catch (e) {
    print('$base => ERROR ${sw.elapsedMilliseconds}ms $e');
  }
}

Future<void> main() async {
  await test('http://192.168.9.20/api');
  await test('https://upm.mesproject.id/api');
}
