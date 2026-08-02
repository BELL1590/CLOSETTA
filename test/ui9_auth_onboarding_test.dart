import 'dart:io';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:closetta/domain/services/analytics_service.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/auth/screens/splash_screen.dart';
import 'package:closetta/features/legal/screens/contact_screen.dart';
import 'package:closetta/features/legal/screens/legal_document_screen.dart';
import 'package:closetta/features/onboarding/screens/onboarding_screen.dart';
import 'package:closetta/features/legal/legal_content.dart';
import 'package:closetta/shared/widgets/closetta_loading_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Phase UI-9 §34：認証・Splash・オンボーディング。

/// 保存の成否を切り替えられる UserRepository。
class _StubUserRepository extends UserRepository {
  bool shouldFail = false;
  final List<String> calls = [];

  @override
  Future<void> ensureCurrentUserProfile() async => calls.add('ensure');

  @override
  Future<void> saveOnboarding({
    required List<String> usagePurposes,
    required List<String> stylePreferences,
    required List<String> frequentScenes,
    String? displayName,
  }) async {
    calls.add('saveOnboarding');
    if (shouldFail) throw StateError('boom');
  }

  @override
  Future<String> saveLocation({
    required String prefecture,
    String? city,
  }) async {
    calls.add('saveLocation');
    return 'mock-loc';
  }

  @override
  Future<void> saveRegionAndComplete({
    required String prefecture,
    String? city,
  }) async =>
      calls.add('saveRegionAndComplete');

  @override
  Future<UserProfile?> fetchCurrentProfile() async => MockData.instance.user;
}

class _RecordingAnalytics extends AnalyticsService {
  _RecordingAnalytics(super.repo);

  final events = <({String name, Map<String, dynamic> props})>[];

  @override
  void log(String eventName, {Map<String, dynamic> properties = const {}}) {
    events.add((name: eventName, props: properties));
  }
}

