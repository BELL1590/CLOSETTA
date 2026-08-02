import 'package:closetta/core/providers.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/data/repositories/social_sign_in_service.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.31.4：Google ログイン失敗/キャンセル時の UI（SnackBar）。
class _FakeSocial implements SocialSignInService {
  final GoogleSignInTokens? google;
  const _FakeSocial({this.google});

  @override
  Future<GoogleSignInTokens?> signInWithGoogle() async => google;
  @override
  Future<AppleSignInTokens?> signInWithApple() async => null;
  @override
  Future<void> signOut() async {}
}

Widget _app(AuthRepository repo) => ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(home: AuthScreen()),
    );

void main() {
  testWidgets('notConfigured（トークンあり・Supabase未設定）は設定不備を露出しない', (tester) async {
    // mock 環境では isSupabaseConfigured=false → notConfigured を返す。
    final repo = AuthRepository(
        const _FakeSocial(google: GoogleSignInTokens(idToken: 'dummy')));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Googleで続ける'));
    await tester.pump(); // signInWithGoogle 完了
    await tester.pump(); // エラー表示フレーム

    // UI-9 §3：一般ユーザーへ「設定を確認してください」と出さない。
    expect(find.textContaining('設定を確認してください'), findsNothing);
    expect(find.byKey(AuthScreen.errorKey), findsOneWidget);
    expect(find.textContaining('現在、このログイン方法を利用できません'), findsOneWidget);
  });

  testWidgets('cancelled（null）ではエラーを出さない', (tester) async {
    final repo = AuthRepository(const _FakeSocial(google: null));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Googleで続ける'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('失敗しました'), findsNothing);
    expect(find.byKey(AuthScreen.errorKey), findsNothing);
    // キャンセルは控えめな案内として出す
    expect(find.byKey(AuthScreen.noticeKey), findsOneWidget);
    expect(find.text('ログインはキャンセルされました'), findsOneWidget);
  });
}
