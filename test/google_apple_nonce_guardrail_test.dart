import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iOS Google ログインの nonce 不一致（HTTP 400）再発防止（ソース検査）。
///
/// - Google の signInWithIdToken には **nonce を渡さない**
///   （Google の id_token には nonce クレームが無いため）
/// - Apple の signInWithIdToken には rawNonce を渡す（維持）
/// - Google/Apple の交換は別メソッドに分離されている
void main() {
  final repo =
      File('lib/data/repositories/auth_repository.dart').readAsStringSync();
  final social = File('lib/data/repositories/social_sign_in_service.dart')
      .readAsStringSync();

  /// メソッド本文を大まかに切り出す（次の "  Future<" 直前まで）。
  String bodyOf(String source, String signatureStart) {
    final start = source.indexOf(signatureStart);
    expect(start, greaterThanOrEqualTo(0), reason: '$signatureStart が見つからない');
    final rest = source.substring(start + signatureStart.length);
    final nextIdx = rest.indexOf('\n  Future<');
    return nextIdx >= 0 ? rest.substring(0, nextIdx) : rest;
  }

  group('Google 交換（nonce を渡さない）', () {
    test('signInWithGoogle は provider: google で nonce を渡さない', () {
      final body =
          bodyOf(repo, 'Future<SocialSignInResult> signInWithGoogle()');
      expect(body.contains('OAuthProvider.google'), isTrue);
      expect(body.contains('idToken: tokens.idToken'), isTrue);
      expect(body.contains('accessToken: tokens.accessToken'), isTrue);
      // Google の交換ブロックに nonce: が現れないこと（再発防止の要）
      expect(body.contains('nonce:'), isFalse,
          reason: 'Google の signInWithIdToken に nonce を渡してはいけない');
    });
  });

  group('Apple 交換（nonce 維持）', () {
    test('signInWithApple は provider: apple で rawNonce を渡す', () {
      final body = bodyOf(repo, 'Future<SocialSignInResult> signInWithApple()');
      expect(body.contains('OAuthProvider.apple'), isTrue);
      expect(body.contains('nonce: tokens.rawNonce'), isTrue);
    });

    test('Apple SDK には hashedNonce、Supabase には rawNonce（分離）', () {
      // ネイティブ側: Apple へは SHA-256 済み、束には rawNonce を保持
      expect(social.contains('sha256.convert(utf8.encode(rawNonce))'), isTrue);
      expect(social.contains('nonce: hashedNonce'), isTrue); // Apple SDK へ
      expect(social.contains('rawNonce: rawNonce'), isTrue); // 束へ
    });
  });

  group('Provider 分離', () {
    test('Google と Apple の交換は別メソッド', () {
      expect(repo.contains('Future<SocialSignInResult> signInWithGoogle()'),
          isTrue);
      expect(repo.contains('Future<SocialSignInResult> signInWithApple()'),
          isTrue);
    });

    test('診断ログに noncePassed=false を残す（秘密情報は出さない）', () {
      expect(repo.contains('noncePassed=false'), isTrue);
      // idToken / accessToken / nonce の実値をログに出していないこと
      expect(repo.contains(r'idToken=${tokens.idToken}'), isFalse);
      expect(repo.contains(r'accessToken=${tokens.accessToken}'), isFalse);
    });
  });
}
