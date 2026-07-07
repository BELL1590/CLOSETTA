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
  testWidgets('notConfigured（トークンあり・Supabase未設定）で SnackBar が出る',
      (tester) async {
    // mock 環境では isSupabaseConfigured=false → notConfigured を返す。
    final repo = AuthRepository(
        const _FakeSocial(google: GoogleSignInTokens(idToken: 'dummy')));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Googleで続ける'));
    await tester.pump(); // signInWithGoogle 完了
    await tester.pump(); // SnackBar 表示フレーム

    expect(find.text('Googleログインに失敗しました。設定を確認してください。'),
        findsOneWidget);
  });

  testWidgets('cancelled（null）では SnackBar を出さない', (tester) async {
    final repo = AuthRepository(const _FakeSocial(google: null));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Googleで続ける'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('失敗しました'), findsNothing);
  });
}
