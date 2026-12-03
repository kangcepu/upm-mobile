import 'package:upm/services/auth_service.dart';

/// Single source of truth for permission checks against the backend's
/// permission-string model (e.g. `ticket.delete`, `project.update`).
/// An `administrator`/`admin` role always passes, matching how the
/// backend policies treat that role.
class Permissions {
  Permissions._();

  static List<String> get _current => (AuthService().currentUser?.permissions ?? [])
      .map((e) => e.toLowerCase())
      .toList();

  static bool _isAdmin(List<String> perms) =>
      perms.contains('administrator') || perms.contains('admin');

  /// True if the current user is an administrator, or holds any of the
  /// given permission strings (case-insensitive).
  static bool has(List<String> aliases) {
    final perms = _current;
    if (_isAdmin(perms)) return true;
    final lowerAliases = aliases.map((a) => a.toLowerCase());
    return lowerAliases.any(perms.contains);
  }

  static bool get canDeleteTicket => has([
        'ticket.delete',
        'tickets.delete',
        'delete ticket',
        'delete tickets',
      ]);

  static bool get canEditTicket => has([
        'ticket.update',
        'tickets.update',
        'edit ticket',
        'edit tickets',
      ]);

  static bool get canDeleteProject => has([
        'project.delete',
        'projects.delete',
        'delete project',
        'delete projects',
      ]);

  static bool get canEditProject => has([
        'project.update',
        'projects.update',
        'edit project',
        'edit projects',
      ]);
}
