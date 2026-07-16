import 'dart:async';

import 'package:closetta/data/models/notification_settings.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/analytics_repository.dart';
import 'package:closetta/data/repositories/notification_settings_repository.dart';
import 'package:closetta/data/repositories/push_token_repository.dart';
import 'package:closetta/domain/services/analytics_service.dart';
import 'package:closetta/domain/services/push/installation_id_store.dart';
import 'package:closetta/domain/services/push/push_controller.dart';
import 'package:closetta/domain/services/push/push_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-4：PushController のライフサイクル
/// （登録条件・権限promptのタイミング・Deep Link 保留・logout 後始末）。
class FakePushService extends PushService {
  FakePushService({
    this.available = true,
    this.permission = PushPermissionStatus.notDetermined,
    this.token = 'fake-token-1234567890abcdef',
    this.initialRoute,
  });

  bool available;
  PushPermissionStatus permission;
  String? token;
  String? initialRoute;

  int initializeCalls = 0;
  int requestPermissionCalls = 0;
  int clearLocalStateCalls = 0;
  void Function(String route)? openRoute;
  final StreamController<String> refreshController =
      StreamController<String>.broadcast();

  @override
  bool get isAvailable => available;

  @override
  Future<void> initialize(
      {required void Function(String route) onOpenRoute}) async {
    initializeCalls++;
    openRoute = onOpenRoute;
  }

  @override
  Future<PushPermissionStatus> requestPermission() async {
    requestPermissionCalls++;
    if (permission == PushPermissionStatus.notDetermined) {
      permission = PushPermissionStatus.granted;
    }
    return permission;
  }

  @override
  Future<PushPermissionStatus> permissionStatus() async => permission;

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get onTokenRefresh => refreshController.stream;

  @override
  Future<String?> takeInitialRoute() async {
    final r = initialRoute;
    initialRoute = null;
    return r;
  }

  @override
  Future<void> clearLocalState() async {
    clearLocalStateCalls++;
  }
}

class FakeTokenRepository extends PushTokenRepository {
  final List<Map<String, String?>> registers = [];
  final List<String> unregisters = [];

  @override
  Future<bool> register({
    required String token,
    required String installationId,
    required String timezone,
    String? permissionStatus,
  }) async {
    registers.add({
      'token': token,
      'installation_id': installationId,
      'timezone': timezone,
      'permission_status': permissionStatus,
    });
    return true;
  }

  @override
  Future<void> unregister({required String installationId}) async {
    unregisters.add(installationId);
  }
}

class FakeSettingsRepository extends NotificationSettingsRepository {
  FakeSettingsRepository(this.value);
  NotificationSettings value;

  @override
  Future<NotificationSettings> fetch() async => value;

  @override
  Future<void> save(NotificationSettings settings) async {
    value = settings;
  }
}

class FixedInstallationIdStore extends InstallationIdStore {
  const FixedInstallationIdStore();
  @override
  Future<String> getOrCreate() async =>
      '00000000-0000-4000-8000-000000000001';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const user = UserProfile(id: 'u1', plan: 'free', onboardingCompleted: true);

  late FakePushService push;
  late FakeTokenRepository tokens;
  late FakeSettingsRepository settings;
  final deepLinks = <String>[];

  PushController build() {
    deepLinks.clear();
    return PushController(
      push: push,
      tokenRepository: tokens,
      settingsRepository: settings,
      installationIdStore: const FixedInstallationIdStore(),
      analytics: AnalyticsService(AnalyticsRepository()),
      onDeepLinkRoute: deepLinks.add,
    );
  }

  setUp(() {
    push = FakePushService();
    tokens = FakeTokenRepository();
    settings = FakeSettingsRepository(const NotificationSettings());
  });

  group('syncOnLogin', () {
    test('通知OFF（既定）では権限promptも登録もしない', () async {
      final c = build();
      await c.syncOnLogin(user);
      expect(push.initializeCalls, 1);
      expect(push.requestPermissionCalls, 0); // ログイン直後に突然出さない（§6）
      expect(tokens.registers, isEmpty);
    });

    test('通知ON・権限許可済みなら Token 登録（installation・timezone付き）',
        () async {
      settings.value =
          const NotificationSettings(masterEnabled: true);
      push.permission = PushPermissionStatus.granted;
      final c = build();
      await c.syncOnLogin(user);
      expect(tokens.registers, hasLength(1));
      final reg = tokens.registers.single;
      expect(reg['token'], push.token);
      expect(reg['installation_id'],
          '00000000-0000-4000-8000-000000000001');
      // テスト環境では端末TZ取得不可 → 既定 Asia/Tokyo（IANA名・§14）
      expect(reg['timezone'], 'Asia/Tokyo');
      expect(reg['permission_status'], 'granted');
      expect(push.requestPermissionCalls, 0); // prompt は出さない
    });

    test('通知ONでも権限未許可なら登録しない', () async {
      settings.value = const NotificationSettings(masterEnabled: true);
      push.permission = PushPermissionStatus.denied;
      final c = build();
      await c.syncOnLogin(user);
      expect(tokens.registers, isEmpty);
    });

    test('プロフィール再取得で二重登録しない（1ログイン1回）', () async {
      settings.value = const NotificationSettings(masterEnabled: true);
      push.permission = PushPermissionStatus.granted;
      final c = build();
      await c.syncOnLogin(user);
      await c.syncOnLogin(user);
      expect(push.initializeCalls, 1); // リスナー登録は1回だけ（§5/§7）
      expect(tokens.registers, hasLength(1));
    });

    test('terminated 起動の通知タップは syncOnLogin 後に1回だけ処理', () async {
      push.initialRoute = '/wear-log';
      final c = build();
      await c.syncOnLogin(user);
      expect(deepLinks, ['/wear-log']);
      await c.syncOnLogin(user); // 2回目で二重 Navigation しない
      expect(deepLinks, ['/wear-log']);
    });

    test('Noop（mock / Firebase 未設定）では何もしない', () async {
      push.available = false;
      final c = build();
      await c.syncOnLogin(user);
      expect(push.initializeCalls, 0);
      expect(tokens.registers, isEmpty);
    });
  });

