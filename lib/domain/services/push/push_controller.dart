import 'dart:async';

import 'package:flutter_timezone/flutter_timezone.dart';

import '../../../data/models/user_profile.dart';
import '../../../data/repositories/notification_settings_repository.dart';
import '../../../data/repositories/push_token_repository.dart';
import '../analytics_service.dart';
import 'installation_id_store.dart';
import 'push_service.dart';

/// Push 通知のオーケストレーション（Phase PROD-4）。
///
/// PushService（FCM/Noop）・Token登録 Edge Function・通知設定を束ね、
/// ログイン/ログアウト/設定変更/Token更新のライフサイクルを一元管理する。
///
/// 権限 prompt は「設定で通知を ON にした時」のみ（ログイン直後に出さない・§6）。
class PushController {
  PushController({
    required PushService push,
    required PushTokenRepository tokenRepository,
    required NotificationSettingsRepository settingsRepository,
    required InstallationIdStore installationIdStore,
    required AnalyticsService analytics,
    required void Function(String route) onDeepLinkRoute,
  })  : _push = push,
        _tokens = tokenRepository,
        _settings = settingsRepository,
        _installations = installationIdStore,
        _analytics = analytics,
        _onDeepLinkRoute = onDeepLinkRoute;

  final PushService _push;
  final PushTokenRepository _tokens;
  final NotificationSettingsRepository _settings;
  final InstallationIdStore _installations;
  final AnalyticsService _analytics;
  final void Function(String route) _onDeepLinkRoute;

  bool _listenersAttached = false;
  bool _loggedIn = false;
  bool _syncedForLogin = false;
  StreamSubscription<String>? _refreshSub;

  /// 端末の IANA Timezone（取得失敗時は空文字・呼び出し側で既定を使う）。
  Future<String> deviceTimezone() async {
    try {
      final tz = await FlutterTimezone.getLocalTimezone();
      return tz.trim();
    } catch (_) {
      return '';
    }
  }

  /// ログイン/プロフィール取得後の同期（app.dart から呼ぶ）。
  ///
  /// - 受信/タップリスナー登録（1回だけ・§7）
  /// - terminated 起動の initial message をルーター準備後に1回処理（§20）
  /// - 通知 ON かつ権限許可済みなら Token 登録・Timezone 変更反映（§8/§14）
  /// - 権限 prompt はここでは出さない（§6）
  Future<void> syncOnLogin(UserProfile user) async {
    if (!_push.isAvailable) return;
    // プロフィール再取得のたびに再登録しない（1ログインにつき1回・§8）。
    if (_syncedForLogin) return;
    _syncedForLogin = true;
    if (!_listenersAttached) {
      _listenersAttached = true;
      await _push.initialize(onOpenRoute: _handleDeepLink);
      _refreshSub = _push.onTokenRefresh.listen((_) {
        _analytics.log(AppEvents.pushTokenRefreshed);
        // 更新 Token の再登録（通知 ON のユーザーのみ）
        unawaited(_registerIfEnabled());
      });
    }
    _loggedIn = true;

    // terminated → 通知タップ起動の Deep Link（認証済みになった今、1回だけ処理）
    final initialRoute = await _push.takeInitialRoute();
    if (initialRoute != null) _handleDeepLink(initialRoute);

    await _registerIfEnabled();
  }

  void _handleDeepLink(String route) {
    // 認証前は呼ばれない（syncOnLogin 後にのみリスナーが動く）。
    // route は PushService 側で allowlist 検証済み。
    if (!_loggedIn) return;
    _analytics.log(AppEvents.notificationDeepLinked);
    _onDeepLinkRoute(route);
  }

  /// 通知 ON かつ 権限許可済みのときだけ Token を登録する（§8）。
  Future<void> _registerIfEnabled() async {
    if (!_loggedIn || !_push.isAvailable) return;
    try {
      final settings = await _settings.fetch();
      if (!settings.masterEnabled) return;
      final status = await _push.permissionStatus();
      if (status != PushPermissionStatus.granted) return;
      await _registerToken(status);
      // Timezone 変更検知（§14）
      final tz = await deviceTimezone();
      if (tz.isNotEmpty && tz != settings.timezone) {
        await _settings.updateTimezoneIfChanged(tz);
      }
    } catch (_) {
      // 登録失敗でもアプリ動作を止めない（次回起動/refresh で再試行）
    }
  }

  Future<bool> _registerToken(PushPermissionStatus status) async {
    final token = await _push.getToken();
    if (token == null || token.isEmpty) return false;
    final installationId = await _installations.getOrCreate();
    var tz = await deviceTimezone();
    if (tz.isEmpty) tz = 'Asia/Tokyo';
    final ok = await _tokens.register(
      token: token,
      installationId: installationId,
      timezone: tz,
      permissionStatus: status.name,
    );
    if (ok) _analytics.log(AppEvents.pushTokenRegistered);
    return ok;
  }

  /// 設定画面「通知を受け取る」を ON にした時（§6/§13）。
  /// 権限を要求し、許可されたら Token を登録する。結果の権限状態を返す。
  Future<PushPermissionStatus> enableNotifications() async {
    if (!_push.isAvailable) return PushPermissionStatus.unavailable;
    // リスナー未登録なら先に初期化（設定画面から先に触った場合）
    if (!_listenersAttached) {
      _listenersAttached = true;
      await _push.initialize(onOpenRoute: _handleDeepLink);
    }
    final status = await _push.requestPermission();
    if (status == PushPermissionStatus.granted) {
      await _registerToken(status);
    }
    return status;
  }

  /// 通知 OFF（master OFF）にした時：この端末の Token を送信対象外にする（§13）。
  Future<void> disableNotifications() async {
    if (!_push.isAvailable) return;
    final installationId = await _installations.getOrCreate();
    await _tokens.unregister(installationId: installationId);
  }

  /// 現在の権限状態（設定画面の「端末の通知状態」表示用）。
  Future<PushPermissionStatus> permissionStatus() => _push.permissionStatus();

  /// logout / account switch（§23）。
  /// JWT が生きているうちに呼ぶこと（unregister は Verify JWT ON のため）。
  Future<void> onLogout() async {
    _loggedIn = false;
    _syncedForLogin = false;
    if (!_push.isAvailable) return;
    try {
      final installationId = await _installations.getOrCreate();
      await _tokens.unregister(installationId: installationId);
    } catch (_) {
      // 解除失敗でも logout を続行（サーバー側 cleanup が回収する）
    }
    await _push.clearLocalState();
    await _refreshSub?.cancel();
    _refreshSub = null;
    _listenersAttached = false;
  }
}
