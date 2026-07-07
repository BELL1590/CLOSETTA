import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../config/env.dart';
import '../../core/utils/auth_error_log.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import 'social_sign_in_service.dart';

/// SNS サインインの結果（Phase 5.26）。
enum SocialSignInResult {
  success,
  cancelled,
  notConfigured, // Supabase 未設定（dev/test）
}

/// 認証（Supabase Auth）。**Supabase の currentSession を正とする。**
/// モックの自動ログインはしない（dev/test は USE_MOCK_AUTH か Provider override）。
class AuthRepository {
  final SocialSignInService _social;

  AuthRepository([SocialSignInService? social])
      : _social = social ?? const DefaultSocialSignInService();

  /// Supabase が未設定なら常に未ログイン（Home へ逃がさない）。
  bool get isLoggedIn =>
      Env.isSupabaseConfigured && SupabaseClientProvider.isLoggedIn;

  String? get currentUserId =>
      Env.isSupabaseConfigured ? SupabaseClientProvider.currentUserId : null;

  User? get currentUser =>
      Env.isSupabaseConfigured ? SupabaseClientProvider.currentUser : null;

  /// 認証状態の変化を監視（ルーティングのrefresh等に利用）
  Stream<AuthState> authStateChanges() {
    if (!Env.isSupabaseConfigured) return const Stream.empty();
    return SupabaseClientProvider.auth.onAuthStateChange;
  }

  Future<void> signInWithEmail(String email, String password) async {
    if (!Env.isSupabaseConfigured) return;
    try {
      await SupabaseClientProvider.auth
          .signInWithPassword(email: email, password: password);
    } catch (e, st) {
      // password はログに出さない（例外オブジェクトのみ整形）。
      logAuthError('[auth] sign in failed:', e, st);
      rethrow;
    }
  }

  Future<void> signUpWithEmail(String email, String password) async {
    if (!Env.isSupabaseConfigured) return;
    try {
      // メール確認リンクの戻り先を Deep Link に固定（localhost:3000 へ飛ばさない）。
      await SupabaseClientProvider.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: Env.authRedirectUrl,
      );
    } catch (e, st) {
      logAuthError('[auth] sign up failed:', e, st);
      rethrow;
    }
  }

  Future<void> sendPasswordReset(String email) async {
    if (!Env.isSupabaseConfigured) return;
    // 再設定リンクの戻り先も同じ Deep Link に固定する。
    await SupabaseClientProvider.auth.resetPasswordForEmail(
      email,
      redirectTo: Env.authRedirectUrl,
    );
  }

  /// Google ネイティブ sign-in → Supabase signInWithIdToken(provider: google)。
  /// キャンセルは cancelled（エラーにしない）。失敗は例外を投げる。
  Future<SocialSignInResult> signInWithGoogle() async {
    debugPrint('[auth] Googleログイン開始');
    final tokens = await _social.signInWithGoogle();
    if (tokens == null) {
      debugPrint('[auth] Googleログイン: cancelled（tokens=null）');
      return SocialSignInResult.cancelled;
    }
    if (!Env.isSupabaseConfigured) {
      debugPrint('[auth] Googleログイン: notConfigured（Supabase未設定）');
      return SocialSignInResult.notConfigured;
    }
    try {
      debugPrint('[auth] signInWithIdToken(provider: google) 呼び出し');
      await SupabaseClientProvider.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: tokens.idToken,
        accessToken: tokens.accessToken,
      );
      debugPrint('[auth] signInWithIdToken 成功（Googleログイン完了）');
      return SocialSignInResult.success;
    } catch (e, st) {
      // 秘密情報（idToken / accessToken 等）はログに出さない。
      logAuthError('[auth] sign in with google failed:', e, st);
      rethrow;
    }
  }

  /// Apple ネイティブ sign-in → Supabase signInWithIdToken(provider: apple)。
  /// キャンセルは cancelled（エラーにしない）。失敗は例外を投げる。
  Future<SocialSignInResult> signInWithApple() async {
    final tokens = await _social.signInWithApple();
    if (tokens == null) return SocialSignInResult.cancelled;
    if (!Env.isSupabaseConfigured) return SocialSignInResult.notConfigured;
    try {
      await SupabaseClientProvider.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: tokens.idToken,
        nonce: tokens.rawNonce,
      );
      return SocialSignInResult.success;
    } catch (e, st) {
      // 秘密情報（idToken / nonce 等）はログに出さない。
      logAuthError('[auth] sign in with apple failed:', e, st);
      rethrow;
    }
  }

  Future<void> signOut() async {
    // mock / Supabase 未設定（テスト含む）ではネイティブ SDK に触れない。
    if (!Env.isSupabaseConfigured) return;
    // ネイティブ側（Google）もベストエフォートでサインアウト。
    await _social.signOut();
    await SupabaseClientProvider.auth.signOut();
  }
}
