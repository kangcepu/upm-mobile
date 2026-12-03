import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/theme/app_theme.dart';

class TicketDetailSheet extends StatefulWidget {
  final Ticket ticket;
  final Function(Ticket ticketToUpdate, String newStatus) onStatusChanged;

  const TicketDetailSheet({
    super.key,
    required this.ticket,
    required this.onStatusChanged,
  });

  @override
  State<TicketDetailSheet> createState() => _TicketDetailSheetState();
}

class _TicketDetailSheetState extends State<TicketDetailSheet> {
  late String _currentStatus;

  String _normalize(String? s) {
    switch ((s ?? '').toLowerCase()) {
      case 'in progress':
      case 'in_progress':
      case 'in-progress':
        return 'in progress';
      case 'done':
        return 'done';
      case 'todo':
      default:
        return 'todo';
    }
  }

  @override
  void initState() {
    super.initState();
    _currentStatus = _normalize(widget.ticket.status);
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'done':
        return const Color(0xFF48BB78);
      case 'in progress':
        return const Color(0xFFED8936);
      case 'todo':
      default:
        return const Color(0xFF4299E1);
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'done':
        return Icons.check_circle;
      case 'in progress':
        return Icons.work_outline;
      case 'todo':
      default:
        return Icons.radio_button_unchecked;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, String>> statusOptions = [
      {'value': 'todo', 'label': 'To Do'},
      {'value': 'in progress', 'label': 'In Progress'},
      {'value': 'done', 'label': 'Done'},
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag indicator
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.light.textMuted,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              
              const SizedBox(height: 20),
              
              // Title
              Text(
                widget.ticket.title,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.light.textPrimary,
                  height: 1.3,
                ),
              ),
              
              const SizedBox(height: 16),
              
              // Description
              if (widget.ticket.description != null && widget.ticket.description!.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.light.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    widget.ticket.description!,
                    style: TextStyle(
                      color: AppColors.light.textSecondary,
                      fontSize: 15,
                      height: 1.5,
                    ),
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.light.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.light.textPrimary.withOpacity(0.1)),
                  ),
                  child: Text(
                    'Tidak ada deskripsi',
                    style: TextStyle(
                      color: AppColors.light.textMuted,
                      fontSize: 15,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              
              // Deadline info
              if (widget.ticket.deadline != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: AppColors.light.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.schedule,
                        size: 18,
                        color: AppColors.light.textMuted,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Deadline',
                              style: TextStyle(
                                color: AppColors.light.textMuted,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat("EEEE, d MMMM yyyy 'pukul' HH:mm").format(widget.ticket.deadline!),
                              style: TextStyle(
                                color: AppColors.light.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              
              Divider(
                color: AppColors.light.surfaceAlt,
                height: 32,
                thickness: 1,
              ),

              // Status change section
              Text(
                'Ubah Status Tiket',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.light.textPrimary,
                  fontSize: 18,
                ),
              ),
              
              const SizedBox(height: 16),
              
              // Current status display
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppColors.light.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      _getStatusIcon(_currentStatus),
                      color: _getStatusColor(_currentStatus),
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Status saat ini:',
                      style: TextStyle(
                        color: AppColors.light.textMuted,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _currentStatus == 'in progress' ? 'In Progress' : _currentStatus[0].toUpperCase() + _currentStatus.substring(1),
                      style: TextStyle(
                        color: _getStatusColor(_currentStatus),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Status options
              Column(
                children: statusOptions.map((option) {
                  final isSelected = option['value'] == _currentStatus;
                  final isDisabled = isSelected;
                  
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: isDisabled ? null : () {
                          widget.onStatusChanged(widget.ticket, option['value']!);
                          Navigator.of(context).pop();
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isSelected 
                                ? _getStatusColor(option['value']!).withOpacity(0.1)
                                : AppColors.light.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? _getStatusColor(option['value']!)
                                  : AppColors.light.textPrimary.withOpacity(0.1),
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _getStatusIcon(option['value']!),
                                color: isSelected 
                                    ? _getStatusColor(option['value']!)
                                    : AppColors.light.textMuted,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  option['label']!,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                    color: isSelected
                                        ? _getStatusColor(option['value']!)
                                        : AppColors.light.textPrimary,
                                  ),
                                ),
                              ),
                              if (isSelected)
                                Icon(
                                  Icons.check_circle,
                                  color: _getStatusColor(option['value']!),
                                  size: 20,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              
              const SizedBox(height: 8),
              
              // Help text - Fixed: Check if any status is currently selected
              Text(
                statusOptions.any((option) => option['value'] == _currentStatus) 
                    ? 'Status saat ini' 
                    : 'Pilih status baru untuk ticket ini',
                style: TextStyle(
                  color: AppColors.light.textMuted,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}