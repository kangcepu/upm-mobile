import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/models/project_model.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/screens/ticket_detail_page.dart';
import 'package:upm/widgets/add_ticket_sheet.dart';
import 'package:upm/widgets/ticket_card.dart';
import 'package:upm/widgets/skeleton_loader.dart';
import 'package:upm/theme/app_theme.dart';

class TicketBoardScreen extends StatefulWidget {
  final String projectName;
  final int projectId; // This is now server ID
  final String token;

  const TicketBoardScreen({
    super.key,
    required this.projectName,
    required this.projectId,
    required this.token,
  });

  @override
  State<TicketBoardScreen> createState() => _TicketBoardScreenState();
}

class _TicketBoardScreenState extends State<TicketBoardScreen> {
  final _syncService = SyncService();

  List<Ticket>? _allTickets;
  String? _error;
  bool _isLoading = true;
  bool _isRefreshing = false;

  List<Ticket> get _todoTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        // ✅ Exclude archived
        if (status == 'archived') return false;
        return status == 'todo' || status == 'pending';
      }).toList() ??
      [];

  List<Ticket> get _progressTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        // ✅ Exclude archived
        if (status == 'archived') return false;
        return status == 'inprogress' || status == 'progress';
      }).toList() ??
      [];

  List<Ticket> get _doneTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        // ✅ Exclude archived
        if (status == 'archived') return false;
        return status == 'done' || status == 'completed';
      }).toList() ??
      [];

  @override
  void initState() {
    super.initState();
    _fetchTickets();
  }

  Future<void> _updateTicketStatus(
      Ticket ticketToUpdate, String newStatus) async {
    try {
      debugPrint(
          'Updating ticket status: ID ${ticketToUpdate.id}, new status: $newStatus');

      await _syncService.updateTicket(
        ticketId: ticketToUpdate.id,
        status: newStatus,
      );

      if (!mounted) return;

      await _fetchTickets();
      if (!mounted) return;

      HapticFeedback.mediumImpact();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status changed to ${newStatus.toUpperCase()}'),
          backgroundColor: AppColors.light.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to change status: $e'),
          backgroundColor: AppColors.light.danger,
        ),
      );
    }
  }

  Future<void> _fetchTickets() async {
    if (!mounted) return;

    if (!_isRefreshing) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      debugPrint('Loading tickets for project ${widget.projectId} from server');
      final tickets = await _syncService.getTickets(widget.projectId);

      debugPrint('Loaded ${tickets.length} tickets from server');

      if (!mounted) return;
      setState(() {
        _allTickets = tickets;
        _isLoading = false;
        _isRefreshing = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('Error loading tickets: $e');

      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _handleDeleteTicket(Ticket ticket) async {
    // Show confirmation dialog first
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: LightColors.surface,
        title: const Text('Delete Ticket',
            style: TextStyle(color: LightColors.textPrimary)),
        content: Text(
          'Are you sure you want to delete "${ticket.title}"? This action cannot be undone.',
          style: const TextStyle(color: LightColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel',
                style: TextStyle(color: LightColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.light.danger),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (shouldDelete != true) return;

    try {
      // Delete ticket using server ID
      await _syncService.deleteTicket(ticket.id);

      // Refresh ticket list
      await _fetchTickets();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ticket "${ticket.title}" was deleted'),
          backgroundColor: AppColors.light.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete ticket: $e'),
          backgroundColor: AppColors.light.danger,
        ),
      );
    }
  }

  Future<void> _handleTransferTicket(Ticket ticket) async {
    try {
      // Fetch all projects
      final projects = await _syncService.getProjects();

      // Filter out current project
      final otherProjects =
          projects.where((p) => p.id != widget.projectId).toList();

      if (!mounted) return;

      if (otherProjects.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
                'There are no other projects to move this ticket to'),
            backgroundColor: AppColors.light.danger,
          ),
        );
        return;
      }

      // Show project selection dialog
      final selectedProject = await showDialog<Project>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: LightColors.surface,
          title: const Text(
            'Move Ticket',
            style: TextStyle(
                color: LightColors.textPrimary, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose a destination project:',
                  style: TextStyle(color: LightColors.textMuted, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: LightColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    ticket.title,
                    style: const TextStyle(
                      color: LightColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Destination project:',
                  style: TextStyle(color: LightColors.textMuted, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: otherProjects.length,
                    itemBuilder: (context, index) {
                      final project = otherProjects[index];
                      return Card(
                        color: LightColors.surfaceAlt,
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            project.name,
                            style: const TextStyle(
                              color: LightColors.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: project.description != null
                              ? Text(
                                  project.description!,
                                  style: const TextStyle(
                                    color: LightColors.textMuted,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          trailing: Icon(
                            Icons.arrow_forward,
                            color: AppColors.light.accent,
                          ),
                          onTap: () => Navigator.of(context).pop(project),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: LightColors.textMuted),
              ),
            ),
          ],
        ),
      );

      if (selectedProject == null) return;
      if (!mounted) return;

      // Confirm transfer
      final shouldTransfer = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: LightColors.surface,
          title: const Text('Confirm Move',
              style: TextStyle(color: LightColors.textPrimary)),
          content: RichText(
            text: TextSpan(
              style: const TextStyle(color: LightColors.textMuted),
              children: [
                const TextSpan(text: 'Move ticket "'),
                TextSpan(
                  text: ticket.title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: LightColors.textPrimary),
                ),
                const TextSpan(text: '" to project "'),
                TextSpan(
                  text: selectedProject.name,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.light.accent),
                ),
                const TextSpan(text: '"?'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel',
                  style: TextStyle(color: LightColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Move', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (shouldTransfer != true) return;

      // Perform transfer
      await _syncService.transferTicket(
        ticketId: ticket.id,
        targetProjectId: selectedProject.id,
      );

      // Refresh ticket list
      await _fetchTickets();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ticket moved to "${selectedProject.name}"'),
          backgroundColor: AppColors.light.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to move ticket: $e'),
          backgroundColor: AppColors.light.danger,
        ),
      );
    }
  }

  Future<void> _handleEditProject() async {
    // Placeholder for edit project - you can implement this later
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Project editing is coming soon'),
        backgroundColor: AppColors.light.accent,
      ),
    );
  }

  Future<void> _handleDeleteProject() async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: LightColors.surface,
        title: const Text('Delete Project',
            style: TextStyle(color: LightColors.textPrimary)),
        content: RichText(
          text: TextSpan(
            style: const TextStyle(color: LightColors.textMuted),
            children: [
              const TextSpan(text: 'Are you sure you want to delete project "'),
              TextSpan(
                text: widget.projectName,
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: LightColors.textPrimary),
              ),
              const TextSpan(
                  text:
                      '"? All tickets in this project will also be deleted. This action cannot be undone.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel',
                style: TextStyle(color: LightColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.light.danger),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (shouldDelete != true) return;

    try {
      await _syncService.deleteProject(widget.projectId, cascade: true);

      if (!mounted) return;

      // Pop back to project list
      Navigator.of(context).pop(true);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Project "${widget.projectName}" was deleted'),
          backgroundColor: AppColors.light.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete project: $e'),
          backgroundColor: AppColors.light.danger,
        ),
      );
    }
  }

  Future<void> _refreshTickets() async {
    setState(() {
      _isRefreshing = true;
    });

    await _fetchTickets();
    HapticFeedback.selectionClick();
  }

  void _handleSaveTicket({
    required String title,
    String? description,
    required String priority,
    required String type,
    DateTime? deadline,
    List<int>? responsibleUserIds, // ✅ TAMBAH INI
  }) async {
    try {
      debugPrint('Creating ticket "$title" for project ${widget.projectId}');

      await _syncService.createTicket(
        projectId: widget.projectId,
        name: title,
        content: description,
        priority: priority,
        type: type,
        estimation: deadline,
        responsibleUsers: responsibleUserIds
            ?.map((id) => TicketResponsibleUser(
                  id: 0,
                  ticketId: 0,
                  userServerId: id,
                  createdAt: DateTime.now(),
                ))
            .toList(), // ✅ TAMBAH INI
      );

      await _fetchTickets();

      if (mounted) {
        setState(() {});

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ticket "$title" was created'),
            backgroundColor: AppColors.light.success,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      debugPrint('Create ticket error: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save ticket: $e'),
            backgroundColor: AppColors.light.danger,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    }
  }

  void _showAddTicketSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      enableDrag: true,
      isDismissible: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => AddTicketSheet(
          projectId: widget.projectId,
          onSave: _handleSaveTicket,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF7FAFC),
      statusBarIconBrightness: Brightness.dark,
    ));

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: LightColors.background,
        appBar: AppBar(
          backgroundColor: LightColors.surface,
          foregroundColor: LightColors.textPrimary,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.projectName,
                style: const TextStyle(
                    color: LightColors.textPrimary,
                    fontWeight: FontWeight.w600),
              ),
              if (_allTickets != null)
                Text(
                  '${_allTickets!.length} tickets',
                  style: const TextStyle(
                      color: LightColors.textMuted, fontSize: 12),
                ),
            ],
          ),
          iconTheme: const IconThemeData(color: LightColors.textPrimary),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              Navigator.of(context).pop(true);
            },
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _refreshTickets,
              tooltip: 'Refresh',
            ),
            IconButton(
              icon: const Icon(Icons.add),
              onPressed: _showAddTicketSheet,
              tooltip: 'Add ticket',
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: LightColors.textPrimary),
              color: LightColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              onSelected: (value) {
                switch (value) {
                  case 'edit':
                    _handleEditProject();
                    break;
                  case 'delete':
                    _handleDeleteProject();
                    break;
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit, color: AppColors.light.accent, size: 20),
                      const SizedBox(width: 12),
                      const Text(
                        'Edit project',
                        style: TextStyle(color: LightColors.textPrimary),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete,
                          color: AppColors.light.danger, size: 20),
                      const SizedBox(width: 12),
                      const Text(
                        'Delete project',
                        style: TextStyle(color: LightColors.textPrimary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          bottom: TabBar(
            indicatorColor: AppColors.light.accent,
            indicatorWeight: 3,
            labelColor: AppColors.light.textPrimary,
            unselectedLabelColor: AppColors.light.textMuted,
            labelStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            tabs: [
              _buildStatusTab('To Do', _todoTickets.length),
              _buildStatusTab('In Progress', _progressTickets.length),
              _buildStatusTab('Done', _doneTickets.length),
            ],
          ),
        ),
        body: RefreshIndicator(
          onRefresh: _refreshTickets,
          color: AppColors.light.accent,
          child: _buildBody(),
        ),
      ),
    );
  }

  Tab _buildStatusTab(String label, int count) {
    return Tab(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.light.surfaceAlt,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text('$count', style: const TextStyle(fontSize: 10)),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const SkeletonCardList();
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 48,
                color: LightColors.textMuted,
              ),
              const SizedBox(height: 16),
              const Text(
                "Failed to load tickets",
                style: TextStyle(
                  color: LightColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: LightColors.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _fetchTickets,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Try Again'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LightColors.textMuted,
                      side: const BorderSide(color: LightColors.textMuted),
                    ),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_allTickets != null) {
      return _buildKanbanBoard();
    }

    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.task_alt,
            size: 48,
            color: LightColors.textMuted,
          ),
          SizedBox(height: 16),
          Text(
            "There are no tickets in this project.",
            style: TextStyle(color: LightColors.textMuted),
          ),
          SizedBox(height: 8),
          Text(
            "Tap the + button to create a ticket",
            style: TextStyle(color: LightColors.textMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }

  /// Mobile-first status board. Each status gets the full screen width, which
  /// keeps ticket content readable and avoids nested horizontal/vertical drag.
  Widget _buildKanbanBoard() {
    return TabBarView(
      children: [
        _buildTicketList(_todoTickets, 'todo'),
        _buildTicketList(_progressTickets, 'in progress'),
        _buildTicketList(_doneTickets, 'done'),
      ],
    );
  }

  Widget _buildTicketList(List<Ticket> tickets, String status) {
    if (tickets.isNotEmpty) {
      return ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        itemCount: tickets.length,
        itemBuilder: (context, index) => _buildTicketCard(tickets[index]),
      );
    }

    String emptyMessage;
    IconData emptyIcon;

    switch (status) {
      case 'todo':
        emptyMessage = 'No tickets to do';
        emptyIcon = Icons.playlist_add_check;
        break;
      case 'in progress':
        emptyMessage = 'No tickets in progress';
        emptyIcon = Icons.work_outline;
        break;
      case 'done':
      default:
        emptyMessage = 'No completed tickets yet';
        emptyIcon = Icons.task_alt;
        break;
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.55,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(emptyIcon, size: 44, color: LightColors.textMuted),
                const SizedBox(height: 12),
                Text(
                  emptyMessage,
                  style: const TextStyle(
                    color: LightColors.textMuted,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTicketCard(Ticket ticket) {
    return TicketCard(
      ticket: ticket,
      onTap: () async {
        final result = await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TicketDetailPage(
              ticketId: ticket.id,
              serverTicketId: ticket.serverId,
              ticketTitle: ticket.title,
              token: widget.token,
            ),
          ),
        );
        if (result == true) await _fetchTickets();
      },
      onStatusChange: (newStatus) => _updateTicketStatus(ticket, newStatus),
      onDelete: () => _handleDeleteTicket(ticket),
      onTransfer: () => _handleTransferTicket(ticket),
    );
  }
}
