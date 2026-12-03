import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/models/project_model.dart';
import 'package:upm/screens/login_screen.dart';
import 'package:upm/screens/ticket_board_screen.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/services/api_service.dart'; // ✅ Add for server fetch
import 'package:upm/services/storage_service.dart';
import 'package:upm/widgets/project_card_dark.dart';
import 'package:upm/widgets/add_project_sheet.dart';
import 'package:upm/widgets/edit_project_sheet.dart';
import 'package:upm/widgets/loading_overlay.dart';
import 'package:upm/screens/profile_screen.dart';
import 'package:upm/screens/my_tickets_screen.dart';
import 'package:upm/screens/content_planner_screen.dart';
import 'package:upm/screens/inbox_screen.dart';
import 'package:upm/services/in_app_update_service.dart';
import 'package:upm/repositories/project_repository.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/screens/scheduled_meetings_screen.dart';
import 'package:upm/utils/permissions.dart';

enum _ProjectFilter { all, active, attention, completed }

enum _ProjectSort { recentlyUpdated, name, progress }

class ProjectListScreen extends StatefulWidget {
  final String token;
  final int userId;

  const ProjectListScreen(
      {super.key, required this.token, required this.userId});

  @override
  State<ProjectListScreen> createState() => _ProjectListScreenState();
}

class _ProjectListScreenState extends State<ProjectListScreen> {
  final _syncService = SyncService.instance;
  final _auth = AuthService();
  final _api = ApiService(); // ✅ Add for server fetch
  final _storage = StorageService();
  final _projectRepo = ProjectRepository();
  final _searchController = TextEditingController();

  List<Project> _projects = [];
  final Map<int, double> _progress = {};
  final Map<int, bool> _progressLoading = {};
  final Map<int, int> _ticketCounts = {}; // ✅ TAMBAH INI
  bool _isLoading = true;
  String? _errorMessage;
  bool _isSyncing = false;
  StreamSubscription<SyncStatus>? _syncStatusSub;
  bool _authSyncAlertShown = false;
  int _unreadInboxCount = 0;
  String _searchQuery = '';
  _ProjectFilter _selectedFilter = _ProjectFilter.all;
  _ProjectSort _selectedSort = _ProjectSort.recentlyUpdated;

  // ✅ FIXED: Helper to get valid user ID
  int get _validUserId {
    final authUserId = _auth.currentUser?.id;
    if (authUserId != null && authUserId > 0) {
      return authUserId;
    }
    return widget.userId;
  }

