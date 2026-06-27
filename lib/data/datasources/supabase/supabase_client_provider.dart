import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/env.dart';

/// Supabase 初期化・クライアント参照のラッパ
class SupabaseClientProvider {
  /// モックモードでは初期化をスキップする
  static Future<void> initialize() async {
    if (Env.useMock) return;
    await Supabase.initialize(
      url: Env.supabaseUrl,
      anonKey: Env.supabaseAnonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
  static GoTrueClient get auth => client.auth;

  static User? get currentUser => Env.useMock ? null : auth.currentUser;
  static String? get currentUserId => currentUser?.id;
  static bool get isLoggedIn => currentUser != null;
}