Future<void> _pumpAuth(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Size size = const Size(390, 1600),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final router = GoRouter(
    initialLocation: RouteNames.auth,
    routes: [
      GoRoute(path: RouteNames.auth, builder: (_, __) => const AuthScreen()),
      GoRoute(
        path: RouteNames.legal,
        builder: (_, state) => LegalDocumentScreen(
            doc: (state.extra as LegalDoc?) ?? LegalDoc.terms),
      ),
      GoRoute(
          path: RouteNames.contact, builder: (_, __) => const ContactScreen()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpOnboarding(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Size size = const Size(390, 1800),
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
    child: MaterialApp(theme: AppTheme.light, home: const OnboardingScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('認証画面（§2〜§6）', () {
    testWidgets('固定ブランドのヘッダーと導線が出る', (tester) async {
      await _pumpAuth(tester);
      expect(find.text('CLOSETTA'), findsOneWidget);
      expect(find.text('毎朝の「何着よう」を、もっとラクに。'), findsOneWidget);
      expect(find.byKey(AuthScreen.emailStepButtonKey), findsOneWidget);
      expect(find.text('または'), findsOneWidget);
      // 旧 Rose 用の文言は残っていない
      expect(find.text('おかえりなさい'), findsNothing);
      expect(find.text('CLOSETTAで今日の服を決めましょう'), findsNothing);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, ClosettaBrand.background);
    });

    testWidgets('法務リンク（規約・プライバシー・お問い合わせ）を提供する', (tester) async {
      await _pumpAuth(tester);
      expect(find.text('利用規約'), findsOneWidget);
      expect(find.text('プライバシーポリシー'), findsOneWidget);
      expect(find.text('お問い合わせ'), findsOneWidget);
      // 「続行すると同意したものとみなす」と断定しない
      expect(find.textContaining('みなし'), findsNothing);
      expect(find.textContaining('同意したものと'), findsNothing);

      await tester.tap(find.text('利用規約'));
      await tester.pumpAndSettle();
      expect(find.textContaining('第1条'), findsOneWidget);
    });

    testWidgets('メール入力ステップ：検証・戻る導線', (tester) async {
      await _pumpAuth(tester);
      await tester.tap(find.byKey(AuthScreen.emailStepButtonKey));
      await tester.pumpAndSettle();

      expect(find.byKey(AuthScreen.emailFieldKey), findsOneWidget);
      final field =
          tester.widget<TextField>(find.byKey(AuthScreen.emailFieldKey));
      expect(field.keyboardType, TextInputType.emailAddress);
      expect(field.autofillHints, contains(AutofillHints.email));
      expect(field.autocorrect, isFalse);

      // 不正なメールはエラー表示（例外全文なし）
      await tester.enterText(find.byKey(AuthScreen.emailFieldKey), 'not-mail');
      await tester.tap(find.byKey(AuthScreen.sendOtpButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('メールアドレスを確認してください'), findsOneWidget);

      await tester.tap(find.text('戻る'));
      await tester.pumpAndSettle();
      expect(find.byKey(AuthScreen.emailStepButtonKey), findsOneWidget);
    });

    testWidgets('OTPステップ：6桁・マスク済みメール・再送クールダウン', (tester) async {
      await _pumpAuth(tester);
      await tester.tap(find.byKey(AuthScreen.emailStepButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(AuthScreen.emailFieldKey), 'tester@example.com');
      await tester.tap(find.byKey(AuthScreen.sendOtpButtonKey));
      await tester.pumpAndSettle();

      // メール全文ではなくマスクして表示する
      expect(find.textContaining('te***@example.com'), findsOneWidget);
      expect(find.textContaining('tester@example.com'), findsNothing);

      final otp = tester.widget<TextField>(find.byKey(AuthScreen.otpFieldKey));
      expect(otp.maxLength, 6);
      expect(otp.autofillHints, contains(AutofillHints.oneTimeCode));
      expect(otp.decoration?.counterText, '');

      // 60秒のクールダウン中は再送できない
      final resend =
          tester.widget<TextButton>(find.byKey(AuthScreen.resendButtonKey));
      expect(resend.onPressed, isNull);
      expect(find.textContaining('コードを再送（'), findsOneWidget);

      // 桁不足では検証しない
      await tester.enterText(find.byKey(AuthScreen.otpFieldKey), '123');
      await tester.tap(find.byKey(AuthScreen.verifyOtpButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('認証コードが正しくありません'), findsOneWidget);

      await tester.tap(find.text('メールアドレスを変更'));
      await tester.pumpAndSettle();
      expect(find.byKey(AuthScreen.emailFieldKey), findsOneWidget);
    });

    testWidgets('320px・フォント1.5倍でも例外が出ない', (tester) async {
      await _pumpAuth(tester, size: const Size(320, 2400), textScale: 1.5);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(AuthScreen.emailStepButtonKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('旧スキン分岐・旧配色が残っていない（ソース検査）', () {
      final src =
          File('lib/features/auth/screens/auth_screen.dart').readAsStringSync();
      expect(src.contains('isRose'), isFalse);
      expect(src.contains('ColorTokens'), isFalse);
      expect(src.contains('AppColors'), isFalse);
      expect(src.contains('AppTextStyles'), isFalse);
      expect(src.contains('AppButton'), isFalse);
      // 成功時に Home へ直接 push しない（Router redirect に任せる・§7）
      expect(src.contains('RouteNames.home'), isFalse);
      expect(src.contains('authController.refresh()'), isTrue);
    });
  });

  group('Splash（§8）', () {
    testWidgets('固定ブランド・偽の進捗率を出さない', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
      await tester.pump();
      expect(find.byType(ClosettaLoadingScreen), findsOneWidget);
      expect(find.text('CLOSETTA'), findsOneWidget);
      expect(find.text('読み込んでいます…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('%'), findsNothing);
    });

    test('「テーマカラー連動」の古いコメントが残っていない', () {
      for (final path in [
        'lib/features/auth/screens/splash_screen.dart',
        'lib/shared/widgets/closetta_loading_screen.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.contains('テーマカラー連動'), isFalse, reason: path);
        expect(src.contains('colorTokensProvider'), isFalse, reason: path);
      }
    });

    test('ネイティブ起動画面が固定オフホワイトになっている（§9）', () {
      final colors =
          File('android/app/src/main/res/values/colors.xml').readAsStringSync();
      expect(colors.contains('#FAF7F5'), isTrue);
      for (final path in [
        'android/app/src/main/res/drawable/launch_background.xml',
        'android/app/src/main/res/drawable-v21/launch_background.xml',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.contains('@color/closetta_background'), isTrue,
            reason: path);
        expect(src.contains('@android:color/white'), isFalse, reason: path);
      }
      // ダークモードでも黒背景にしない
      final night = File('android/app/src/main/res/values-night/styles.xml')
          .readAsStringSync();
      expect(night.contains('Theme.Black.NoTitleBar'), isFalse);
    });
  });

  group('オンボーディング（§10〜§14）', () {
    testWidgets('4ステップ・進捗・戻るの出し分け', (tester) async {
      await _pumpOnboarding(tester);

      expect(find.text('1 / 4'), findsOneWidget);
      expect(find.text('CLOSETTAで叶えたいことは？'), findsOneWidget);
      // 1ページ目に戻るは出さない
      expect(find.byKey(OnboardingScreen.backButtonKey), findsNothing);
      expect(find.text('次へ'), findsOneWidget);
      // 旧 AppBar は使わない
      expect(find.byType(AppBar), findsNothing);

      await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('2 / 4'), findsOneWidget);
      expect(find.text('好きなスタイルは？'), findsOneWidget);
      expect(find.byKey(OnboardingScreen.backButtonKey), findsOneWidget);

      await tester.tap(find.byKey(OnboardingScreen.backButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('1 / 4'), findsOneWidget);
    });

    testWidgets('複数選択を維持する（0件でも次へ進める）', (tester) async {
      await _pumpOnboarding(tester);
      expect(find.text('複数選べます（あとから変更できます）'), findsOneWidget);

      // 選択なしでも次へ進める
      final next = tester.widget<FilledButton>(find.descendant(
        of: find.byKey(OnboardingScreen.nextButtonKey),
        matching: find.byType(FilledButton),
      ));
      expect(next.onPressed, isNotNull);

      await tester.tap(find.text('買いすぎを防ぎたい'));
      await tester.tap(find.text('着回しを増やしたい'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('地域は都道府県・市区町村の両方が必須', (tester) async {
      await _pumpOnboarding(tester, size: const Size(390, 2200));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
        await tester.pumpAndSettle();
      }
      expect(find.text('4 / 4'), findsOneWidget);
      expect(find.text('CLOSETTAをはじめる'), findsOneWidget);
      expect(
          find.textContaining('正確な住所は保存せず、市区町村レベルの情報を使用します'), findsOneWidget);

      // 未選択では確定できない
      final finish = tester.widget<FilledButton>(find.descendant(
        of: find.byKey(OnboardingScreen.nextButtonKey),
        matching: find.byType(FilledButton),
      ));
      expect(finish.onPressed, isNull);
    });

    testWidgets('保存に失敗しても Home へ逃がさず入力を保持する', (tester) async {
      final repo = _StubUserRepository()..shouldFail = true;
      await _pumpOnboarding(tester,
          size: const Size(390, 2400),
          overrides: [userRepositoryProvider.overrideWithValue(repo)]);

      await tester.tap(find.text('買いすぎを防ぎたい'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
        await tester.pumpAndSettle();
      }
      // 地域を選ぶ
      await tester.tap(find.byKey(const Key('prefecture_field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '東京');
      await tester.pumpAndSettle();
      await tester.tap(find.text('東京都'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('city_field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '渋谷');
      await tester.pumpAndSettle();
      await tester.tap(find.text('渋谷区'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
      await tester.pumpAndSettle();

      // 画面を維持し、例外全文は出さない
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('設定を保存できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.textContaining('StateError'), findsNothing);
      // 選択は保持されている
      expect(find.text('東京都'), findsOneWidget);
      expect(find.text('渋谷区'), findsOneWidget);
    });

    testWidgets('保存順序を維持する（ensure → onboarding → location → region）',
        (tester) async {
      final repo = _StubUserRepository();
      late _RecordingAnalytics analytics;
      await _pumpOnboarding(tester, size: const Size(390, 2400), overrides: [
        userRepositoryProvider.overrideWithValue(repo),
        analyticsServiceProvider.overrideWith((ref) {
          analytics =
              _RecordingAnalytics(ref.read(analyticsRepositoryProvider));
          return analytics;
        }),
      ]);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('prefecture_field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '東京');
      await tester.pumpAndSettle();
      await tester.tap(find.text('東京都'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('city_field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '渋谷');
      await tester.pumpAndSettle();
      await tester.tap(find.text('渋谷区'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(OnboardingScreen.nextButtonKey));
      await tester.pumpAndSettle();

      expect(repo.calls, [
        'ensure',
        'saveOnboarding',
        'saveLocation',
        'saveRegionAndComplete'
      ]);

      // 地域名を analytics へ送らない（§14）
      final located =
          analytics.events.where((e) => e.name == AppEvents.locationSet).single;
      expect(located.props['has_location'], isTrue);
      expect(located.props.containsKey('prefecture'), isFalse);
      for (final e in analytics.events) {
        for (final v in e.props.values) {
          expect(v.toString().contains('東京'), isFalse, reason: e.name);
        }
      }
    });

    testWidgets('320px・フォント1.5倍でも例外が出ない', (tester) async {
      await _pumpOnboarding(tester,
          size: const Size(320, 2800), textScale: 1.5);
      expect(tester.takeException(), isNull);
    });

    test('旧UI・危険なログが残っていない（ソース検査）', () {
      final src = File('lib/features/onboarding/screens/onboarding_screen.dart')
          .readAsStringSync();
      // 実装での使用のみ禁止する（コメントでの言及は許容）。
      expect(src.contains('AppColors.'), isFalse);
      expect(src.contains('AppButton('), isFalse);
      expect(src.contains('appBar:'), isFalse);
      expect(src.contains('Rose 専用'), isFalse);
      // 例外全文・stack trace をログへ出さない
      expect(src.contains(r'$e\n$st'), isFalse);
      expect(src.contains('stackTrace'), isFalse);
      expect(
          src.contains(r"debugPrint('[onboarding] save failed type="), isTrue);
      // PopScope で保存中の中断を防ぐ
      expect(src.contains('canPop: !_saving'), isTrue);
    });
  });
}
