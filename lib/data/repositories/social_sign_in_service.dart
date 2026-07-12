import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../config/env.dart';

/// ネイティブ SNS サインインで取得したトークン束（Phase 5.26）。
/// idToken 等の秘密情報はログに出さないこと。
class GoogleSignInTokens {
  final String idToken;
  final String? accessToken;
  const GoogleSignInTokens({required this.idToken, this.accessToken});
}

class AppleSignInTokens {
  final String idToken;
  final String rawNonce;
  final String? displayName;

  /// Apple が初回認証時のみ返す氏名（2回目以降は null で正常）。
  final String? givenName;
  final String? familyName;

  const AppleSignInTokens({
    required this.idToken,
    required this.rawNonce,
    this.displayName,
    this.givenName,
    this.familyName,
  });
}

/// ネイティブ sign-in を抽象化（テスト時は差し替え可能）。
/// キャンセル時は null を返す（エラーにしない）。失敗時は例外を投げる。
abstract class SocialSignInService {
  Future<GoogleSignInTokens?> signInWithGoogle();
  Future<AppleSignInTokens?> signInWithApple();
  Future<void> signOut();
}

/// 実装（google_sign_in / sign_in_with_apple / crypto を使用）。
class DefaultSocialSignInService implements SocialSignInService {
  const DefaultSocialSignInService();

  /// iOS 実機か（テスト/Web/Android では false）。
  bool get _isIOS =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  GoogleSignIn _google() => GoogleSignIn(
        scopes: const ['email'],
        // iOS はネイティブ GIDSignIn に iOS Client ID が必須。Android は null。
        clientId: (_isIOS && Env.iosGoogleClientId.isNotEmpty)
            ? Env.iosGoogleClientId
            : null,
        serverClientId: Env.googleServerClientId.isEmpty
            ? null
            : Env.googleServerClientId,
      );

  /// ネイティブ SDK を呼ぶ前に設定不足を検出する（クラッシュ回避）。
  void _validateGoogleConfiguration() {
    if (Env.googleServerClientId.trim().isEmpty) {
      throw const SocialSignInException(
          'google', 'Googleログインの設定が不足しています。');
    }
    // iOS は clientId 未設定だとネイティブ GIDSignIn がクラッシュする。
    if (_isIOS && Env.iosGoogleClientId.trim().isEmpty) {
      throw const SocialSignInException(
          'google', 'Googleログインの設定が不足しています。');
    }
  }

  @override
  Future<GoogleSignInTokens?> signInWithGoogle() async {
    // 設定不足なら SDK を呼ぶ前に安全に止める（NSInvalidArgumentException 回避）。
    _validateGoogleConfiguration();
    // 設定値の有無だけログ（Client ID 実値は出さない）。
    debugPrint('[auth][google] stage=initialize '
        'iosClientId=${_isIOS ? (Env.iosGoogleClientId.isEmpty ? '未設定' : '設定済み') : 'N/A'} '
        'serverClientId=${Env.googleServerClientId.isEmpty ? '未設定' : '設定済み'}');
    try {
      debugPrint('[auth][google] stage=authenticate GoogleSignIn.signIn() 呼び出し');
      final account = await _google().signIn();
      if (account == null) {
        debugPrint('[auth][google] stage=authenticate cancelled（signIn=null）');
        return null; // キャンセル
      }
      // email のみログ（表示名・写真URL等は出さない）。
      debugPrint('[auth][google] stage=google-token アカウント取得 '
          'email=${account.email}');
      final auth = await account.authentication;
      final idToken = auth.idToken;
      // 実値は絶対に出さない。あり/なしのみ。
      debugPrint('[auth][google] stage=google-token '
          'idToken=${idToken != null ? 'あり' : 'なし'} '
          'accessToken=${auth.accessToken != null ? 'あり' : 'なし'}');
      if (idToken == null) {
        debugPrint('[auth][google] stage=google-token idTokenなし → 例外');
        throw const SocialSignInException(
            'google', 'idToken を取得できませんでした（Client ID 設定を確認）');
      }
      return GoogleSignInTokens(
          idToken: idToken, accessToken: auth.accessToken);
    } on PlatformException catch (e) {
      // iOS の GIDClientID / URL scheme 設定不備等。クラッシュではなく
      // UI エラーとして扱う（code のみログ・token/秘密情報は出さない）。
      debugPrint('[auth][google] stage=authenticate '
          'PlatformException code=${e.code}');
      if (e.code == 'sign_in_canceled') return null; // キャンセル扱い
      throw SocialSignInException(
          'google', 'Googleログインを開始できませんでした（${e.code}）');
    }
  }

  @override
  Future<AppleSignInTokens?> signInWithApple() async {
    // nonce は Apple へ SHA-256、Supabase へ raw を渡す（値はログに出さない）。
    debugPrint('[auth][apple] stage=nonce');
    final rawNonce = _generateNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    try {
      debugPrint('[auth][apple] stage=authenticate');
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
      final idToken = credential.identityToken;
      debugPrint('[auth][apple] stage=apple-token '
          'identityToken=${idToken != null ? 'あり' : 'なし'}');
      if (idToken == null || idToken.isEmpty) {
        throw const SocialSignInException(
            'apple', 'Apple認証情報を取得できませんでした。');
      }
      final given = credential.givenName?.trim();
      final family = credential.familyName?.trim();
      final name = [given, family]
          .where((e) => e != null && e.isNotEmpty)
          .join(' ');
      return AppleSignInTokens(
        idToken: idToken,
        rawNonce: rawNonce,
        displayName: name.isEmpty ? null : name,
        givenName: (given == null || given.isEmpty) ? null : given,
        familyName: (family == null || family.isEmpty) ? null : family,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        debugPrint('[auth][apple] canceled');
        return null; // キャンセル（UIエラーにしない）
      }
      debugPrint('[auth][apple] failed '
          'type=SignInWithAppleAuthorizationException code=${e.code.name}');
      throw const SocialSignInException('apple', 'Appleログインに失敗しました。');
    } on PlatformException catch (e) {
      // entitlement / capability 不備等。クラッシュではなく UI エラーへ。
      debugPrint('[auth][apple] failed type=PlatformException code=${e.code}');
      throw SocialSignInException(
          'apple', 'Appleログインを開始できませんでした（${e.code}）');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _google().signOut();
    } catch (_) {
      // Apple はアプリ側サインアウト不要。Google 失敗も致命的ではない。
    }
  }

  static String _generateNonce([int length = 32]) {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }
}

/// SNS サインインの失敗（idToken 等の秘密情報は含めない）。
class SocialSignInException implements Exception {
  final String provider;
  final String message;
  const SocialSignInException(this.provider, this.message);
  @override
  String toString() => 'SocialSignInException($provider): $message';
}
