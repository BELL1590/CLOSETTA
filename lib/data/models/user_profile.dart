/// public.users に対応するユーザープロフィール
class UserProfile {
  final String id;
  final String? email;
  final String? displayName;
  final String? avatarUrl;
  final List<String> stylePreferences;
  final List<String> usagePurposes;
  final List<String> frequentScenes;
  final String plan; // 'free' | 'premium'
  final bool onboardingCompleted;
  final String? defaultLocationId;
  final bool weatherEnabled;
  // 地域（public.users の地域カラム）
  final String? prefecture;
  final String? city;
  final String? regionName;
  final String? weatherArea;

  const UserProfile({
    required this.id,
    this.email,
    this.displayName,
    this.avatarUrl,
    this.stylePreferences = const [],
    this.usagePurposes = const [],
    this.frequentScenes = const [],
    this.plan = 'free',
    this.onboardingCompleted = false,
    this.defaultLocationId,
    this.weatherEnabled = true,
    this.prefecture,
    this.city,
    this.regionName,
    this.weatherArea,
  });

  bool get isPremium => plan == 'premium';

  UserProfile copyWith({
    String? plan,
    bool? onboardingCompleted,
    String? defaultLocationId,
    String? prefecture,
    String? city,
    String? regionName,
    String? weatherArea,
  }) {
    return UserProfile(
      id: id,
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      stylePreferences: stylePreferences,
      usagePurposes: usagePurposes,
      frequentScenes: frequentScenes,
      plan: plan ?? this.plan,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      defaultLocationId: defaultLocationId ?? this.defaultLocationId,
      weatherEnabled: weatherEnabled,
      prefecture: prefecture ?? this.prefecture,
      city: city ?? this.city,
      regionName: regionName ?? this.regionName,
      weatherArea: weatherArea ?? this.weatherArea,
    );
  }

  static List<String> _strList(dynamic v) =>
      (v is List) ? v.map((e) => e.toString()).toList() : const [];

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      email: map['email'] as String?,
      displayName: map['display_name'] as String?,
      avatarUrl: map['avatar_url'] as String?,
      stylePreferences: _strList(map['style_preferences']),
      usagePurposes: _strList(map['usage_purposes']),
      frequentScenes: _strList(map['frequent_scenes']),
      plan: (map['plan'] as String?) ?? 'free',
      onboardingCompleted: (map['onboarding_completed'] as bool?) ?? false,
      defaultLocationId: map['default_location_id'] as String?,
      weatherEnabled: (map['weather_enabled'] as bool?) ?? true,
      prefecture: map['prefecture'] as String?,
      city: map['city'] as String?,
      regionName: map['region_name'] as String?,
      weatherArea: map['weather_area'] as String?,
    );
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) =>
      UserProfile.fromMap(json);

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'style_preferences': stylePreferences,
        'usage_purposes': usagePurposes,
        'frequent_scenes': frequentScenes,
        'plan': plan,
        'onboarding_completed': onboardingCompleted,
        'default_location_id': defaultLocationId,
        'weather_enabled': weatherEnabled,
        'prefecture': prefecture,
        'city': city,
        'region_name': regionName,
        'weather_area': weatherArea,
      };
}
