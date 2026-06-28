import 'package:supabase_flutter/supabase_flutter.dart';
import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 認証（Supabase Auth）。**Supabase の currentSession を正とする。**
/// モックの自動ログインはしない（dev/test は USE_MOCK_AUTH か Provider override）。
class AuthRepository {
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
    await SupabaseClientProvider.auth
        .signInWithPassword(email: email, password: password);
  }

  Future<void> signUpWithEmail(String email, String password) async {
    if (!Env.isSupabaseConfigured) return;
    await SupabaseClientProvider.auth.signUp(email: email, password: password);
  }

  Future<void> sendPasswordReset(String email) async {
    if (!Env.isSupabaseConfigured) return;
    await SupabaseClientProvider.auth.resetPasswordForEmail(email);
  }

  Future<void> signOut() async {
    if (!Env.isSupabaseConfigured) return;
    await SupabaseClientProvider.auth.signOut();
  }
}
