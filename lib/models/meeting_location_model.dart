class MeetingLocation {
  final int id;
  final String name;
  final String? details;
  final bool isActive;

  const MeetingLocation({
    required this.id,
    required this.name,
    this.details,
    this.isActive = true,
  });

  factory MeetingLocation.fromJson(Map<String, dynamic> json) {
    return MeetingLocation(
      id: _asInt(json['id']) ?? 0,
      name: (json['name'] ?? '').toString(),
      details: json['details']?.toString(),
      isActive: json['is_active'] == null ? true : json['is_active'] == true,
    );
  }

  static int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }
}
