import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, AuthResponse;

/// Phase PROD-5：CLOSETTA Rose 専用ログイン（SNS + メール6桁OTP）。
/// 認証処理そのものは AuthRepository スタブで代替し、UI状態だけを検証する。
class _StubAuthRepository extends AuthRepository {
  bool loggedIn = false;
  SocialSignInResult googleResult = SocialSignInResult.cancelled;
  Object? googleError;
  Object? sendError;
  Object? verifyError;
  final List<String> sentOtpEmails = [];
  final List<String> resentOtpEmails = [];
  final List<String> verifiedEmails = [];

  @override
  bool get isLoggedIn => loggedIn;

  @override
  String? get currentUserId => loggedIn ? 'mock-user' : null;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> sendEmailOtp(String email) async {
    if (sendError != null) throw sendError!;
    sentOtpEmails.add(email);
  }

  @override
  Future<void> resendEmailOtp(String email) async {
    resentOtpEmails.add(email);
  }

  @override
  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    if (verifyError != null) throw verifyError!;
    verifiedEmails.add(email);
    loggedIn = true;
    return AuthResponse();
  }

  @override
  Future<SocialSignInResult> signInWithGoogle() async {
    if (googleError != null) throw googleError!;
    return googleResult;
  }

  @override
  Future<SocialSignInResult> signInWithApple() async =>
      SocialSignInResult.cancelled;

  @override
  Future<void> signOut() async {
    loggedIn = false;
  }
}

void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  Future<_StubAuthRepository> pump(WidgetTester tester,
      {Size size = const Size(390, 2400), double textScale = 1.0}) async {
    final stub = _StubAuthRepository();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(stub)],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const AuthScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return stub;
  }

  /// メール入力段階まで進めてメールを入力する。
  Future<void> goToEmail(WidgetTester tester,
      {String email = 'rose@example.com'}) async {
    await tester.tap(find.text('メールで続ける'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, email);
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose ログインUI', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('おかえりなさい'), findsOneWidget);
      expect(find.text('CLOSETTAで今日の服を決めましょう'), findsOneWidget);
      // 既存 standard の見出しは出ない
      expect(find.text('毎朝の「何着よう」を、もっとラクに。'), findsNothing);
    });

    testWidgets('standard では既存ログイン見出し', (tester) async {
      await pump(tester);
      expect(find.text('毎朝の「何着よう」を、もっとラクに。'), findsOneWidget);
      expect(find.text('CLOSETTAで今日の服を決めましょう'), findsNothing);
    });

    testWidgets('パスワード認証の痕跡が無い（新規登録タブ・再設定なし）',
        (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('パスワードをお忘れですか？'), findsNothing);
      expect(find.text('アカウントを作る'), findsNothing);
      expect(find.text('パスワード（6文字以上）'), findsNothing);
      expect(find.byTooltip('パスワードを表示'), findsNothing);
    });
  });

  group('メール6桁OTPフロー（Rose）', () {
    testWidgets('メールで続ける → メール入力 → コード送信でOTP段階へ',
        (tester) async {
      useRose();
      final stub = await pump(tester);
      expect(find.text('メールで続ける'), findsOneWidget);

      await goToEmail(tester);
      expect(find.text('入力したメールアドレスに6桁の認証コードを送ります'),
          findsOneWidget);

      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      await tester.pump();
      expect(stub.sentOtpEmails, ['rose@example.com']);
      expect(find.text('認証コードを入力'), findsOneWidget);
      // メールはマスク表示（§8）
      expect(find.textContaining('ro***@example.com'), findsOneWidget);
    });

    testWidgets('不正メールは送信せずエラー文言', (tester) async {
      useRose();
      final stub = await pump(tester);
      await goToEmail(tester, email: 'not-an-email');
      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      expect(stub.sentOtpEmails, isEmpty);
      expect(find.text('メールアドレスを確認してください'), findsOneWidget);
    });

    testWidgets('6桁OTP検証成功で verifyEmailOtp が呼ばれる', (tester) async {
      useRose();
      final stub = await pump(tester);
      await goToEmail(tester);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, '123456');
      await tester.tap(find.text('認証する'));
      await tester.pump();
      await tester.pump();
      expect(stub.verifiedEmails, ['rose@example.com']);
    });

    testWidgets('誤コード（6桁でない）は検証せずエラー', (tester) async {
      useRose();
      final stub = await pump(tester);
      await goToEmail(tester);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, '123');
      await tester.tap(find.text('認証する'));
      await tester.pump();
      expect(stub.verifiedEmails, isEmpty);
      expect(find.text('認証コードが正しくありません'), findsOneWidget);
    });

    testWidgets('再送はクールダウン中は無効・メールアドレス変更で戻れる',
        (tester) async {
      useRose();
      final stub = await pump(tester);
      await goToEmail(tester);
      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      await tester.pump();

      // 送信直後は 60 秒クールダウン → 「コードを再送（NN秒）」で無効
      expect(find.textContaining('コードを再送（'), findsOneWidget);
      final resend = tester.widget<TextButton>(find.ancestor(
        of: find.textContaining('コードを再送（'),
        matching: find.byType(TextButton),
      ));
      expect(resend.onPressed, isNull);

      // メールアドレスを変更で入力段階へ戻る
      await tester.tap(find.text('メールアドレスを変更'));
      await tester.pump();
      expect(find.text('入力したメールアドレスに6桁の認証コードを送ります'),
          findsOneWidget);
      expect(stub.resentOtpEmails, isEmpty);
    });
  });

  group('SNSログインのキャンセル・失敗', () {
    testWidgets('Googleキャンセルは控えめな案内（SnackBarなし）', (tester) async {
      useRose();
      final stub = await pump(tester);
      stub.googleResult = SocialSignInResult.cancelled;
      await tester.tap(find.text('Googleで続ける'));
      await tester.pumpAndSettle();

      expect(find.text('ログインはキャンセルされました'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Google失敗は既存のSnackBar案内', (tester) async {
      useRose();
      final stub = await pump(tester);
      stub.googleError = Exception('boom');
      await tester.tap(find.text('Googleで続ける'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Googleログインに失敗しました。設定を確認してください。'),
          findsOneWidget);
    });
  });

  group('レイアウト', () {
    testWidgets('Rose 320px・textScale 1.3 で overflow しない（各段階）',
        (tester) async {
      useRose();
      await pump(tester, size: const Size(320, 2400), textScale: 1.3);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('メールで続ける'));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField).first, 'rose@example.com');
      await tester.tap(find.text('認証コードを送る'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
