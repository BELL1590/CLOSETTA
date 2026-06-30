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
  // 天気取得用の代表点（市区町村 lat/lon）
  final double? weatherLat;
  final double? weatherLon;
  final String? weatherLocationSource;
  final String? municipalityCode;
  // 見た目テーマ（Phase 5.24）。'standard' | 'compact' | 'soft'。未設定は standard。
  final String designTheme;
  // テーマカラー（Phase 5.24.1）。未設定は closetta_pink。
  final String themeColor;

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
    this.weatherLat,
    this.weatherLon,
    this.weatherLocationSource,
    this.municipalityCode,
    this.designTheme = 'standard',
    this.themeColor = 'closetta_pink',
  });

  bool get isPremium => plan == 'premium';

  UserProfile copyWith({
    String? plan,
    bool? onboardingCompleted,
    bool? weatherEnabled,
    String? defaultLocationId,
    String? prefecture,
    String? city,
    String? regionName,
    String? weatherArea,
    double? weatherLat,
    double? weatherLon,
    String? weatherLocationSource,
    String? municipalityCode,
    String? designTheme,
    String? themeColor,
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
      weatherEnabled: weatherEnabled ?? this.weatherEnabled,
      prefecture: prefecture ?? this.prefecture,
      city: city ?? this.city,
      regionName: regionName ?? this.regionName,
      weatherArea: weatherArea ?? this.weatherArea,
      weatherLat: weatherLat ?? this.weatherLat,
      weatherLon: weatherLon ?? this.weatherLon,
      weatherLocationSource:
          weatherLocationSource ?? this.weatherLocationSource,
      municipalityCode: municipalityCode ?? this.municipalityCode,
      designTheme: designTheme ?? this.designTheme,
      themeColor: themeColor ?? this.themeColor,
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
      weatherLat: (map['weather_lat'] as num?)?.toDouble(),
      weatherLon: (map['weather_lon'] as num?)?.toDouble(),
      weatherLocationSource: map['weather_location_source'] as String?,
      municipalityCode: map['municipality_code'] as String?,
      designTheme: (map['design_theme'] as String?) ?? 'standard',
      themeColor: (map['theme_color'] as String?) ?? 'closetta_pink',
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
        'design_theme': designTheme,
        'theme_color': themeColor,
      };
}
