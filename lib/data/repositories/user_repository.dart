import '../../config/env.dart';
import '../../core/constants/weather_constants.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/user_profile.dart';

/// users / user_locations を扱うリポジトリ
class UserRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  Future<UserProfile?> fetchCurrentProfile() async {
    if (Env.useMock) return MockData.instance.user;
    final row = await _db.from('users').select().eq('id', _uid).maybeSingle();
    if (row == null) return null;
    return UserProfile.fromMap(Map<String, dynamic>.from(row));
  }

  Future<void> saveOnboarding({
    required List<String> usagePurposes,
    required List<String> stylePreferences,
    required List<String> frequentScenes,
    String? displayName,
  }) async {
    if (Env.useMock) return;
    await _db.from('users').update({
      'usage_purposes': usagePurposes,
      'style_preferences': stylePreferences,
      'frequent_scenes': frequentScenes,
      if (displayName != null) 'display_name': displayName,
    }).eq('id', _uid);
  }

  Future<void> completeOnboarding() async {
    if (Env.useMock) return;
    await _db.from('users').update({'onboarding_completed': true}).eq('id', _uid);
  }

  /// 地域を保存し default_location_id に紐付け（v1は単一地域）
  Future<String> saveLocation({
    required String prefecture,
    String? city,
  }) async {
    if (Env.useMock) return 'mock-loc';
    final latLon = WeatherConstants.latLonFor(prefecture);
    final areaLabel = (city != null && city.isNotEmpty) ? city : prefecture;
    final inserted = await _db
        .from('user_locations')
        .insert({
          'user_id': _uid,
          'prefecture': prefecture,
          'city': city,
          'area_label': areaLabel,
          'latitude': latLon.lat,
          'longitude': latLon.lon,
          'is_default': true,
          'location_source': 'manual',
        })
        .select('id')
        .single();
    final locationId = inserted['id'] as String;
    await _db
        .from('users')
        .update({'default_location_id': locationId}).eq('id', _uid);
    return locationId;
  }
}
