import 'dart:io';

import 'package:closetta/config/legal_config.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/data/repositories/consent_repository.dart';
import 'package:closetta/features/legal/legal_content.dart';
import 'package:closetta/features/legal/screens/ai_data_usage_screen.dart';
import 'package:closetta/features/legal/screens/legal_consent_screen.dart';
import 'package:closetta/features/legal/screens/legal_document_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

/// Phase PROD-5.1：必須同意画面（LegalConsentScreen）のUI・保存・離脱。
class _StubAuthRepository extends AuthRepository {
  String? userId = 'u1';
  int signOutCalls = 0;

  @override
  bool get isLoggedIn => userId != null;

  @override
  String? get currentUserId => userId;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> signOut() async {
    signOutCalls++;
    userId = null;
  }
}

/// 保存を失敗させられる ConsentRepository。
class _FailingConsentRepository extends ConsentRepository {
  bool shouldFail = true;
  int recordCalls = 0;

  @override
  Future<bool> recordCurrentConsent() async {
    recordCalls++;
    if (shouldFail) return false;
    return super.recordCurrentConsent();
  }
}

void main() {
  final originalUser = MockData.instance.user;

  setUp(() {
    // 未同意ユーザーとして開始する。
    MockData.instance.consentedTermsVersion = null;
    MockData.instance.consentedPrivacyVersion = null;
  });
  tearDown(() {
    MockData.instance.user = originalUser;
    MockData.instance.consentedTermsVersion = LegalConfig.termsVersion;
    MockData.instance.consentedPrivacyVersion = LegalConfig.privacyVersion;
  });

  /// 同意画面を GoRouter 配下で表示する（法務ページへの push を検証するため）。
  Future<void> pump(
    WidgetTester tester, {
    List<Override> overrides = const [],
    Size size = const Size(390, 1400),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = GoRouter(
      initialLocation: RouteNames.consent,
      routes: [
        GoRoute(
          path: RouteNames.consent,
          builder: (_, __) => const LegalConsentScreen(),
        ),
        GoRoute(
          path: RouteNames.legal,
          builder: (_, state) => LegalDocumentScreen(
              doc: (state.extra as LegalDoc?) ?? LegalDoc.terms),
        ),
        // AIデータ利用は同意画面からの情報リンク（同意対象ではない・UI-7 §20）。
        GoRoute(
          path: RouteNames.aiDataUsage,
          builder: (_, __) => const AiDataUsageScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  AppButtonFinder agreeButton() => AppButtonFinder();

  group('チェックボックスとボタンの有効/無効', () {
    testWidgets('初期状態は未チェックで同意ボタンが無効', (tester) async {
      await pump(tester);
      expect(find.text('利用規約等への同意'), findsOneWidget);
      final checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.value, isFalse);
      expect(agreeButton().isEnabled(tester), isFalse);
    });

    testWidgets('チェックすると同意ボタンが有効になる', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      final checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.value, isTrue);
      expect(agreeButton().isEnabled(tester), isTrue);
    });
  });

  group('法務ページへのリンク', () {
    testWidgets('利用規約リンクで規約が開き、戻るとチェック状態が保持される', (tester) async {
      await pump(tester);
      // 先にチェックしてから遷移する
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();

      await tester.tap(find.text('利用規約を確認する'));
      await tester.pumpAndSettle();
      expect(find.textContaining('第1条'), findsOneWidget);

      // 戻る（チェック状態が維持されていること）。
      // UI-7 で AppBar を廃止したため、共通ヘッダーの戻るボタンを使う。
      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();
      final checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.value, isTrue);
    });

    testWidgets('プライバシーポリシーリンクが開く', (tester) async {
      await pump(tester);
      await tester.tap(find.text('プライバシーポリシーを確認する'));
      await tester.pumpAndSettle();
      expect(find.textContaining('取得する情報'), findsOneWidget);
    });

    testWidgets('AIデータ利用は情報リンクで、チェック対象ではない（UI-7 §20）', (tester) async {
      await pump(tester);
      expect(find.byKey(LegalConsentScreen.aiDataUsageLinkKey), findsOneWidget);
      expect(find.text('画像や入力情報の取り扱い（同意項目ではありません）'), findsOneWidget);
      // 同意チェックは1つだけ（AI用の独立チェックを増やさない）
      expect(find.byType(CheckboxListTile), findsOneWidget);
      expect(find.textContaining('AI学習'), findsNothing);

      await tester.tap(find.byKey(LegalConsentScreen.aiDataUsageLinkKey));
      await tester.pumpAndSettle();
      expect(find.byType(AiDataUsageScreen), findsOneWidget);
    });
  });

  group('固定ブランド化（UI-7 §20）', () {
    testWidgets('320px・フォント1.5倍でも例外が出ない', (tester) async {
      await pump(tester, size: const Size(320, 2400), textScale: 1.5);
      expect(find.text('利用規約等への同意'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('旧 standard / Rose 分岐と色引数依存が残っていない', () {
      final src = File('lib/features/legal/screens/legal_consent_screen.dart')
          .readAsStringSync();
      expect(src.contains('colorTokensProvider'), isFalse);
      expect(src.contains('closettaRose'), isFalse);
      expect(src.contains('designTheme'), isFalse);
      // AI学習等の同意レコードは保存しない（terms/privacy のみ）
      expect(src.contains("'ai_training'"), isFalse);
      expect(src.contains('submitConsent'), isTrue);
    });
  });

  group('同意の保存', () {
    testWidgets('同意すると terms/privacy が現行バージョンで保存される', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意して登録を完了'));
      await tester.pumpAndSettle();

      expect(MockData.instance.consentedTermsVersion, LegalConfig.termsVersion);
      expect(MockData.instance.consentedPrivacyVersion,
          LegalConfig.privacyVersion);
    });

    testWidgets('保存失敗時は画面を維持し、エラーと再試行ボタンを表示', (tester) async {
      final failing = _FailingConsentRepository();
      await pump(tester, overrides: [
        consentRepositoryProvider.overrideWithValue(failing),
      ]);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意して登録を完了'));
      await tester.pumpAndSettle();

      // 画面は維持される
      expect(find.text('利用規約等への同意'), findsOneWidget);
      expect(find.textContaining('同意の保存に失敗しました'), findsOneWidget);
      expect(find.text('再試行する'), findsOneWidget);
      expect(MockData.instance.consentedTermsVersion, isNull);

      // 再試行で成功できる
      failing.shouldFail = false;
      await tester.tap(find.text('再試行する'));
      await tester.pumpAndSettle();
      expect(MockData.instance.consentedTermsVersion, LegalConfig.termsVersion);
      expect(failing.recordCalls, 2);
    });
  });

  group('同意せず終了', () {
    testWidgets('確認ダイアログで承認するとログアウトする', (tester) async {
      final auth = _StubAuthRepository();
      await pump(tester, overrides: [
        authRepositoryProvider.overrideWithValue(auth),
      ]);

      await tester.tap(find.text('同意せず終了'));
      await tester.pumpAndSettle();
      expect(find.text('同意せずに終了しますか？'), findsOneWidget);

      // 「戻る」ではログアウトしない
      await tester.tap(find.text('戻る'));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 0);

      await tester.tap(find.text('同意せず終了'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '同意せず終了').last);
      // 実アプリでは Router 遷移で dispose されるが、この隔離テストでは
      // CTA のローディング表示が残るため離散 pump で進める。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(auth.signOutCalls, 1);
    });
  });
}

/// 「同意して登録を完了 / 再試行する」CTA の有効判定ヘルパ。
/// UI-7 で固定ブランドの [ClosettaPrimaryButton]（FilledButton）へ置き換えた。
class AppButtonFinder {
  bool isEnabled(WidgetTester tester) {
    final button = tester.widget<FilledButton>(find.descendant(
      of: find.byKey(LegalConsentScreen.agreeButtonKey),
      matching: find.byType(FilledButton),
    ));
    return button.onPressed != null;
  }
}
