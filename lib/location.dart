// lib/models/location.dart

enum LocationIcon {
  home,
  work,
  recent,
  current,
  favorite,
  place,
  school,
  church,
  park,
  hospital,
  restaurant,
  shop,
  apartment,
  shopping,
  gas_station,
}

class Location {
  final String id;
  final String name;
  final String subtitle;
  final String estimatedTime;
  final LocationIcon icon;
  final double latitude;
  final double longitude;

  Location({
    required this.id,
    required this.name,
    this.subtitle = '', // Make optional with default
    this.estimatedTime = '0 min', // Make optional with default
    this.icon = LocationIcon.recent, // Make optional with default
    required this.latitude,
    required this.longitude,
  });

  factory Location.fromJson(Map<String, dynamic> json) {
    return Location(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      subtitle: json['subtitle'] ?? '',
      estimatedTime: json['estimatedTime'] ?? '0 min',
      icon: LocationIcon.values.firstWhere(
        (e) => e.toString() == json['icon'],
        orElse: () => LocationIcon.recent,
      ),
      latitude: json['latitude']?.toDouble() ?? 0.0,
      longitude: json['longitude']?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'subtitle': subtitle,
      'estimatedTime': estimatedTime,
      'icon': icon.toString(),
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  @override
  String toString() {
    return 'Location(id: $id, name: $name, subtitle: $subtitle, estimatedTime: $estimatedTime, icon: $icon, latitude: $latitude, longitude: $longitude)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Location &&
        other.id == id &&
        other.name == name &&
        other.subtitle == subtitle &&
        other.estimatedTime == estimatedTime &&
        other.icon == icon &&
        other.latitude == latitude &&
        other.longitude == longitude;
  }

  @override
  int get hashCode {
    return id.hashCode ^
        name.hashCode ^
        subtitle.hashCode ^
        estimatedTime.hashCode ^
        icon.hashCode ^
        latitude.hashCode ^
        longitude.hashCode;
  }
}