import 'package:supabase_flutter/supabase_flutter.dart';
import '../../config/env.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 認証（Supabase Auth）。モックモードでは常にログイン済み扱い。
class AuthRepository {
  bool get isLoggedIn => Env.useMock ? true : SupabaseClientProvider.isLoggedIn;
  String? get currentUserId =>
      Env.useMock ? 'mock-user' : SupabaseClientProvider.currentUserId;

  User? get currentUser =>
      Env.useMock ? null : SupabaseClientProvider.currentUser;

  /// 認証状態の変化を監視（ルーティングのrefresh等に利用）
  Stream<AuthState> authStateChanges() {
    if (Env.useMock) return const Stream.empty();
    return SupabaseClientProvider.auth.onAuthStateChange;
  }

  Future<void> signInWithEmail(String email, String password) async {
    if (Env.useMock) return;
    await SupabaseClientProvider.auth
        .signInWithPassword(email: email, password: password);
  }

  Future<void> signUpWithEmail(String email, String password) async {
    if (Env.useMock) return;
    await SupabaseClientProvider.auth.signUp(email: email, password: password);
  }

  Future<void> sendPasswordReset(String email) async {
    if (Env.useMock) return;
    await SupabaseClientProvider.auth.resetPasswordForEmail(email);
  }

  Future<void> signOut() async {
    if (Env.useMock) return;
    await SupabaseClientProvider.auth.signOut();
  }
}
