import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/widgets/ticket_card.dart';
import 'package:upm/screens/ticket_detail_page.dart';
import 'package:upm/widgets/skeleton_loader.dart';
import 'package:upm/theme/app_theme.dart';

class MyTicketsScreen extends StatefulWidget {
  final String token;

  const MyTicketsScreen({
    super.key,
    required this.token,
  });

  @override
  State<MyTicketsScreen> createState() => _MyTicketsScreenState();
}

class _MyTicketsScreenState extends State<MyTicketsScreen>
    with SingleTickerProviderStateMixin {
  final _syncService = SyncService();

  List<Ticket>? _allTickets;
  String? _error;
  bool _isLoading = true;
  bool _isRefreshing = false;

  late TabController _tabController;

  // Computed getters for ticket lists
  List<Ticket> get _todoTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        return status == 'todo' || status == 'pending';
      }).toList() ??
      [];
  List<Ticket> get _progressTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        return status == 'inprogress' || status == 'progress';
      }).toList() ??
      [];
  List<Ticket> get _doneTickets =>
      _allTickets?.where((t) {
        final status = t.status.toLowerCase().replaceAll(' ', '');
        return status == 'done' || status == 'completed';
      }).toList() ??
      [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _fetchMyTickets();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchMyTickets() async {
    if (!mounted) return;

    if (!_isRefreshing) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      debugPrint('Loading all tickets from user projects...');

      // 1. Get all projects
      final projects = await _syncService.getProjects();
      debugPrint('Found ${projects.length} projects');

      // 2. Get all tickets from all projects
      List<Ticket> allProjectTickets = [];
      for (final project in projects) {
        try {
          final tickets = await _syncService.getTickets(project.id);
          allProjectTickets.addAll(tickets);
          debugPrint('Project "${project.name}": ${tickets.length} tickets');
        } catch (e) {
          debugPrint('Error loading tickets for project ${project.id}: $e');
        }
      }

      debugPrint(
          'Total tickets from all projects: ${allProjectTickets.length}');

      // 3. Get tickets assigned to user (might overlap with project tickets)
      final assignedTickets = await _syncService.getMyTickets();
      debugPrint('Tickets assigned to user: ${assignedTickets.length}');

      // 4. Merge: Add assigned tickets that are not already in project tickets
      final allTicketIds = allProjectTickets.map((t) => t.id).toSet();
      for (final ticket in assignedTickets) {
        if (!allTicketIds.contains(ticket.id)) {
          allProjectTickets.add(ticket);
        }
      }

      debugPrint('Final total tickets: ${allProjectTickets.length}');

      if (mounted) {
        setState(() {
          _allTickets = allProjectTickets;
          _isLoading = false;
          _isRefreshing = false;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('Error loading my tickets: $e');

      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _refreshTickets() async {
    setState(() {
      _isRefreshing = true;
    });

    await _fetchMyTickets();
    HapticFeedback.selectionClick();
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

      await _fetchMyTickets();
      if (!mounted) return;

      _tabController.animateTo(_statusToTabIndex(newStatus));

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status changed to ${newStatus.toUpperCase()}'),
          backgroundColor: const Color(0xFF48BB78),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to change status: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  int _statusToTabIndex(String status) {
    switch (status.toLowerCase()) {
      case 'todo':
        return 0;
      case 'in progress':
        return 1;
      case 'done':
        return 2;
      default:
        return _tabController.index;
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF7FAFC),
      statusBarIconBrightness: Brightness.dark,
    ));

    // Calculate total tickets (just count all tickets now)
    final totalTickets = _allTickets?.length ?? 0;

    return Scaffold(
      backgroundColor: AppColors.light.background,
      appBar: AppBar(
        backgroundColor: AppColors.light.background,
        foregroundColor: AppColors.light.textPrimary,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Board',
              style: TextStyle(
                  color: AppColors.light.textPrimary,
                  fontWeight: FontWeight.w600),
            ),
            if (!_isLoading)
              Text(
                '$totalTickets tickets across your projects',
                style: TextStyle(
                    color: AppColors.light.textSecondary, fontSize: 12),
              ),
          ],
        ),
        iconTheme: IconThemeData(color: AppColors.light.textPrimary),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.light.info,
          indicatorWeight: 3,
          labelColor: AppColors.light.textPrimary,
          unselectedLabelColor: AppColors.light.textMuted,
          labelStyle: const TextStyle(fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal),
          tabs: [
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('To Do'),
                  if (_allTickets != null) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.light.info.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_todoTickets.length}',
                        style: TextStyle(
                            fontSize: 10, color: AppColors.light.textPrimary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('In Progress'),
                  if (_allTickets != null) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFED8936).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_progressTickets.length}',
                        style: TextStyle(
                            fontSize: 10, color: AppColors.light.textPrimary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Done'),
                  if (_allTickets != null) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF48BB78).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_doneTickets.length}',
                        style: TextStyle(
                            fontSize: 10, color: AppColors.light.textPrimary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshTickets,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshTickets,
        color: AppColors.light.info,
        child: _buildBody(),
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
              Icon(
                Icons.error_outline,
                size: 48,
                color: AppColors.light.textMuted,
              ),
              const SizedBox(height: 16),
              Text(
                "Failed to load tickets",
                style: TextStyle(
                  color: AppColors.light.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: AppColors.light.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _fetchMyTickets,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.light.info,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (_allTickets != null) {
      return TabBarView(
        controller: _tabController,
        children: [
          _buildTicketList(_todoTickets, 'todo'),
          _buildTicketList(_progressTickets, 'in progress'),
          _buildTicketList(_doneTickets, 'done'),
        ],
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.task_alt,
            size: 64,
            color: AppColors.light.textMuted,
          ),
          const SizedBox(height: 16),
          Text(
            "No tickets assigned to you",
            style: TextStyle(
              color: AppColors.light.textSecondary,
              fontSize: 16,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            "Assigned tickets will appear here",
            style: TextStyle(color: AppColors.light.textMuted, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildTicketList(List<Ticket> tickets, String status) {
    if (tickets.isEmpty) {
      String emptyMessage = '';
      IconData emptyIcon = Icons.task_alt;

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
                  Icon(
                    emptyIcon,
                    size: 48,
                    color: AppColors.light.textMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    emptyMessage,
                    style: TextStyle(color: AppColors.light.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: tickets.length,
      itemBuilder: (context, index) {
        final ticket = tickets[index];

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          child: TicketCard(
            ticket: ticket,
            onTap: () async {
              debugPrint('Opening ticket "${ticket.title}" ID: ${ticket.id}');

              final result = await Navigator.of(context).push(
                PageRouteBuilder(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      TicketDetailPage(
                    ticketId: ticket.id,
                    serverTicketId: ticket.serverId,
                    ticketTitle: ticket.title,
                    token: widget.token,
                  ),
                  transitionsBuilder:
                      (context, animation, secondaryAnimation, child) {
                    const begin = Offset(1.0, 0.0);
                    const end = Offset.zero;
                    const curve = Curves.easeInOutCubic;

                    var tween = Tween(begin: begin, end: end).chain(
                      CurveTween(curve: curve),
                    );

                    var offsetAnimation = animation.drive(tween);

                    return SlideTransition(
                      position: offsetAnimation,
                      child: child,
                    );
                  },
                  transitionDuration: const Duration(milliseconds: 300),
                ),
              );

              if (result == true) {
                await _fetchMyTickets();
              }
            },
            onStatusChange: (newStatus) =>
                _updateTicketStatus(ticket, newStatus),
          ),
        );
      },
    );
  }
}
