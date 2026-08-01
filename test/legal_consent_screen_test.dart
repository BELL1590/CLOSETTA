import 'package:closetta/config/legal_config.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/data/repositories/consent_repository.dart';
import 'package:closetta/features/legal/legal_content.dart';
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
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    testWidgets('利用規約リンクで規約が開き、戻るとチェック状態が保持される',
        (tester) async {
      await pump(tester);
      // 先にチェックしてから遷移する
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();

      await tester.tap(find.text('利用規約を確認する'));
      await tester.pumpAndSettle();
      expect(find.textContaining('第1条'), findsOneWidget);

      // 戻る（チェック状態が維持されていること）
      await tester.pageBack();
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
  });

  group('同意の保存', () {
    testWidgets('同意すると terms/privacy が現行バージョンで保存される',
        (tester) async {
      await pump(tester);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同意して登録を完了'));
      await tester.pumpAndSettle();

      expect(MockData.instance.consentedTermsVersion, LegalConfig.termsVersion);
      expect(
          MockData.instance.consentedPrivacyVersion, LegalConfig.privacyVersion);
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
class AppButtonFinder {
  bool isEnabled(WidgetTester tester) {
    final buttons =
        tester.widgetList<ElevatedButton>(find.byType(ElevatedButton));
    if (buttons.isEmpty) return false;
    return buttons.any((b) => b.onPressed != null);
  }
}
