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

  /// 新規登録の確認メールを再送する（Phase UI-7A・追加のみ）。
  /// 既存のサインアップ処理・レート制限（Supabase 側）は変更しない。
  Future<void> resendSignUpConfirmation(String email) async {
    if (!Env.isSupabaseConfigured) return;
    try {
      await SupabaseClientProvider.auth.resend(
        type: OtpType.signup,
        email: email,
        emailRedirectTo: Env.authRedirectUrl,
      );
    } catch (e, st) {
      // メールアドレス以外の情報（トークン等）はログに出さない。
      logAuthError('[auth] resend signup email failed:', e, st);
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
      debugPrint('[auth][apple] stage=supabase-token');
      await SupabaseClientProvider.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: tokens.idToken,
        nonce: tokens.rawNonce,
      );
      debugPrint('[auth][apple] stage=session');
      // 氏名は初回認証時のみ返る。取得できた場合だけ metadata へ保存
      // （失敗してもログインは成功扱い）。
      await _saveAppleNameOnFirstLogin(tokens);
      return SocialSignInResult.success;
    } catch (e, st) {
      // 秘密情報（idToken / nonce 等）はログに出さない。
      logAuthError('[auth] sign in with apple failed:', e, st);
      rethrow;
    }
  }

  /// Apple の氏名を初回ログイン時のみ user metadata へ保存する。
  /// 既存 full_name がある場合は上書きしない。2回目以降の null は正常。
  Future<void> _saveAppleNameOnFirstLogin(AppleSignInTokens tokens) async {
    final given = tokens.givenName?.trim() ?? '';
    final family = tokens.familyName?.trim() ?? '';
    final parts = [if (family.isNotEmpty) family, if (given.isNotEmpty) given];
    if (parts.isEmpty) return;
    try {
      final meta = SupabaseClientProvider.auth.currentUser?.userMetadata ??
          const <String, dynamic>{};
      final existing = meta['full_name']?.toString().trim();
      if (existing != null && existing.isNotEmpty) return; // 既存名を上書きしない
      await SupabaseClientProvider.auth.updateUser(UserAttributes(data: {
        'full_name': parts.join(' '),
        if (given.isNotEmpty) 'given_name': given,
        if (family.isNotEmpty) 'family_name': family,
      }));
      debugPrint('[auth][apple] 氏名 metadata 保存（初回のみ）');
    } catch (e, st) {
      // 氏名保存の失敗でログインを失敗にしない。
      logAuthError('[auth][apple] name metadata save failed:', e, st);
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
