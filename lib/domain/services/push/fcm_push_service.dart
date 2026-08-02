import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../config/firebase_options_env.dart';
import '../analytics_service.dart';
import 'push_route_validator.dart';
import 'push_service.dart';

/// FCM Background Handler（Phase PROD-4 §5/§20）。
///
/// トップレベル関数 + vm:entry-point 必須（background isolate から呼ばれる）。
/// notification payload は OS が表示するため、ここでは重い処理・API呼び出し・
/// AI生成を行わない（何もしない）。
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // 意図的に no-op（表示は OS / 遷移はタップ時のみ・§20）
}

/// FCM / APNs（FCM経由）Push 実装（Phase PROD-4）。
///
/// - 初期化は1回だけ（Firebase.initializeApp → チャンネル作成 → リスナー登録）
/// - foreground は flutter_local_notifications で1回だけ表示（OS表示と重複させない）
/// - タップ時のみ Navigation（route は allowlist 検証済みのものだけ通す）
/// - Token / APNs Token / user_id はログへ出さない
class FcmPushService extends PushService {
  FcmPushService(this._analytics);

  final AnalyticsService _analytics;

  static bool _initialized = false;
  static const String _channelId = 'reminders';

  /// 通知バーの small icon（白一色・Phase UI-9 §27）。
  /// AndroidManifest の default_notification_icon と同じ drawable 名にする。
  static const String _androidNotificationIcon = 'ic_stat_closetta';

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  void Function(String route)? _onOpenRoute;
  bool _initialMessageConsumed = false;

  /// foreground 受信の重複防止（同一 messageId を1回だけ表示・§20/§22）。
  final Queue<String> _recentMessageIds = Queue<String>();
  static const int _recentMessageIdsMax = 50;

  @override
  bool get isAvailable => resolveFirebaseOptions() != null;

  @override
  Future<void> initialize(
      {required void Function(String route) onOpenRoute}) async {
    _onOpenRoute = onOpenRoute;
    final options = resolveFirebaseOptions();
    if (options == null) return; // 未設定なら何もしない（クラッシュさせない）
    if (_initialized) return; // 二重初期化なし（§5）
    _initialized = true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // iOS: foreground は OS 表示を止め、local notification で1回だけ表示する
      // （OS 表示と二重にしない・§20）。
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );

      // 通知チャンネル（Android・§18）：reminders /「リマインダー」/ 通常重要度
      const channel = AndroidNotificationChannel(
        _channelId,
        'リマインダー',
        description: 'コーデ・着用記録のリマインダー',
        importance: Importance.defaultImportance,
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);

