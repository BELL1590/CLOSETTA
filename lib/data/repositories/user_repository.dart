import '../../config/env.dart';
import '../../core/constants/weather_constants.dart';
import '../../core/theme/app_design_theme.dart';
import '../../core/theme/app_theme_color.dart';
import '../../core/utils/auth_error_log.dart';
import '../../shared/data/japan_municipalities.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/credit_balance.dart';
import '../models/user_profile.dart';

/// users / user_locations / user_credit_balances を扱うリポジトリ
class UserRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  Future<UserProfile?> fetchCurrentProfile() async {
    if (Env.useMock) return MockData.instance.user;
    final row = await _db.from('users').select().eq('id', _uid).maybeSingle();
    if (row == null) return null;
    return UserProfile.fromMap(Map<String, dynamic>.from(row));
  }

  /// 別名（Phase3 命名）
  Future<UserProfile?> getCurrentUserProfile() => fetchCurrentProfile();

  /// 旧API（Phase 5.27 で一本化）。ensureCurrentUserProfile を使うこと。
  @Deprecated('ensureCurrentUserProfile を使う（初期値・metadata補完を含む共通初期化）')
  Future<void> createUserProfileIfNeeded() => ensureCurrentUserProfile();

  /// ログイン方式に依らない public.users の作成/更新の共通化（Phase 5.26）。
  /// auth.user.id を id とし、新規なら既定値で作成。既存は壊さず、
  /// display_name / avatar_url が空のときだけ provider metadata で補完する。
  Future<void> ensureCurrentUserProfile() async {
    if (Env.useMock) return;
    final user = SupabaseClientProvider.currentUser;
    if (user == null) return;

    try {
      final meta = user.userMetadata ?? const <String, dynamic>{};
      final metaName =
          (meta['full_name'] ?? meta['name'] ?? meta['display_name'])
              as String?;
      final metaAvatar = (meta['avatar_url'] ?? meta['picture']) as String?;

      final existing =
          await _db.from('users').select().eq('id', user.id).maybeSingle();

      if (existing == null) {
        // 新規：既定値で作成（DBデフォルトがある列も明示しておく）。
        await _db.from('users').insert({
          'id': user.id,
          'email': user.email,
          'display_name': (metaName != null && metaName.isNotEmpty)
              ? metaName
              : null,
          'avatar_url': (metaAvatar != null && metaAvatar.isNotEmpty)
              ? metaAvatar
              : null,
          'plan': 'free',
          'onboarding_completed': false,
          'theme_color': 'closetta_pink',
          'design_theme': 'standard',
        });
        await createCreditBalanceIfNeeded();
        return;
      }

      // 既存：上書きしすぎない。空の display_name / avatar_url のみ補完。
      final patch = <String, dynamic>{};
      if (((existing['display_name'] as String?) ?? '').isEmpty &&
          metaName != null &&
          metaName.isNotEmpty) {
        patch['display_name'] = metaName;
      }
      if (((existing['avatar_url'] as String?) ?? '').isEmpty &&
          metaAvatar != null &&
          metaAvatar.isNotEmpty) {
        patch['avatar_url'] = metaAvatar;
      }
      if (patch.isNotEmpty) {
        await _db.from('users').update(patch).eq('id', user.id);
      }
      await createCreditBalanceIfNeeded();
    } catch (e, st) {
      // RLS / トリガ / user_credit_balances 由来の失敗を握りつぶさず出す。
      logAuthError('[auth] ensure profile failed:', e, st);
      rethrow;
    }
  }

  /// user_credit_balances 行が無ければ作成
  Future<void> createCreditBalanceIfNeeded() async {
    if (Env.useMock) return;
    final existing = await _db
        .from('user_credit_balances')
        .select('user_id')
        .eq('user_id', _uid)
        .maybeSingle();
    if (existing != null) return;
    await _db.from('user_credit_balances').insert({'user_id': _uid});
  }

  Future<CreditBalance> getCreditBalance() async {
    if (Env.useMock) return MockData.instance.credit;
    final row = await _db
        .from('user_credit_balances')
        .select()
        .eq('user_id', _uid)
        .maybeSingle();
    if (row == null) return const CreditBalance();
    return CreditBalance.fromMap(Map<String, dynamic>.from(row));
  }

  /// プロフィール部分更新
  Future<void> updateUserProfile(Map<String, dynamic> patch) async {
    if (Env.useMock) return;
    await _db.from('users').update(patch).eq('id', _uid);
  }

  /// 見た目テーマを更新（Phase 5.24）。本人のみ・updated_at も更新。
  Future<void> updateDesignTheme(AppDesignTheme theme) async {
    if (Env.useMock) {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: theme.value);
      return;
    }
    await _db.from('users').update({
      'design_theme': theme.value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', _uid);
  }

  /// テーマカラーを更新（Phase 5.24.1）。本人のみ・updated_at も更新。
  Future<void> updateThemeColor(AppThemeColor color) async {
    if (Env.useMock) {
      MockData.instance.user =
          MockData.instance.user.copyWith(themeColor: color.value);
      return;
    }
    await _db.from('users').update({
      'theme_color': color.value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', _uid);
  }

  /// プラン切替スタブ（mock モード専用・Phase 5.28 で本番経路から排除）。
  /// 本番 plan 更新はストア課金 Webhook（service_role）のみ。
  /// クライアント JWT からの plan 変更は DB トリガでも拒否される（0014）。
  Future<void> updatePlanMock(String plan) async {
    if (Env.useMock) {
      MockData.instance.user = MockData.instance.user.copyWith(plan: plan);
      return;
    }
    throw UnsupportedError(
        'plan はクライアントから変更できません（課金Webhook側で更新）');
  }

  /// 退会・アカウント削除（Phase 5.28）。
  /// Edge Function delete-account が JWT の本人を対象に
  /// Storage 画像 → public テーブル → auth user の順で削除する。
  /// クライアントから user_id は渡さない。
  Future<void> requestAccountDeletion() async {
    if (Env.useMock) return; // mock は削除対象なし（呼び出し側で signOut のみ）
    try {
      await _db.functions.invoke('delete-account', body: const {});
    } catch (e, st) {
      logAuthError('[account] delete failed:', e, st);
      rethrow;
    }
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

  /// 地域を public.users に保存し、オンボーディング完了にする（§8）。
  /// region_name = 都道府県+市区町村、weather_area = 市区町村（無ければ都道府県）。
  Future<void> saveRegionAndComplete({
    required String prefecture,
    String? city,
  }) async {
    final regionName = '$prefecture${city ?? ''}';
    final loc = JapanMunicipalities.find(prefecture, city);
    if (Env.useMock) {
      MockData.instance.user = MockData.instance.user.copyWith(
        onboardingCompleted: true,
        weatherEnabled: true,
        prefecture: prefecture,
        city: city,
        regionName: regionName,
        weatherArea: (city != null && city.isNotEmpty) ? city : prefecture,
        weatherLat: loc?.lat,
        weatherLon: loc?.lon,
        weatherLocationSource: loc != null ? 'municipality_office' : null,
        municipalityCode: loc?.code,
      );
      return;
    }
    await _db.from('users').update({
      'prefecture': prefecture,
      'city': city,
      'region_name': regionName,
      'weather_area': (city != null && city.isNotEmpty) ? city : prefecture,
      'weather_lat': loc?.lat,
      'weather_lon': loc?.lon,
      'weather_location_source': loc != null ? 'municipality_office' : null,
      'municipality_code': loc?.code,
      // 天気はデフォルトON（ユーザーが明示OFFにしない限り）
      'weather_enabled': true,
      'onboarding_completed': true,
      'onboarding_completed_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', _uid);
  }

  /// 設定からの地域変更。onboarding_completed 等は変更しない（§12/§13）。
  /// region_name = 都道府県+市区町村、weather_area = 市区町村。
  Future<void> updateRegion({
    required String prefecture,
    required String city,
  }) async {
    final regionName = '$prefecture$city';
    final loc = JapanMunicipalities.find(prefecture, city);
    if (Env.useMock) {
      MockData.instance.user = MockData.instance.user.copyWith(
        prefecture: prefecture,
        city: city,
        regionName: regionName,
        weatherArea: city,
        weatherEnabled: true,
        weatherLat: loc?.lat,
        weatherLon: loc?.lon,
        weatherLocationSource: loc != null ? 'municipality_office' : null,
        municipalityCode: loc?.code,
      );
      return;
    }
    await _db.from('users').update({
      'prefecture': prefecture,
      'city': city,
      'region_name': regionName,
      'weather_area': city,
      'weather_lat': loc?.lat,
      'weather_lon': loc?.lon,
      'weather_location_source': loc != null ? 'municipality_office' : null,
      'municipality_code': loc?.code,
      // 地域変更時も天気はON扱いに戻す（明示OFFのトグルは別操作で尊重）
      'weather_enabled': true,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', _uid);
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
