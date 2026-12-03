enum SyncStatus {
  synced,
  pending,
  syncing,
  conflict,
  error,
}

String syncStatusToString(SyncStatus status) {
  switch (status) {
    case SyncStatus.synced:
      return 'synced';
    case SyncStatus.pending:
      return 'pending';
    case SyncStatus.syncing:
      return 'syncing';
    case SyncStatus.conflict:
      return 'conflict';
    case SyncStatus.error:
      return 'error';
  }
}

SyncStatus stringToSyncStatus(String status) {
  switch (status.toLowerCase()) {
    case 'synced':
      return SyncStatus.synced;
    case 'pending':
      return SyncStatus.pending;
    case 'syncing':
    case 'sending': // legacy value, treat as syncing
      return SyncStatus.syncing;
    case 'conflict':
      return SyncStatus.conflict;
    case 'error':
    case 'failed': // legacy value, treat as error
      return SyncStatus.error;
    default:
      return SyncStatus.synced;
  }
}
