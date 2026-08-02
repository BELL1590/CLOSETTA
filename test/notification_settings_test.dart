import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/notification_settings.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/settings/screens/notification_settings_screen.dart';
import 'package:closetta/features/settings/widgets/notification_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-4 §10/§13：通知設定（既定OFF・保存・個別値の保持）。
/// Phase UI-7 §10〜§12：通知は設定トップから分離した子画面に集約する。
void main() {
  late UserProfile originalUser;
  late NotificationSettings originalSettings;

  setUp(() {
    originalUser = MockData.instance.user;
    originalSettings = MockData.instance.notificationSettings;
  });
  tearDown(() {
    MockData.instance.user = originalUser;
    MockData.instance.notificationSettings = originalSettings;
  });

  group('NotificationSettings モデル', () {
    test('既定はすべて OFF（おやすみ時間ロジックのみ ON）・IANA timezone', () {
      const s = NotificationSettings();
      expect(s.masterEnabled, isFalse);
      expect(s.dailyOutfitEnabled, isFalse);
      expect(s.wearLogEnabled, isFalse);
      expect(s.quietHoursEnabled, isTrue);
      expect(s.quietHoursStart, '22:00');
      expect(s.quietHoursEnd, '07:00');
      expect(s.timezone, 'Asia/Tokyo');
    });

    test('fromMap：DB の time 型（HH:mm:ss）を HH:mm に正規化する', () {
      final s = NotificationSettings.fromMap(const {
        'master_enabled': true,
        'daily_outfit_enabled': true,
        'daily_outfit_time': '08:15:00',
        'wear_log_time': '21:45:30',
        'timezone': 'America/New_York',
      });
      expect(s.masterEnabled, isTrue);
      expect(s.dailyOutfitTime, '08:15');
      expect(s.wearLogTime, '21:45');
      expect(s.timezone, 'America/New_York');
    });

    test('fromMap：不正値は既定値へフォールバック（クラッシュしない）', () {
      final s = NotificationSettings.fromMap(const {
        'daily_outfit_time': '25:99',
        'wear_log_time': 12345,
        'quiet_hours_start': 'abc',
        'timezone': '   ',
      });
      expect(s.dailyOutfitTime, '07:30');
      expect(s.wearLogTime, '21:00');
      expect(s.quietHoursStart, '22:00');
      expect(s.timezone, 'Asia/Tokyo');
    });

    test('toMap → fromMap で値が保たれる', () {
      const s = NotificationSettings(
        masterEnabled: true,
        dailyOutfitEnabled: true,
        dailyOutfitTime: '06:45',
        wearLogEnabled: true,
        wearLogTime: '20:30',
        quietHoursEnabled: false,
        timezone: 'Asia/Osaka',
      );
      final restored = NotificationSettings.fromMap(s.toMap());
      expect(restored.toMap(), s.toMap());
    });
  });

  Future<void> pump(WidgetTester tester,
      {Size size = const Size(390, 2800), double textScale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const NotificationSettingsScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapTile(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(find.text(label), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label), warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Switch switchOf(WidgetTester tester, Key key) {
    return tester.widget<Switch>(
      find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
    );
  }

  group('通知設定画面（UI-7 §10）', () {
    testWidgets('全項目が並び、既定はすべてOFF', (tester) async {
      await pump(tester);
      expect(find.text('通知設定'), findsOneWidget);
      expect(find.text('準備中'), findsNothing);
      expect(find.text('通知を受け取る'), findsOneWidget);
      expect(find.text('朝のコーデ通知'), findsOneWidget);
      expect(find.text('着用記録リマインド'), findsOneWidget);
      expect(find.text('運営からのお知らせ'), findsOneWidget);
      expect(find.text('おやすみ時間'), findsWidgets);

      expect(switchOf(tester, NotificationSettingsSection.masterKey).value,
          isFalse);
      expect(switchOf(tester, NotificationSettingsSection.dailyOutfitKey).value,
          isFalse);
      expect(switchOf(tester, NotificationSettingsSection.wearLogKey).value,
          isFalse);
    });

    testWidgets('画面を開いただけでは OS 権限 prompt を出さない', (tester) async {
      await pump(tester);
      // mock の PushController は enable 時のみ権限を要求する。
      // 表示だけでは「端末設定で通知が許可されていません」も出ない。
      expect(find.text('端末設定で通知が許可されていません'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Master OFF の間は個別トグルが無効（値は保持）', (tester) async {
      MockData.instance.notificationSettings = const NotificationSettings(
        dailyOutfitEnabled: true, // 個別設定値は保持されている（§12）
      );
      await pump(tester);
      final s = switchOf(tester, NotificationSettingsSection.dailyOutfitKey);
      expect(s.onChanged, isNull);
      expect(s.value, isTrue);
      expect(find.text('Master をオフにしても、個別の設定内容は保存されたままです。'), findsOneWidget);
    });

    testWidgets('通知を受け取る ON → 保存される（mock は prompt なし）', (tester) async {
      await pump(tester);
      await tapTile(tester, '通知を受け取る');
      expect(MockData.instance.notificationSettings.masterEnabled, isTrue);
      expect(switchOf(tester, NotificationSettingsSection.masterKey).value,
          isTrue);
      expect(find.text('端末設定で通知が許可されていません'), findsNothing);
    });

    testWidgets('Master ON 後に個別トグル・時刻・おやすみ時間を設定できる', (tester) async {
      MockData.instance.notificationSettings =
          const NotificationSettings(masterEnabled: true);
      await pump(tester);
      await tapTile(tester, '朝のコーデ通知');
      expect(MockData.instance.notificationSettings.dailyOutfitEnabled, isTrue);
      // 時刻タイルが出る（既定 07:30）
      expect(find.text('朝の通知時刻'), findsOneWidget);
      expect(find.text('07:30'), findsOneWidget);

      await tapTile(tester, '着用記録リマインド');
      expect(MockData.instance.notificationSettings.wearLogEnabled, isTrue);
      expect(find.text('着用通知時刻'), findsOneWidget);
      expect(find.text('21:00'), findsOneWidget);

      // おやすみ時間（既定 ON・22:00〜07:00・日付跨ぎ）
      expect(find.text('設定した時間帯は通知しません'), findsOneWidget);
      expect(find.text('おやすみ開始'), findsOneWidget);
      expect(find.text('おやすみ終了'), findsOneWidget);
      expect(find.text('22:00'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);
    });

    testWidgets('お知らせ通知も Master ON で切り替えられる', (tester) async {
      MockData.instance.notificationSettings = const NotificationSettings(
        masterEnabled: true,
        announcementEnabled: false,
      );
      await pump(tester);
      await tapTile(tester, '運営からのお知らせ');
      expect(
          MockData.instance.notificationSettings.announcementEnabled, isTrue);
    });

    testWidgets('Master を OFF に戻しても個別設定値は保持される', (tester) async {
      MockData.instance.notificationSettings = const NotificationSettings(
        masterEnabled: true,
        dailyOutfitEnabled: true,
      );
      await pump(tester);
      await tapTile(tester, '通知を受け取る');
      final s = MockData.instance.notificationSettings;
      expect(s.masterEnabled, isFalse);
      expect(s.dailyOutfitEnabled, isTrue); // 値は保持（§12）
    });

    testWidgets('OS権限が unavailable のときは端末の通知状態を出さない', (tester) async {
      // mock 環境は Noop Push（unavailable）のため非表示になる。
      await pump(tester);
      expect(find.text('端末の通知状態'), findsNothing);
    });

    testWidgets('320px・textScale1.5 で overflow しない', (tester) async {
      MockData.instance.notificationSettings = const NotificationSettings(
        masterEnabled: true,
        dailyOutfitEnabled: true,
        wearLogEnabled: true,
      );
      await pump(tester, size: const Size(320, 3400), textScale: 1.5);
      await tester.scrollUntilVisible(find.text('おやすみ時間').first, 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  });
}
