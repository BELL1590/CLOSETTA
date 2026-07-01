import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/data/repositories/social_sign_in_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.26：Google/Apple サインインの結果ハンドリング。
/// Supabase 未設定（テスト環境）では notConfigured を返す（signInWithIdToken 手前まで到達）。
class _FakeSocial implements SocialSignInService {
  final GoogleSignInTokens? google;
  final AppleSignInTokens? apple;
  final Object? error;
  const _FakeSocial({this.google, this.apple, this.error});

  @override
  Future<GoogleSignInTokens?> signInWithGoogle() async {
    if (error != null) throw error!;
    return google;
  }

  @override
  Future<AppleSignInTokens?> signInWithApple() async {
    if (error != null) throw error!;
    return apple;
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  group('Google', () {
    test('キャンセル（null）は cancelled（エラーにしない）', () async {
      final repo = AuthRepository(const _FakeSocial(google: null));
      expect(await repo.signInWithGoogle(), SocialSignInResult.cancelled);
    });
    test('トークンあり・Supabase未設定は notConfigured（cancel判定を通過）', () async {
      final repo = AuthRepository(
          const _FakeSocial(google: GoogleSignInTokens(idToken: 'dummy')));
      expect(await repo.signInWithGoogle(), SocialSignInResult.notConfigured);
    });
    test('失敗は例外が伝播する', () async {
      final repo = AuthRepository(_FakeSocial(error: Exception('boom')));
      expect(() => repo.signInWithGoogle(), throwsA(isA<Exception>()));
    });
  });

  group('Apple', () {
    test('キャンセル（null）は cancelled', () async {
      final repo = AuthRepository(const _FakeSocial(apple: null));
      expect(await repo.signInWithApple(), SocialSignInResult.cancelled);
    });
    test('トークンあり・Supabase未設定は notConfigured', () async {
      final repo = AuthRepository(const _FakeSocial(
          apple: AppleSignInTokens(idToken: 'dummy', rawNonce: 'n')));
      expect(await repo.signInWithApple(), SocialSignInResult.notConfigured);
    });
    test('失敗は例外が伝播する', () async {
      final repo = AuthRepository(_FakeSocial(error: Exception('boom')));
      expect(() => repo.signInWithApple(), throwsA(isA<Exception>()));
    });
  });
}