  group('enableNotifications（設定でONにした時・§6）', () {
    test('このタイミングでのみ権限を要求し、許可されたら登録する', () async {
      final c = build();
      await c.syncOnLogin(user);
      final status = await c.enableNotifications();
      expect(status, PushPermissionStatus.granted);
      expect(push.requestPermissionCalls, 1);
      expect(tokens.registers, hasLength(1));
    });

    test('拒否されたら登録しない（アプリは通常利用可能）', () async {
      push.permission = PushPermissionStatus.denied;
      final c = build();
      await c.syncOnLogin(user);
      final status = await c.enableNotifications();
      expect(status, PushPermissionStatus.denied);
      expect(tokens.registers, isEmpty);
    });

    test('unavailable 環境では prompt を出さず unavailable を返す', () async {
      push.available = false;
      final c = build();
      final status = await c.enableNotifications();
      expect(status, PushPermissionStatus.unavailable);
      expect(push.requestPermissionCalls, 0);
    });
  });

  group('Token refresh（§8）', () {
    test('通知ONなら refresh で再登録する', () async {
      settings.value = const NotificationSettings(masterEnabled: true);
      push.permission = PushPermissionStatus.granted;
      final c = build();
      await c.syncOnLogin(user);
      expect(tokens.registers, hasLength(1));
      push.token = 'refreshed-token-1234567890abcdef';
      push.refreshController.add(push.token!);
      await pumpEventQueue();
      expect(tokens.registers, hasLength(2));
      expect(tokens.registers.last['token'],
          'refreshed-token-1234567890abcdef');
    });

    test('通知OFFなら refresh でも登録しない', () async {
      final c = build();
      await c.syncOnLogin(user);
      push.refreshController.add('x' * 32);
      await pumpEventQueue();
      expect(tokens.registers, isEmpty);
    });
  });

  group('onLogout（§23）', () {
    test('Token解除・端末側破棄・以後の Deep Link は破棄', () async {
      push.permission = PushPermissionStatus.granted;
      settings.value = const NotificationSettings(masterEnabled: true);
      final c = build();
      await c.syncOnLogin(user);
      await c.onLogout();
      expect(tokens.unregisters,
          ['00000000-0000-4000-8000-000000000001']);
      expect(push.clearLocalStateCalls, 1);
      // logout 後に届いたタップは処理しない（新設定読込まで停止）
      push.openRoute?.call('/home');
      expect(deepLinks, isEmpty);
    });

    test('account switch：再ログインでリスナー再登録・新userで再登録できる',
        () async {
      settings.value = const NotificationSettings(masterEnabled: true);
      push.permission = PushPermissionStatus.granted;
      final c = build();
      await c.syncOnLogin(user);
      await c.onLogout();
      await c.syncOnLogin(
          const UserProfile(id: 'u2', plan: 'free', onboardingCompleted: true));
      expect(push.initializeCalls, 2);
      expect(tokens.registers, hasLength(2));
    });
  });

  group('disableNotifications（master OFF・§13）', () {
    test('この端末の Token を解除する（設定値は呼び出し側が保持）', () async {
      final c = build();
      await c.disableNotifications();
      expect(tokens.unregisters, hasLength(1));
    });
  });

  group('NoopPushService の安全性', () {
    test('全メソッドがクラッシュせず安全な既定値を返す', () async {
      const svc = NoopPushService();
      expect(svc.isAvailable, isFalse);
      await svc.initialize(onOpenRoute: (_) {});
      expect(await svc.requestPermission(), PushPermissionStatus.unavailable);
      expect(await svc.permissionStatus(), PushPermissionStatus.unavailable);
      expect(await svc.getToken(), isNull);
      expect(await svc.takeInitialRoute(), isNull);
      await svc.clearLocalState();
    });
  });
}
