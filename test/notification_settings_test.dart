import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/notification_settings.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-4 §10/§13：通知設定（既定OFF・保存・Rose/standard・準備中の置換）。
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
          child: const SettingsScreen(),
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

  SwitchListTile switchOf(WidgetTester tester, String label) {
    return tester.widget<SwitchListTile>(find.ancestor(
      of: find.text(label),
      matching: find.byType(SwitchListTile),
    ));
  }

  group('設定画面（standard）', () {
    testWidgets('準備中スイッチが本番設定に置き換わり、既定はすべてOFF',
        (tester) async {
      await pump(tester);
      expect(find.text('天気・着用リマインド（準備中）'), findsNothing);
      await tester.scrollUntilVisible(find.text('通知を受け取る'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('通知を受け取る'), findsOneWidget);
      expect(find.text('朝のコーデ通知'), findsOneWidget);
      expect(find.text('着用記録リマインド'), findsOneWidget);
      expect(find.text('おやすみ時間'), findsOneWidget);
      expect(switchOf(tester, '通知を受け取る').value, isFalse);
      expect(switchOf(tester, '朝のコーデ通知').value, isFalse);
      expect(switchOf(tester, '着用記録リマインド').value, isFalse);
    });

    testWidgets('Master OFF の間は個別トグルが無効（値は保持）', (tester) async {
      MockData.instance.notificationSettings = const NotificationSettings(
        dailyOutfitEnabled: true, // 個別設定値は保持されている（§13）
      );
      await pump(tester);
      await tester.scrollUntilVisible(find.text('朝のコーデ通知'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(switchOf(tester, '朝のコーデ通知').onChanged, isNull);
      expect(switchOf(tester, '朝のコーデ通知').value, isTrue);
    });

    testWidgets('通知を受け取る ON → 保存される（mock は prompt なし）',
        (tester) async {
      await pump(tester);
      await tapTile(tester, '通知を受け取る');
      expect(
          MockData.instance.notificationSettings.masterEnabled, isTrue);
      expect(switchOf(tester, '通知を受け取る').value, isTrue);
      // OS 権限拒否の文言は出ない（Noop は unavailable・denied のみ表示）
      expect(find.text('端末設定で通知が許可されていません'), findsNothing);
    });

    testWidgets('Master ON 後に個別トグル・時刻・おやすみ時間を設定できる',
        (tester) async {
      MockData.instance.notificationSettings =
          const NotificationSettings(masterEnabled: true);
      await pump(tester);
      await tapTile(tester, '朝のコーデ通知');
      expect(MockData.instance.notificationSettings.dailyOutfitEnabled,
          isTrue);
      // 時刻タイルが出る（既定 07:30）
      expect(find.text('朝の通知時刻'), findsOneWidget);
      expect(find.text('07:30'), findsOneWidget);

      await tapTile(tester, '着用記録リマインド');
      expect(
          MockData.instance.notificationSettings.wearLogEnabled, isTrue);
      expect(find.text('着用通知時刻'), findsOneWidget);
      expect(find.text('21:00'), findsOneWidget);

      // おやすみ時間（既定 ON・22:00〜07:00・日付跨ぎ）
      expect(find.text('22:00〜07:00 は通知しません'), findsOneWidget);
      expect(find.text('おやすみ開始'), findsOneWidget);
      expect(find.text('おやすみ終了'), findsOneWidget);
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
      expect(s.dailyOutfitEnabled, isTrue); // 値は保持（§13）
    });
  });

  group('設定画面（Rose）', () {
    testWidgets('Rose でも同じ通知設定が使える（準備中は出ない）', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: 'closettaRose');
      await pump(tester);
      expect(find.text('天気・着用リマインド（準備中）'), findsNothing);
      await tester.scrollUntilVisible(find.text('通知を受け取る'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('通知を受け取る'), findsOneWidget);
      await tapTile(tester, '通知を受け取る');
      expect(
          MockData.instance.notificationSettings.masterEnabled, isTrue);
    });

    testWidgets('320px・textScale1.3 で overflow しない', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: 'closettaRose');
      MockData.instance.notificationSettings = const NotificationSettings(
        masterEnabled: true,
        dailyOutfitEnabled: true,
        wearLogEnabled: true,
      );
      await pump(tester,
          size: const Size(320, 2800), textScale: 1.3);
      await tester.scrollUntilVisible(find.text('おやすみ時間'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  });
}
