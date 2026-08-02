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

  /// メール6桁OTPを送信する（Phase PROD-5・パスワード認証の置換）。
  ///
  /// - 未登録メールは新規ユーザー作成（shouldCreateUser: true）
  /// - 登録済みメールは同じ user.id へログイン（メール一致で Google/Apple とは
  ///   自動統合しない：ID token による signInWithIdToken とは別経路）
  /// - マジックリンクではなくコードを主導線にする（Dashboard テンプレート側）
  /// - 登録済み/未登録をユーザーへ漏らさない（成功/失敗の文言を分けない）
  Future<void> sendEmailOtp(String email) async {
    if (!Env.isSupabaseConfigured) return;
    try {
      await SupabaseClientProvider.auth.signInWithOtp(
        email: email,
        shouldCreateUser: true,
      );
    } catch (e, st) {
      // メールアドレス・OTP はログに出さない（例外オブジェクトのみ整形）。
      logAuthError('[auth] send email otp failed:', e, st);
      rethrow;
    }
  }

  /// メール6桁OTPを検証してセッションを確立する（Phase PROD-5）。
  ///
  /// 成功で AuthResponse（session/user）を返す。誤コード・期限切れ・
  /// 再送後の旧コードは例外を投げる（呼び出し側で固定文言に変換する）。
  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    try {
      final response = await SupabaseClientProvider.auth.verifyOTP(
        email: email,
        token: token,
        type: OtpType.email,
      );
      // 検証したユーザーと確立された currentSession が一致しない場合は
      // 直ちにサインアウトして拒否する（別ユーザー混入の防御・§24）。
      final verifiedId = response.user?.id;
      final sessionId = SupabaseClientProvider.currentUserId;
      if (verifiedId == null || sessionId == null || verifiedId != sessionId) {
        await SupabaseClientProvider.auth.signOut();
        throw const AuthException(
            'Verified user does not match current session');
      }
      return response;
    } catch (e, st) {
      // OTP・メールはログに出さない。
      logAuthError('[auth] verify email otp failed:', e, st);
      rethrow;
    }
  }

  /// OTP を再送する（新しいコードを送信・Supabase 側レート制限に従う）。
  Future<void> resendEmailOtp(String email) => sendEmailOtp(email);

  /// Google ネイティブ sign-in → Supabase signInWithIdToken(provider: google)。
  /// キャンセルは cancelled（エラーにしない）。失敗は例外を投げる。
  ///
  /// **Google には nonce を渡さない。** Google の ID Token には nonce クレームが
  /// 無いため、Supabase 側へ nonce を渡すと gotrue が
  /// 「Passed nonce and nonce in id_token should either both exist or not」
  /// （HTTP 400）を返す。nonce 処理は Apple 専用（signInWithApple）に限定する。
  Future<SocialSignInResult> signInWithGoogle() async {
    debugPrint('[auth][google] stage=google_sign_in_started');
    final tokens = await _social.signInWithGoogle();
    if (tokens == null) {
      debugPrint('[auth][google] stage=google_sign_in_cancelled');
      return SocialSignInResult.cancelled;
    }
    if (!Env.isSupabaseConfigured) {
      debugPrint(
          '[auth][google] stage=google_sign_in_failed reason=not_configured');
      return SocialSignInResult.notConfigured;
    }
    // 交換直前の期待値（実値は出さない・§6）: idTokenPresent=true /
    // accessTokenPresent=true / noncePassed=false。
    debugPrint('[auth][google] stage=supabase_google_exchange_started '
        'idTokenPresent=${tokens.idToken.isNotEmpty} '
        'accessTokenPresent=${(tokens.accessToken ?? '').isNotEmpty} '
        'noncePassed=false');
    try {
      // provider=google では idToken + accessToken のみ。nonce 引数は付けない。
      await SupabaseClientProvider.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: tokens.idToken,
        accessToken: tokens.accessToken,
      );
      debugPrint('[auth][google] stage=supabase_google_exchange_succeeded');
      return SocialSignInResult.success;
    } on AuthException catch (e, st) {
      // 秘密情報（idToken / accessToken / nonce）は出さない。status/種別のみ。
      debugPrint('[auth][google] stage=supabase_google_exchange_failed '
          'errorType=${e.runtimeType} statusCode=${e.statusCode}');
      logAuthError('[auth] sign in with google failed:', e, st);
      rethrow;
    } catch (e, st) {
      debugPrint('[auth][google] stage=supabase_google_exchange_failed '
          'errorType=${e.runtimeType}');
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
    // ネイティブ側（Google）の失敗で Supabase signOut を飛ばさない（§10）。
    try {
      await _social.signOut();
    } catch (e, st) {
      logAuthError('[auth] native sign out failed (continue):', e, st);
    }
    await SupabaseClientProvider.auth.signOut();
    // 稀にセッションが残る場合の防御：もう一度だけ signOut を試みる（§24）。
    if (SupabaseClientProvider.auth.currentSession != null) {
      debugPrint('[auth] session remained after signOut → retry');
      await SupabaseClientProvider.auth.signOut();
    }
  }
}