      await _local.initialize(
        const InitializationSettings(
          // 白一色の通知アイコン（AndroidManifest の default_notification_icon
          // と同じ drawable・UI-9 §27）。
          android: AndroidInitializationSettings(_androidNotificationIcon),
          iOS: DarwinInitializationSettings(
            // 権限は PushService.requestPermission でのみ要求する（§6）
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _onLocalNotificationTapped,
      );

      // foreground 受信（§20）：type 検証 → 重複防止 → 1回だけ表示。自動遷移しない。
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);

      // background からのタップ（§20）：検証済み route のみ通知する。
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _analytics.log(AppEvents.notificationOpened);
        final route = validatePushRoute(message.data['route']);
        if (route != null) _onOpenRoute?.call(route);
      });
    } catch (_) {
      // Firebase 初期化失敗（設定不整合等）でもアプリを止めない（§5）
      _initialized = false;
    }
  }

  void _onForegroundMessage(RemoteMessage message) {
    if (!isAllowedPushType(message.data['type'])) return; // 不正payloadは無視
    final id = message.messageId;
    if (id != null) {
      if (_recentMessageIds.contains(id)) return; // 同一 message は1回だけ
      _recentMessageIds.addLast(id);
      if (_recentMessageIds.length > _recentMessageIdsMax) {
        _recentMessageIds.removeFirst();
      }
    }
    _analytics.log(AppEvents.notificationReceivedForeground);
    final title = message.notification?.title;
    final body = message.notification?.body;
    if (title == null && body == null) return;
    final route = validatePushRoute(message.data['route']);
    _local.show(
      id?.hashCode ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'リマインダー',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          icon: _androidNotificationIcon,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: route,
    );
  }

  void _onLocalNotificationTapped(NotificationResponse response) {
    // payload は表示時に検証済みだが、防御的に再検証する（§21）。
    final route = validatePushRoute(response.payload);
    if (route != null) {
      _analytics.log(AppEvents.notificationOpened);
      _onOpenRoute?.call(route);
    }
  }

  @override
  Future<PushPermissionStatus> requestPermission() async {
    if (!_initialized) return PushPermissionStatus.unavailable;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      final status = _mapStatus(settings.authorizationStatus);
      _analytics.log(status == PushPermissionStatus.granted
          ? AppEvents.notificationPermissionGranted
          : AppEvents.notificationPermissionDenied);
      return status;
    } catch (_) {
      return PushPermissionStatus.unavailable;
    }
  }

  @override
  Future<PushPermissionStatus> permissionStatus() async {
    if (!_initialized) return PushPermissionStatus.unavailable;
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      return _mapStatus(settings.authorizationStatus);
    } catch (_) {
      return PushPermissionStatus.unavailable;
    }
  }

  PushPermissionStatus _mapStatus(AuthorizationStatus status) {
    switch (status) {
      case AuthorizationStatus.authorized:
      case AuthorizationStatus.provisional:
        return PushPermissionStatus.granted;
      case AuthorizationStatus.denied:
        return PushPermissionStatus.denied;
      case AuthorizationStatus.notDetermined:
        return PushPermissionStatus.notDetermined;
    }
  }

  @override
  Future<String?> getToken() async {
    if (!_initialized) return null;
    try {
      final messaging = FirebaseMessaging.instance;
      // iOS は APNs Token 発行が初回起動・許可直後に数秒〜十数秒かかることがある。
      // backoff（1,2,4,8,8,8 秒 = 最大約30秒）で待ち、揃ってから FCM を取得する。
      // ここで揃わなくても null を返すだけ（PushController が resume / タイマーで
      // 再試行するため、一度で永久に諦めない・§1-4）。
      var apnsReady = true;
      if (Platform.isIOS) {
        apnsReady = await _waitForApnsToken(messaging);
      }
      final token = await messaging.getToken();
      // 安全な診断ログのみ（Token 実値は出さない・§8/§9）。
      debugPrint('[push] platform=${Platform.isIOS ? 'ios' : 'android'} '
          'apns_ready=$apnsReady '
          'fcm_token_present=${token != null && token.isNotEmpty}');
      return token;
    } catch (_) {
      return null; // Token 取得失敗は登録スキップ（クラッシュさせない）
    }
  }

  /// iOS の APNs Token を backoff で待つ（最大約30秒）。取得できたら true。
  Future<bool> _waitForApnsToken(FirebaseMessaging messaging) async {
    const backoffSeconds = [1, 2, 4, 8, 8, 8];
    for (var i = 0; i <= backoffSeconds.length; i++) {
      try {
        final apns = await messaging.getAPNSToken();
        if (apns != null && apns.isNotEmpty) return true;
      } catch (_) {
        return false; // 未対応環境
      }
      if (i < backoffSeconds.length) {
        await Future<void>.delayed(Duration(seconds: backoffSeconds[i]));
      }
    }
    return false;
  }

  @override
  Stream<String> get onTokenRefresh => _initialized
      ? FirebaseMessaging.instance.onTokenRefresh
      : const Stream.empty();

  @override
  Future<String?> takeInitialRoute() async {
    if (!_initialized || _initialMessageConsumed) return null;
    _initialMessageConsumed = true; // terminated 起動は1回だけ処理（§20）
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message == null) return null;
      if (!isAllowedPushType(message.data['type'])) return null;
      final route = validatePushRoute(message.data['route']);
      if (route != null) _analytics.log(AppEvents.notificationOpened);
      return route;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clearLocalState() async {
    if (!_initialized) return;
    try {
      // 端末側の FCM Token を破棄する（次ログインで新規発行・§23）。
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // 破棄失敗でも logout は続行（サーバー側は unregister 済み）
    }
  }
}
