import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, AuthResponse;

/// テスト用の AuthRepository フェイク（Supabase 非接続）。
/// `loggedIn` を切り替えることで未ログイン/ログイン済みを表現する。
class FakeAuthRepository extends AuthRepository {
  bool loggedIn;
  final List<String> sentOtpEmails = [];
  final List<String> verifiedEmails = [];
  FakeAuthRepository({this.loggedIn = false});

  @override
  bool get isLoggedIn => loggedIn;

  @override
  String? get currentUserId => loggedIn ? 'mock-user' : null;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> sendEmailOtp(String email) async {
    sentOtpEmails.add(email);
  }

  @override
  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    verifiedEmails.add(email);
    loggedIn = true;
    return AuthResponse();
  }

  @override
  Future<void> signOut() async {
    loggedIn = false;
  }
}
