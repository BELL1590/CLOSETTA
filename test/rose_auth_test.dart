import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

/// Phase UI-7A：CLOSETTA Rose 専用ログイン・新規登録・確認メール・再設定UI。
/// 認証処理そのものは AuthRepository スタブで代替し、UI状態だけを検証する。
class _StubAuthRepository extends AuthRepository {
  bool loggedIn = false;
  SocialSignInResult googleResult = SocialSignInResult.cancelled;
  Object? googleError;
  Completer<void>? emailGate; // ログイン中（in-flight）状態の検証用
  final List<String> resentEmails = [];
  final List<String> resetEmails = [];

  @override
  bool get isLoggedIn => loggedIn;

  @override
  String? get currentUserId => loggedIn ? 'mock-user' : null;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> signInWithEmail(String email, String password) async {
    if (emailGate != null) await emailGate!.future;
  }

  @override
  Future<void> signUpWithEmail(String email, String password) async {}

  @override
  Future<SocialSignInResult> signInWithGoogle() async {
    if (googleError != null) throw googleError!;
    return googleResult;
  }

  @override
  Future<SocialSignInResult> signInWithApple() async =>
      SocialSignInResult.cancelled;

  @override
  Future<void> resendSignUpConfirmation(String email) async {
    resentEmails.add(email);
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetEmails.add(email);
  }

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

