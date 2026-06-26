/// public.users に対応するモデル
class AppUser {
  final String id;
  final String? email;
  final String? displayName;
  final String? avatarUrl;
  final List<String> stylePreferences;
  final List<String> usagePurposes;
  final List<String> frequentScenes;
  final String plan; // free | premium
  final bool onboardingCompleted;
  final String? defaultLocationId;
  final bool weatherEnabled;

  const AppUser({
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
  });

  bool get isPremium => plan == 'premium';

  factory AppUser.fromMap(Map<String, dynamic> map) {
    List<String> toStrList(dynamic v) =>
        (v is List) ? v.map((e) => e.toString()).toList() : const [];
    return AppUser(
      id: map['id'] as String,
      email: map['email'] as String?,
      displayName: map['display_name'] as String?,
      avatarUrl: map['avatar_url'] as String?,
      stylePreferences: toStrList(map['style_preferences']),
      usagePurposes: toStrList(map['usage_purposes']),
      frequentScenes: toStrList(map['frequent_scenes']),
      plan: (map['plan'] as String?) ?? 'free',
      onboardingCompleted: (map['onboarding_completed'] as bool?) ?? false,
      defaultLocationId: map['default_location_id'] as String?,
      weatherEnabled: (map['weather_enabled'] as bool?) ?? true,
    );
  }
}
