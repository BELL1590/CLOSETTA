/// 環境変数管理
///
/// 値は `--dart-define` で注入する（APIキーをソースに埋め込まない）。
///   flutter run \
///     --dart-define=SUPABASE_URL=https://xxx.supabase.co \
///     --dart-define=SUPABASE_ANON_KEY=eyxxx
///
/// AI の API キーはここに置かない。必ず Edge Functions 側に置く。
class Env {
  static const String supabaseUrl =
      String.fromEnvironment('SUPABASE_URL', defaultValue: '');

  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

  /// 明示的にモックを強制したい場合に指定
  static const bool _forceMock =
      bool.fromEnvironment('USE_MOCK_BACKEND', defaultValue: false);

  /// Supabase が設定済みか
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// モックモードか（Supabase 未設定 or 明示指定）
  static bool get useMock => _forceMock || !isSupabaseConfigured;
}
