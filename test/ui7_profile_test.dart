import 'dart:async';
import 'dart:io';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:closetta/features/home/widgets/home_header.dart';
import 'package:closetta/features/settings/screens/profile_settings_screen.dart';
import 'package:closetta/features/settings/widgets/settings_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7 §36：プロフィール設定（表示名・メール・地域・天気連動）。

/// 保存を記録／失敗させられる UserRepository。
class _StubUserRepository extends UserRepository {
  final List<Map<String, dynamic>> patches = [];
  bool shouldFail = false;

  /// 保存を宙吊りにして「保存中」状態を検証するためのゲート。
  Completer<void>? gate;

  @override
  Future<void> updateUserProfile(Map<String, dynamic> patch) async {
    patches.add(patch);
    if (gate != null) await gate!.future;
    if (shouldFail) throw StateError('boom');
    // mock の user へも反映して、再取得後の表示を検証できるようにする。
    if (patch.containsKey('weather_enabled')) {
      MockData.instance.user = MockData.instance.user
          .copyWith(weatherEnabled: patch['weather_enabled'] as bool);
    }
  }
}

Future<void> _pump(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Size size = const Size(390, 2200),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ja', 'JP'),
      supportedLocales: const [Locale('ja', 'JP')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const ProfileSettingsScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  late UserProfile original;

  setUp(() => original = MockData.instance.user);
  tearDown(() => MockData.instance.user = original);

  group('表示名（§6.1）', () {
    testWidgets('現在の表示名が初期値として入る', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(); // displayName='ゲスト'
      await _pump(tester);
      final field = tester.widget<TextField>(find.descendant(
        of: find.byKey(ProfileSettingsKeys.displayNameField),
        matching: find.byType(TextField),
      ));
      expect(field.controller?.text, 'ゲスト');
    });

    testWidgets('前後の空白を落として保存する', (tester) async {
      final repo = _StubUserRepository();
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      await tester.enterText(
          find.descendant(
            of: find.byKey(ProfileSettingsKeys.displayNameField),
            matching: find.byType(TextField),
          ),
          '  クロエ  ');
      await tester.tap(find.text('保存する'));
      await tester.pumpAndSettle();

      expect(repo.patches.single['display_name'], 'クロエ');
      expect(find.text('プロフィールを更新しました'), findsOneWidget);
    });

    testWidgets('空欄は null として保存する（ホームは「あなた」で表示）', (tester) async {
      final repo = _StubUserRepository();
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      await tester.enterText(
          find.descendant(
            of: find.byKey(ProfileSettingsKeys.displayNameField),
            matching: find.byType(TextField),
          ),
          '   ');
      await tester.tap(find.text('保存する'));
      await tester.pumpAndSettle();

      expect(repo.patches.single['display_name'], isNull);
      expect(HomeHeader.displayNameOf(null), 'あなた');
    });

    testWidgets('保存失敗でも入力は保持され、例外全文は出さない', (tester) async {
      final repo = _StubUserRepository()..shouldFail = true;
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      final field = find.descendant(
        of: find.byKey(ProfileSettingsKeys.displayNameField),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'テスト名');
      await tester.tap(find.text('保存する'));
      await tester.pumpAndSettle();

      expect(find.textContaining('プロフィールを更新できませんでした'), findsOneWidget);
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      // 入力値は消えない
      expect(tester.widget<TextField>(field).controller?.text, 'テスト名');
    });

    testWidgets('保存中は保存ボタンが無効（二重実行防止）', (tester) async {
      final gate = Completer<void>();
      final repo = _StubUserRepository()..gate = gate;
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      FilledButton saveButton() => tester.widget<FilledButton>(find.descendant(
            of: find.byKey(ProfileSettingsKeys.saveButton),
            matching: find.byType(FilledButton),
          ));
      expect(saveButton().onPressed, isNotNull);

      await tester.tap(find.text('保存する'));
      await tester.pump(); // 保存中フレーム
      expect(saveButton().onPressed, isNull);
      // 保存中に再タップしても2重に呼ばれない
      await tester.tap(find.byKey(ProfileSettingsKeys.saveButton),
          warnIfMissed: false);
      await tester.pump();
      expect(repo.patches.length, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(saveButton().onPressed, isNotNull);
    });
  });

  group('メールアドレス（§6.2）', () {
    testWidgets('読み取り専用で表示し、変更導線を持たない', (tester) async {
      await _pump(tester);
      expect(find.text('demo@closetta.app'), findsOneWidget);
      expect(find.text('アプリからの変更はできません'), findsOneWidget);
      expect(find.textContaining('メールアドレスを変更'), findsNothing);
    });

    testWidgets('メール未取得なら空文字を出さず案内にする', (tester) async {
      MockData.instance.user = const UserProfile(id: 'u', displayName: '名前');
      await _pump(tester);
      expect(find.text('登録情報を取得できませんでした'), findsOneWidget);
    });
  });

  group('天気連動（§6.4）', () {
    testWidgets('地域未設定で ON にすると先に地域設定へ案内する', (tester) async {
      final repo = _StubUserRepository();
      MockData.instance.user = MockData.instance.user
          .copyWith(prefecture: '', city: '', weatherEnabled: false);
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      await tester.tap(find.byKey(ProfileSettingsKeys.weatherSwitch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('先に地域を設定してください'), findsOneWidget);
      // 地域未設定のまま ON だけ保存しない
      expect(repo.patches, isEmpty);
    });

    testWidgets('地域設定済みなら ON/OFF を保存する', (tester) async {
      final repo = _StubUserRepository();
      MockData.instance.user = MockData.instance.user
          .copyWith(prefecture: '東京都', city: '渋谷区', weatherEnabled: true);
      await _pump(tester,
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      await tester.tap(find.byKey(ProfileSettingsKeys.weatherSwitch));
      await tester.pumpAndSettle();

      expect(repo.patches.single['weather_enabled'], isFalse);
    });
  });

  group('アバター（§5 / §6）', () {
    test('頭文字フォールバックの計算', () {
      expect(SettingsProfileCard.initialOf('クロエ'), 'ク');
      expect(SettingsProfileCard.initialOf('  '), 'あ');
      expect(SettingsProfileCard.initialOf(''), 'あ');
    });

    testWidgets('アバターのアップロード導線を持たない', (tester) async {
      await _pump(tester);
      expect(find.text('プロフィール画像は変更できません'), findsOneWidget);
      expect(find.textContaining('写真を選ぶ'), findsNothing);
      expect(find.textContaining('カメラ'), findsNothing);
    });

    test('プロフィール画面のソースに画像アップロード・GPS がない', () {
      final src =
          File('lib/features/settings/screens/profile_settings_screen.dart')
              .readAsStringSync();
      expect(src.contains('ImagePicker'), isFalse);
      expect(src.contains('uploadAvatar'), isFalse);
      expect(src.contains('Geolocator'), isFalse);
      expect(src.contains('weather_lat'), isFalse);
    });
  });

  group('レスポンシブ（§31）', () {
    testWidgets('320px・フォント1.5倍・長いメールでも例外が出ない', (tester) async {
      MockData.instance.user = const UserProfile(
        id: 'u',
        email: 'very.long.address.for.layout.check@example-domain-name.co.jp',
        displayName: 'とてもとても長い表示名のテストケースです',
        prefecture: '神奈川県',
        city: '相模原市南区',
      );
      await _pump(tester, size: const Size(320, 2600), textScale: 1.5);
      expect(tester.takeException(), isNull);
    });
  });

  group('TimePicker の固定ブランド化（§13）', () {
    test('TimePicker テーマがブランド色になる', () {
      final t = AppTheme.light;
      expect(t.timePickerTheme.backgroundColor, ClosettaBrand.surface);
      expect(t.timePickerTheme.dialHandColor, ClosettaBrand.primary);
      expect(t.timePickerTheme.shape, isNotNull);
    });

    testWidgets('TimePicker のボタンが日本語になる', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ja', 'JP'),
        supportedLocales: const [Locale('ja', 'JP')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showTimePicker(
                context: context,
                initialTime: const TimeOfDay(hour: 7, minute: 30),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('キャンセル'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
    });
  });
}
