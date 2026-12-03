import 'package:flutter/foundation.dart';
import 'package:upm/repositories/project_repository.dart';
import 'package:upm/repositories/ticket_repository.dart';
import 'package:upm/services/database_helper.dart';

class IdMapper {
  static final IdMapper _instance = IdMapper._internal();
  factory IdMapper() => _instance;
  IdMapper._internal();

  final DatabaseHelper _db = DatabaseHelper.instance;
  final ProjectRepository _projectRepo = ProjectRepository();
  final TicketRepository _ticketRepo = TicketRepository();

  // Keep emergency mode available for legacy flows.
  static bool _emergencyMode = true;

  static void enableEmergencyMode() {
    _emergencyMode = true;
    debugPrint('ID mapper emergency mode enabled');
  }

  static void disableEmergencyMode() {
    _emergencyMode = false;
    debugPrint('ID mapper emergency mode disabled');
  }

  Future<int?> _currentUserId() => _db.getCurrentUserId();

  Future<int> getApiProjectId(int uiProjectId) async {
    final userId = await _currentUserId();
    if (userId == null) return uiProjectId;

    final project = await _projectRepo.getProjectById(uiProjectId, userId);
    if (project?.serverId != null) {
      return project!.serverId!;
    }

    if (_emergencyMode) return uiProjectId;

    final byServer =
        await _projectRepo.getProjectByServerId(uiProjectId, userId);
    return byServer?.serverId ?? uiProjectId;
  }

  Future<int> getApiTicketId(int uiTicketId) async {
    final userId = await _currentUserId();
    if (userId == null) return uiTicketId;

    final ticket = await _ticketRepo.getTicketById(uiTicketId, userId);
    if (ticket?.serverId != null) {
      return ticket!.serverId!;
    }

    if (_emergencyMode) return uiTicketId;

    final byServer = await _ticketRepo.getTicketByServerId(uiTicketId, userId);
    return byServer?.serverId ?? uiTicketId;
  }

  Future<int> getUiProjectId(int anyProjectId) async {
    final userId = await _currentUserId();
    if (userId == null || _emergencyMode) return anyProjectId;

    final byLocal = await _projectRepo.getProjectById(anyProjectId, userId);
    if (byLocal != null) return byLocal.id;

    final byServer =
        await _projectRepo.getProjectByServerId(anyProjectId, userId);
    if (byServer != null) return byServer.id;

    return anyProjectId;
  }

  Future<int> getUiTicketId(int anyTicketId) async {
    final userId = await _currentUserId();
    if (userId == null || _emergencyMode) return anyTicketId;

    final byLocal = await _ticketRepo.getTicketById(anyTicketId, userId);
    if (byLocal != null) return byLocal.id;

    final byServer = await _ticketRepo.getTicketByServerId(anyTicketId, userId);
    if (byServer != null) return byServer.id;

    return anyTicketId;
  }

  Future<bool> validateProjectContext(
      int projectId, String expectedName) async {
    if (_emergencyMode) return true;

    final userId = await _currentUserId();
    if (userId == null) return true;

    final project = await _projectRepo.getProjectById(projectId, userId) ??
        await _projectRepo.getProjectByServerId(projectId, userId);
    if (project == null) return true;

    final ok = project.name == expectedName;
    if (!ok) {
      debugPrint(
        'PROJECT CONTEXT mismatch: expected="$expectedName" actual="${project.name}"',
      );
    }
    return ok;
  }
}