  Future<void> fillEmailPassword(WidgetTester tester,
      {String email = 'rose@example.com'}) async {
    await tester.enterText(find.byType(TextField).at(0), email);
    await tester.enterText(find.byType(TextField).at(1), 'password1');
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose ログインUI', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('おかえりなさい'), findsOneWidget);
      expect(find.text('CLOSETTAで今日の服を決めましょう'), findsOneWidget);
      expect(find.text('パスワードをお忘れですか？'), findsOneWidget);
      // 既存 standard の見出しは出ない
      expect(find.text('毎朝の「何着よう」を、もっとラクに。'), findsNothing);
    });

    testWidgets('standard では既存ログインUIのまま', (tester) async {
      await pump(tester);
      expect(find.text('毎朝の「何着よう」を、もっとラクに。'), findsOneWidget);
      expect(find.text('パスワードをお忘れですか？'), findsNothing);
      expect(find.text('CLOSETTAで今日の服を決めましょう'), findsNothing);
    });
  });

  group('新規登録モード・法務リンク', () {
    testWidgets('切替で登録コピーと規約同意文・準備中リンクを表示', (tester) async {
      useRose();
      await pump(tester);
      await tester.tap(find.text('アカウントを作る'));
      await tester.pumpAndSettle();

      expect(find.text('CLOSETTAをはじめる'), findsOneWidget);
      expect(find.text('手持ちの服を登録して、AIコーデを始めましょう'), findsOneWidget);
      expect(
          find.text('登録することで、利用規約とプライバシーポリシーに同意したものとみなされます。'),
          findsOneWidget);

      await tester.tap(find.text('利用規約'));
      await tester.pumpAndSettle();
      expect(find.text('利用規約 は準備中です'), findsOneWidget);
    });
  });

  group('メールログイン', () {
    testWidgets('未入力はバリデーションエラー（既存文言）', (tester) async {
      useRose();
      await pump(tester);
      await tester.tap(find.text('ログイン'));
      await tester.pump();
      expect(find.text('メールアドレスと6文字以上のパスワードを入力してください'),
          findsOneWidget);
    });

    testWidgets('パスワード表示切替（タップ領域48px）', (tester) async {
      useRose();
      await pump(tester);
      TextField password() =>
          tester.widget<TextField>(find.byType(TextField).at(1));
      expect(password().obscureText, isTrue);

      final toggle = find.byTooltip('パスワードを表示');
      final box = tester.getSize(toggle);
      expect(box.width, greaterThanOrEqualTo(44));
      expect(box.height, greaterThanOrEqualTo(44));

      await tester.tap(toggle);
      await tester.pump();
      expect(password().obscureText, isFalse);
      expect(find.byTooltip('パスワードを隠す'), findsOneWidget);
    });

    testWidgets('ログイン中は「ログインしています」＋CTA・SNSボタン無効（二重送信防止）',
        (tester) async {
      useRose();
      final stub = await pump(tester);
      stub.emailGate = Completer<void>();
      await fillEmailPassword(tester);
      await tester.tap(find.text('ログイン'));
      await tester.pump();

      expect(find.text('ログインしています'), findsOneWidget);
      // CTA は loading（onPressed null）
      final buttons = tester
          .widgetList<ElevatedButton>(find.byType(ElevatedButton))
          .toList();
      expect(buttons.every((b) => b.onPressed == null), isTrue);
      // Google ボタンも無効
      final google =
          tester.widget<OutlinedButton>(find.byType(OutlinedButton).first);
      expect(google.onPressed, isNull);

      stub.emailGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('ログインしています'), findsNothing);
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

  group('新規登録 → メール確認案内（§8）', () {
    Future<_StubAuthRepository> signUp(WidgetTester tester) async {
      final stub = await pump(tester);
      await tester.tap(find.text('アカウントを作る'));
      await tester.pumpAndSettle();
      await fillEmailPassword(tester);
      await tester.tap(find.text('新規登録'));
      await tester.pumpAndSettle();
      return stub;
    }

    testWidgets('セッション未確立なら確認メール案内を表示', (tester) async {
      useRose();
      await signUp(tester);
      expect(find.text('確認メールを送信しました'), findsOneWidget);
      expect(find.text('メール内のリンクを開いて登録を完了してください'), findsOneWidget);
      expect(find.text('rose@example.com'), findsOneWidget);
      expect(find.textContaining('迷惑メール'), findsOneWidget);
    });

    testWidgets('再送はスタブ経由で成功案内', (tester) async {
      useRose();
      final stub = await signUp(tester);
      await tester.tap(find.text('確認メールを再送'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(stub.resentEmails, ['rose@example.com']);
      expect(find.text('確認メールを再送しました'), findsOneWidget);
    });

    testWidgets('メールアドレスを変更するでフォームへ戻る', (tester) async {
      useRose();
      await signUp(tester);
      await tester.tap(find.text('メールアドレスを変更する'));
      await tester.pumpAndSettle();
      expect(find.text('CLOSETTAをはじめる'), findsOneWidget);
    });
  });

  group('パスワード再設定（§9）', () {
    testWidgets('メール入力 → 送信 → 送信済み案内', (tester) async {
      useRose();
      final stub = await pump(tester);
      await tester.tap(find.text('パスワードをお忘れですか？'));
      await tester.pumpAndSettle();

      expect(find.text('パスワードを再設定'), findsOneWidget);
      expect(find.text('登録したメールアドレスを入力してください'), findsOneWidget);

      await tester.enterText(
          find.byType(TextField).last, 'reset@example.com');
      await tester.tap(find.text('再設定メールを送る'));
      await tester.pumpAndSettle();

      expect(stub.resetEmails, ['reset@example.com']);
      expect(find.text('再設定メールを送信しました'), findsOneWidget);
      expect(find.text('メール内のリンクから新しいパスワードを設定してください'),
          findsOneWidget);
    });

    testWidgets('メール未入力はフィールド下にエラー', (tester) async {
      useRose();
      final stub = await pump(tester);
      await tester.tap(find.text('パスワードをお忘れですか？'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('再設定メールを送る'));
      await tester.pumpAndSettle();

      expect(find.text('メールアドレスを入力してください'), findsOneWidget);
      expect(stub.resetEmails, isEmpty);
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅・textScale 1.3 で overflow しない（ログイン/新規登録）',
        (tester) async {
      useRose();
      await pump(tester, size: const Size(320, 2400), textScale: 1.3);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('アカウントを作る'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
