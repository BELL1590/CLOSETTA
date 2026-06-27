/// public.user_locations に対応する地域モデル
class UserLocation {
  final String id;
  final String userId;
  final String country;
  final String? prefecture;
  final String? city;
  final String? areaLabel;
  final double? latitude;
  final double? longitude;
  final String timezone;
  final bool isDefault;

  const UserLocation({
    required this.id,
    required this.userId,
    this.country = 'Japan',
    this.prefecture,
    this.city,
    this.areaLabel,
    this.latitude,
    this.longitude,
    this.timezone = 'Asia/Tokyo',
    this.isDefault = false,
  });

  String get displayName => areaLabel ?? city ?? prefecture ?? '地域未設定';

  factory UserLocation.fromMap(Map<String, dynamic> map) {
    double? toD(dynamic v) => (v is num) ? v.toDouble() : null;
    return UserLocation(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      country: (map['country'] as String?) ?? 'Japan',
      prefecture: map['prefecture'] as String?,
      city: map['city'] as String?,
      areaLabel: map['area_label'] as String?,
      latitude: toD(map['latitude']),
      longitude: toD(map['longitude']),
      timezone: (map['timezone'] as String?) ?? 'Asia/Tokyo',
      isDefault: (map['is_default'] as bool?) ?? false,
    );
  }

  factory UserLocation.fromJson(Map<String, dynamic> json) =>
      UserLocation.fromMap(json);

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'country': country,
        'prefecture': prefecture,
        'city': city,
        'area_label': areaLabel,
        'latitude': latitude,
        'longitude': longitude,
        'timezone': timezone,
        'is_default': isDefault,
      };
}
