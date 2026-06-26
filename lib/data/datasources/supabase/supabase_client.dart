import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/env.dart';

/// Supabase 初期化・クライアント参照のラッパ
class SupabaseService {
  static Future<void> initialize() async {
    if (!Env.isConfigured) {
      // 未設定でもUI確認できるよう初期化をスキップ（モックモード）
      return;
    }
    await Supabase.initialize(
      url: Env.supabaseUrl,
      anonKey: Env.supabaseAnonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;

  static GoTrueClient get auth => client.auth;

  static User? get currentUser => Env.isConfigured ? auth.currentUser : null;

  static bool get isLoggedIn => currentUser != null;
}
