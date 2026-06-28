import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

/// テスト用の AuthRepository フェイク（Supabase 非接続）。
/// `loggedIn` を切り替えることで未ログイン/ログイン済みを表現する。
class FakeAuthRepository extends AuthRepository {
  bool loggedIn;
  FakeAuthRepository({this.loggedIn = false});

  @override
  bool get isLoggedIn => loggedIn;

  @override
  String? get currentUserId => loggedIn ? 'mock-user' : null;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> signInWithEmail(String email, String password) async {
    loggedIn = true;
  }

  @override
  Future<void> signUpWithEmail(String email, String password) async {
    loggedIn = true;
  }

  @override
  Future<void> signOut() async {
    loggedIn = false;
  }
}
