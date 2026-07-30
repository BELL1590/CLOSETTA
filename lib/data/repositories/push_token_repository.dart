import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// FCM Token の登録・解除（Phase PROD-4 §12）。
///
/// - 登録/解除は Verify JWT ON の Edge Function 経由のみ
///   （device_push_tokens はクライアントから直接 read/write できない）
/// - body に user_id は載せない（Edge が JWT から本人特定）
/// - Token をログへ出さない
class PushTokenRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  String get _platform {
    if (kIsWeb) return 'web';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'ios';
    if (defaultTargetPlatform == TargetPlatform.android) return 'android';
    return Platform.operatingSystem;
  }

  /// Token を登録/更新する（installation 単位の upsert）。成功で true。
  Future<bool> register({
    required String token,
    required String installationId,
    required String timezone,
    String? permissionStatus,
  }) async {
    if (Env.useMock || !Env.isSupabaseConfigured) return false;
    try {
      final res = await _db.functions.invoke('register-push-token', body: {
        'token': token,
        'installation_id': installationId,
        'platform': _platform,
        'timezone': timezone,
        'locale': Platform.localeName,
        if (permissionStatus != null) 'permission_status': permissionStatus,
      });
      // register 関数の HTTP status のみログ（token/JWT/メールは出さない・§9）。
      debugPrint('[push-token] register status=${res.status}');
      return true;
    } on FunctionException catch (e) {
      debugPrint('[push-token] register failed status=${e.status}');
      return false;
    } catch (_) {
      debugPrint('[push-token] register failed (unknown)');
      return false;
    }
  }

  /// この installation の Token を無効化する（logout / 通知OFF・§23）。
  Future<void> unregister({required String installationId}) async {
    if (Env.useMock || !Env.isSupabaseConfigured) return;
    try {
      await _db.functions.invoke('unregister-push-token', body: {
        'installation_id': installationId,
      });
    } catch (_) {
      // 解除失敗でも logout を止めない（サーバー側 cleanup が回収する）
      debugPrint('[push-token] unregister failed');
    }
  }
}