  @override
  void initState() {
    super.initState();

    // ✅ DEBUG: Log user IDs
    debugPrint('═══════════════════════════════════');
    debugPrint('🎯 ProjectListScreen initialized');
    debugPrint('   widget.userId: ${widget.userId}');
    debugPrint('   _auth.currentUser?.id: ${_auth.currentUser?.id}');
    debugPrint('   _validUserId: $_validUserId');
    debugPrint('═══════════════════════════════════');
    _loadProjects();
    _loadUnreadInboxCount();

    _syncStatusSub = _syncService.syncStatusStream.listen((status) {
      if (mounted) {
        setState(() {
          _isSyncing = (status == SyncStatus.syncing);
        });

        if (status == SyncStatus.synced) {
          _authSyncAlertShown = false;
          _loadProjects();
        } else if (status == SyncStatus.error &&
            _syncService.lastSyncAuthError &&
            !_authSyncAlertShown) {
          _authSyncAlertShown = true;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _syncService.lastSyncErrorMessage ??
                    'Sesi login berakhir. Silakan login ulang.',
              ),
              backgroundColor: const Color(0xFFF56565),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      InAppUpdateService().checkForUpdate(context);
    });
  }

  @override
  void dispose() {
    _syncStatusSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  bool _needsAttention(Project project) {
    final ticketCount = _ticketCounts[project.id] ?? 0;
    final progress = _progress[project.id] ?? 0;
    final hasSyncIssue = project.isOfflineOnly ||
        project.syncStatus == SyncStatus.pending ||
        project.syncStatus == SyncStatus.conflict ||
        project.syncStatus == SyncStatus.error;
    return hasSyncIssue || (ticketCount > 0 && progress < 0.4);
  }

  List<Project> get _visibleProjects {
    final query = _searchQuery.trim().toLowerCase();
    final visible = _projects.where((project) {
      if (query.isNotEmpty &&
          !project.name.toLowerCase().contains(query) &&
          !(project.description ?? '').toLowerCase().contains(query)) {
        return false;
      }

      final ticketCount = _ticketCounts[project.id] ?? 0;
      final progress = _progress[project.id] ?? 0;
      return switch (_selectedFilter) {
        _ProjectFilter.all => true,
        _ProjectFilter.active => ticketCount == 0 || progress < 1,
        _ProjectFilter.attention => _needsAttention(project),
        _ProjectFilter.completed => ticketCount > 0 && progress >= 1,
      };
    }).toList();

    switch (_selectedSort) {
      case _ProjectSort.recentlyUpdated:
        visible.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case _ProjectSort.name:
        visible.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case _ProjectSort.progress:
        visible.sort(
            (a, b) => (_progress[b.id] ?? 0).compareTo(_progress[a.id] ?? 0));
        break;
    }
    return visible;
  }

  int _filterCount(_ProjectFilter filter) {
    return _projects.where((project) {
      final ticketCount = _ticketCounts[project.id] ?? 0;
      final progress = _progress[project.id] ?? 0;
      return switch (filter) {
        _ProjectFilter.all => true,
        _ProjectFilter.active => ticketCount == 0 || progress < 1,
        _ProjectFilter.attention => _needsAttention(project),
        _ProjectFilter.completed => ticketCount > 0 && progress >= 1,
      };
    }).length;
  }

  Future<void> _loadProjects() async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      debugPrint('🔍 Loading projects from local database...');

      final myProjects = await _syncService.getProjects();
      debugPrint('📁 Loaded ${myProjects.length} projects from local DB');

      final myTickets = await _syncService.getMyTickets();
      debugPrint('✅ Loaded ${myTickets.length} assigned tickets');

      final Map<int, int> ticketCountByProject = {};
      final Set<int> allProjectIdsFromTickets = {};

      for (var ticket in myTickets) {
        allProjectIdsFromTickets.add(ticket.projectId);
        ticketCountByProject[ticket.projectId] =
            (ticketCountByProject[ticket.projectId] ?? 0) + 1;
      }

      debugPrint(
          '📋 Projects in my tickets: ${allProjectIdsFromTickets.length}');

      final List<Project> finalProjectList = [];
      finalProjectList.addAll(myProjects);

      final myProjectIds = myProjects.map((p) => p.id).toSet();
      final otherProjectIds = allProjectIdsFromTickets
          .where((id) => !myProjectIds.contains(id))
          .toSet();

      if (otherProjectIds.isNotEmpty) {
        debugPrint(
            '🔍 Found ${otherProjectIds.length} other projects with my tickets');
        debugPrint('   IDs: $otherProjectIds');

        for (var projectId in otherProjectIds) {
          try {
            final assignedCount = ticketCountByProject[projectId] ?? 0;

            // Try local DB first
            var existingProject = await _syncService.getProjectById(projectId);
            if (existingProject == null) {
              // Fallback: sometimes ticket.projectId stores server_id from older data.
              existingProject = await _projectRepo.getProjectByServerId(
                  projectId, _validUserId);
              if (existingProject != null) {
                debugPrint(
                  '   🔁 Remapped project reference $projectId (server_id) -> local ID ${existingProject.id}',
                );
              }
            }

            // ✅ If not in local, try to fetch from server
            if (existingProject == null) {
              debugPrint(
                  '   🌐 Project $projectId not in local DB, fetching from server...');

              try {
                // Check if online
                if (await _syncService.isOnline()) {
                  final projectData = await _api.getProjectById(projectId);

                  if (projectData != null) {
                    final serverProject =
                        Project.fromApiJson(projectData, _validUserId);

                    // Save to local DB and keep the persisted object
                    // so we always use a valid local ID (never 0).
                    var savedProject =
                        await _projectRepo.insertProject(serverProject);
                    if (savedProject.id <= 0 && savedProject.serverId != null) {
                      savedProject = await _projectRepo.getProjectByServerId(
                            savedProject.serverId!,
                            _validUserId,
                          ) ??
                          savedProject;
                    }

                    existingProject = savedProject;
                    debugPrint(
                      '   ✅ Fetched & saved project: ${savedProject.name} (localId=${savedProject.id}, serverId=${savedProject.serverId})',
                    );
                  }
                }
              } catch (fetchError) {
                debugPrint('   ⚠️ Failed to fetch from server: $fetchError');
              }
            }

            if (existingProject != null && existingProject.id > 0) {
              // ✅ Add project directly
              finalProjectList.add(existingProject);

              // ✅ Track assigned ticket count separately
              _ticketCounts[existingProject.id] = assignedCount;

              debugPrint(
                  '   ✅ Added project "${existingProject.name}": $assignedCount tickets assigned to me');
            } else {
              // Fallback: Create placeholder
              finalProjectList.add(Project(
                id: projectId,
                loggedUserId: _validUserId,
                name: 'Project #$projectId',
                ticketPrefix: '',
                ownerId: _auth.currentUser?.id ?? _validUserId,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              ));
              debugPrint(
                  '   ⚠️ Added unknown project #$projectId: $assignedCount tickets (fallback)');
            }
          } catch (e) {
            // Error fetching project, pakai fallback
            finalProjectList.add(Project(
              id: projectId,
              loggedUserId: _validUserId,
              name: 'Project #$projectId',
              ticketPrefix: '',
              ownerId: _auth.currentUser?.id ?? _validUserId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ));
            debugPrint(
                '   ⚠️ Error fetching project #$projectId: $e (using fallback)');
          }
        }
      } else {
        debugPrint('✓ No other projects found');
      }

      debugPrint('🎯 Final project list: ${finalProjectList.length} projects');

      if (mounted) {
        setState(() {
          _projects = finalProjectList;
          _isLoading = false;
        });
        _kickoffProgressLoad(finalProjectList);
      }
    } catch (e) {
      debugPrint('❌ Error loading projects: $e');
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    if (await _syncService.isOnline()) {
      await _syncService.syncAll(force: true);
    }
    await _loadProjects();
    await _loadUnreadInboxCount();
    HapticFeedback.selectionClick();
  }

  Future<void> _loadUnreadInboxCount() async {
    try {
      final response = await _api.getNotifications(perPage: 1);
      final meta = response['meta'] is Map<String, dynamic>
          ? response['meta'] as Map<String, dynamic>
          : response['meta'] is Map
              ? Map<String, dynamic>.from(response['meta'] as Map)
              : const <String, dynamic>{};

      final unreadRaw = meta['unread_count'];
      final unreadCount = unreadRaw is int
          ? unreadRaw
          : int.tryParse(unreadRaw?.toString() ?? '0') ?? 0;

      if (mounted) {
        setState(() => _unreadInboxCount = unreadCount);
      }
    } catch (e) {
      debugPrint('Failed to load unread inbox count: $e');
    }
  }

  Future<void> _openInbox() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => InboxScreen(token: widget.token),
      ),
    );
    await _loadUnreadInboxCount();
  }

  Future<void> _handleLogout() async {
    await _storage.deleteToken();
    await _auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _kickoffProgressLoad(List<Project> projects) {
    for (final p in projects) {
      final progressKey = p.id;

      if (_progress.containsKey(progressKey) ||
          _progressLoading[progressKey] == true) {
        continue;
      }

      _progressLoading[progressKey] = true;

      debugPrint('Loading progress for project "${p.name}" (ID: ${p.id})');

      _syncService.getTicketsForProject(p.id).then((tickets) {
        debugPrint('Project "${p.name}": Found ${tickets.length} tickets');

        final total = tickets.length;
        final done = tickets
            .where((t) => (t.statusName ?? '').toLowerCase() == 'done')
            .length;
        final value = total == 0 ? 0.0 : done / total;

        debugPrint(
            'Project "${p.name}": $done/$total tickets done (${(value * 100).toInt()}%)');

        if (mounted) {
          setState(() {
            _progress[progressKey] = value;
            _ticketCounts[progressKey] = total; // ✅ TAMBAH INI
            _progressLoading[progressKey] = false;
          });
        }
      }).catchError((e) {
        debugPrint('Failed to load progress for project "${p.name}": $e');
        if (mounted) {
          setState(() {
            _progress[progressKey] = 0.0;
            _progressLoading[progressKey] = false;
          });
        }
      });
    }
  }

  Future<void> _showAddProjectSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.light.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return AddProjectSheet(
          token: widget.token,
          ownerName: _auth.currentUser?.name ?? 'Unknown',
          onSave: ({
            required String name,
            required String prefix,
            String? description,
            List<int>? memberUserIds,
          }) async {
            await _syncService.createProject(
              name: name,
              ticketPrefix: prefix,
              description: description,
              ownerId: _auth.currentUser?.id ?? _validUserId,
              members: memberUserIds
                  ?.map((id) => ProjectMember(
                        id: 0,
                        projectId: 0,
                        userServerId: id,
                        role: 'employee',
                        createdAt: DateTime.now(),
                      ))
                  .toList(),
            );
          },
        );
      },
    );
    await _loadProjects();
  }

  Future<void> _openEditProjectSheet(Project project) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.light.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return EditProjectSheet(
          token: widget.token,
          project: project,
          onSave: ({
            String? name,
            String? description,
            List<int>? memberUserIds,
          }) async {
            final updated = project.copyWith(
              name: name ?? project.name,
              description: description ?? project.description,
              members: memberUserIds
                  ?.map((id) => ProjectMember(
                        id: 0,
                        projectId: project.id,
                        userServerId: id,
                        role: 'employee',
                        createdAt: DateTime.now(),
                      ))
                  .toList(),
              updatedAt: DateTime.now(),
              isSynced: false,
              syncStatus: SyncStatus.pending,
            );

            await _projectRepo.updateProject(updated);

            if (await _syncService.isOnline()) {
              _syncService.syncAll();
            }
          },
        );
      },
    );
    await _loadProjects();
  }

  Future<void> _confirmAndDeleteProject(Project project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: Text('Delete Project',
            style: TextStyle(color: AppColors.light.textPrimary)),
        content: Text(
          'Are you sure you want to delete "${project.name}"?\n\nAll tickets in this project will also be deleted.',
          style: TextStyle(color: AppColors.light.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child:
                Text('Cancel', style: TextStyle(color: AppColors.light.info)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFF56565),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      HapticFeedback.heavyImpact();
      await _deleteProject(project);
    }
  }

  Future<void> _deleteProject(Project project) async {
    LoadingOverlay.show(context);
    try {
      await _syncService.deleteProject(project.id, cascade: true);
      LoadingOverlay.hide();
      if (!mounted) return;
      HapticFeedback.lightImpact();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Project "${project.name}" was deleted'),
          backgroundColor: const Color(0xFF48BB78),
        ),
      );

      await _loadProjects();
    } catch (e) {
      LoadingOverlay.hide();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  Widget _buildHeader() {
    final pendingSync = _projects.where((project) => project.needsSync).length;

    return SliverToBoxAdapter(
      child: Container(
        padding: EdgeInsets.fromLTRB(
            20, MediaQuery.of(context).padding.top + 16, 20, 12),
        color: AppColors.light.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Projects',
                        style: TextStyle(
                          color: AppColors.light.textPrimary,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (_isSyncing) ...[
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: AppColors.light.accent,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Syncing data',
                              style: TextStyle(
                                color: AppColors.light.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ] else ...[
                            Icon(
                              pendingSync > 0
                                  ? Icons.cloud_upload_outlined
                                  : Icons.cloud_done_outlined,
                              size: 15,
                              color: pendingSync > 0
                                  ? AppColors.light.warning
                                  : AppColors.light.success,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              pendingSync > 0
                                  ? '$pendingSync changes waiting to sync'
                                  : '${_projects.length} projects · synced',
                              style: TextStyle(
                                color: AppColors.light.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  onPressed: _showAddProjectSheet,
                  tooltip: 'Add project',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.light.accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(40, 40),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _openInbox,
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.light.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.light.textMuted
                                .withValues(alpha: 0.2),
                          ),
                        ),
                        child: Icon(
                          Icons.notifications_none_rounded,
                          color: AppColors.light.textSecondary,
                        ),
                      ),
                      if (_unreadInboxCount > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 20,
                              minHeight: 20,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF56565),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.light.background,
                                width: 2,
                              ),
                            ),
                            child: Text(
                              _unreadInboxCount > 99
                                  ? '99+'
                                  : '$_unreadInboxCount',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert,
                      color: AppColors.light.textSecondary),
                  color: AppColors.light.surface,
                  onSelected: (value) async {
                    switch (value) {
                      case 'refresh':
                        await _refresh();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Project list refreshed'),
                              backgroundColor: Color(0xFF48BB78),
                            ),
                          );
                        }
                        break;
                      case 'logout':
                        _handleLogout();
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'refresh',
                      child: Row(
                        children: [
                          Icon(Icons.refresh,
                              color: AppColors.light.textSecondary),
                          const SizedBox(width: 8),
                          Text('Refresh',
                              style: TextStyle(
                                  color: AppColors.light.textPrimary)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'logout',
                      child: Row(
                        children: [
                          Icon(Icons.logout,
                              color: AppColors.light.textSecondary),
                          const SizedBox(width: 8),
                          Text('Log out',
                              style: TextStyle(
                                  color: AppColors.light.textPrimary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProjectControls() {
    const filterLabels = {
      _ProjectFilter.all: 'All',
      _ProjectFilter.active: 'Active',
      _ProjectFilter.attention: 'Attention',
      _ProjectFilter.completed: 'Completed',
    };

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search projects',
                prefixIcon: const Icon(Icons.search_rounded, size: 21),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        icon: const Icon(Icons.close_rounded, size: 19),
                      ),
                fillColor: AppColors.light.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ..._ProjectFilter.values.map((filter) {
                    final selected = _selectedFilter == filter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        selected: selected,
                        showCheckmark: false,
                        label: Text(
                          '${filterLabels[filter]}  ${_filterCount(filter)}',
                        ),
                        onSelected: (_) =>
                            setState(() => _selectedFilter = filter),
                      ),
                    );
                  }),
                  PopupMenuButton<_ProjectSort>(
                    tooltip: 'Sort projects',
                    initialValue: _selectedSort,
                    onSelected: (value) =>
                        setState(() => _selectedSort = value),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _ProjectSort.recentlyUpdated,
                        child: Text('Recently updated'),
                      ),
                      PopupMenuItem(
                        value: _ProjectSort.name,
                        child: Text('Project name'),
                      ),
                      PopupMenuItem(
                        value: _ProjectSort.progress,
                        child: Text('Highest progress'),
                      ),
                    ],
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.light.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.light.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.swap_vert_rounded,
                            size: 18,
                            color: AppColors.light.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Sort',
                            style: TextStyle(
                              color: AppColors.light.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton() {
    return CustomScrollView(
      slivers: [
        _buildHeader(),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.light.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 120,
                        height: 20,
                        decoration: BoxDecoration(
                          color: AppColors.light.surfaceAlt,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        height: 8,
                        decoration: BoxDecoration(
                          color: AppColors.light.surfaceAlt,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            width: 60,
                            height: 16,
                            decoration: BoxDecoration(
                              color: AppColors.light.surfaceAlt,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: 80,
                            height: 16,
                            decoration: BoxDecoration(
                              color: AppColors.light.surfaceAlt,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
              childCount: 5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState(String message) {
    return CustomScrollView(
      slivers: [
        _buildHeader(),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline,
                    size: 48, color: AppColors.light.textMuted),
                const SizedBox(height: 16),
                Text(
                  message,
                  style: TextStyle(color: AppColors.light.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _loadProjects,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: AppColors.light.background,
      bottomNavigationBar: _buildBottomNavigation(),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppColors.light.accent,
        child: Builder(
          builder: (context) {
            if (_isLoading) {
              return _buildLoadingSkeleton();
            }
            if (_errorMessage != null) {
              return _buildErrorState(_errorMessage!);
            }

            _kickoffProgressLoad(_projects);

            if (_projects.isEmpty) {
              return CustomScrollView(
                slivers: [
                  _buildHeader(),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_open,
                              size: 48, color: AppColors.light.textMuted),
                          const SizedBox(height: 16),
                          Text('No projects yet',
                              style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 16)),
                          const SizedBox(height: 8),
                          Text('Use the + button above to create a project',
                              style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 14)),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            final projects = _visibleProjects;

            return CustomScrollView(
              slivers: [
                _buildHeader(),
                _buildProjectControls(),
                if (projects.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 46,
                              color: AppColors.light.textMuted,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'No projects found',
                              style: TextStyle(
                                color: AppColors.light.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Try another keyword or filter.',
                              style: TextStyle(
                                color: AppColors.light.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedFilter = _ProjectFilter.all;
                                });
                              },
                              child: const Text('Reset search'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    sliver: SliverList.separated(
                      itemCount: projects.length,
                      itemBuilder: (ctx, i) {
                        final p = projects[i];
                        final prog = _progress[p.id] ?? 0.0;
                        final isLoading = _progressLoading[p.id] ?? false;
                        final ticketCount =
                            _ticketCounts[p.id] ?? 0; // ✅ TAMBAH INI

                        bool isOffline = false;

                        if (p.syncStatus == SyncStatus.pending) {
                          isOffline = true;
                        } else if (p.syncStatus == SyncStatus.error) {
                          isOffline = true;
                        } else if (p.isOfflineOnly) {
                          isOffline = true;
                        }

                        return ProjectCardDark(
                          name: p.name,
                          totalTickets: ticketCount,
                          progress: prog,
                          updatedAt: p.updatedAt,
                          isLoading: isLoading,
                          isOffline: isOffline,
                          syncStatusEnum: p.syncStatus == SyncStatus.synced &&
                                  !p.isOfflineOnly
                              ? null
                              : p.syncStatus,
                          onTap: () async {
                            debugPrint(
                                'Navigating to project "${p.name}" with ID: ${p.id}');

                            final result = await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => TicketBoardScreen(
                                  projectName: p.name,
                                  projectId: p.id,
                                  token: widget.token,
                                ),
                              ),
                            );

                            if (result == true || result == null) {
                              await _loadProjects();
                            }
                          },
                          onEdit: Permissions.canEditProject
                              ? () => _openEditProjectSheet(p)
                              : null,
                          onDelete: Permissions.canDeleteProject
                              ? () => _confirmAndDeleteProject(p)
                              : null,
                        );
                      },
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomNavigation() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        border: Border(top: BorderSide(color: AppColors.light.border)),
      ),
      height: 60,
      padding: EdgeInsets.zero,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildSimpleNavItem(Icons.folder_outlined, 'Projects', true, null),
          _buildSimpleNavItem(Icons.calendar_today_outlined, 'Planner', false,
              () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ContentPlannerScreen(token: widget.token),
              ),
            );
          }),
          _buildSimpleNavItem(Icons.assignment_outlined, 'Board', false, () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MyTicketsScreen(token: widget.token),
              ),
            );
          }),
          _buildSimpleNavItem(Icons.groups_outlined, 'Meetings', false, () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const ScheduledMeetingsScreen(),
              ),
            );
          }),
          _buildSimpleNavItem(Icons.person_outline, 'Profile', false, () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSimpleNavItem(
      IconData icon, String label, bool isActive, VoidCallback? onTap) {
    final color = isActive ? AppColors.light.accent : AppColors.light.textMuted;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(isActive ? _filledVariant(icon) : icon,
                color: color, size: 22),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  IconData _filledVariant(IconData outline) {
    if (outline == Icons.folder_outlined) return Icons.folder;
    if (outline == Icons.calendar_today_outlined) return Icons.calendar_today;
    if (outline == Icons.assignment_outlined) return Icons.assignment;
    if (outline == Icons.groups_outlined) return Icons.groups;
    if (outline == Icons.person_outline) return Icons.person;
    return outline;
  }
}
