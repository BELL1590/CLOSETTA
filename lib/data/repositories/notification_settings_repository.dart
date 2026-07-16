import '../../config/env.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/notification_settings.dart';

/// 通知設定の取得・保存（Phase PROD-4 §10/§13）。
///
/// notification_settings は RLS（auth.uid() = user_id）で本人のみ
/// read/write 可能。行が無ければ既定値（すべて OFF）を返す。
class NotificationSettingsRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  Future<NotificationSettings> fetch() async {
    if (Env.useMock) return MockData.instance.notificationSettings;
    final row = await _db
        .from('notification_settings')
        .select()
        .eq('user_id', _uid)
        .maybeSingle();
    if (row == null) return const NotificationSettings();
    return NotificationSettings.fromMap(Map<String, dynamic>.from(row));
  }

  Future<void> save(NotificationSettings settings) async {
    if (Env.useMock) {
      MockData.instance.notificationSettings = settings;
      return;
    }
    await _db.from('notification_settings').upsert({
      'user_id': _uid,
      ...settings.toMap(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// 端末 Timezone の変更を検知して保存側へ反映する（§14）。
  Future<void> updateTimezoneIfChanged(String deviceTimezone) async {
    if (deviceTimezone.isEmpty) return;
    final current = await fetch();
    if (current.timezone == deviceTimezone) return;
    await save(current.copyWith(timezone: deviceTimezone));
  }
}
