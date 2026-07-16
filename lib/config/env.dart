import 'package:flutter_dotenv/flutter_dotenv.dart';

/// 環境変数管理
///
/// 優先度: .env（flutter_dotenv）→ --dart-define。
/// 値が空ならモックモードで起動する（オフラインUI確認用）。
/// AI/Service Role キーはここに置かない（Edge Functions 側で管理）。
class Env {
  static String _dotenv(String key) {
    if (dotenv.isInitialized) {
      final v = dotenv.maybeGet(key);
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  static String get supabaseUrl {
    final v = _dotenv('SUPABASE_URL');
    return v.isNotEmpty
        ? v
        : const String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  }

  static String get supabaseAnonKey {
    final v = _dotenv('SUPABASE_ANON_KEY');
    return v.isNotEmpty
        ? v
        : const String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
  }

  static String get appEnv {
    final v = _dotenv('APP_ENV');
    return v.isNotEmpty ? v : 'development';
  }

  /// 明示的にモックを強制する（--dart-define=USE_MOCK_BACKEND=true）
  static const bool _forceMock =
      bool.fromEnvironment('USE_MOCK_BACKEND', defaultValue: false);

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// データ層のモックモードか（Supabase 未設定 or 明示指定）。
  /// 認証の自動ログインとは無関係（リポジトリが MockData を返すだけ）。
  static bool get useMock => _forceMock || !isSupabaseConfigured;

  /// モック自動ログイン（dev/test 専用）。
  /// 通常起動では false。本番では絶対に true にしない。
  /// 例: flutter run --dart-define=USE_MOCK_AUTH=true（オフラインdev/demo用）
  static const bool useMockAuth =
      bool.fromEnvironment('USE_MOCK_AUTH', defaultValue: false);

  /// 開発ビルドか（APP_ENV != production）。開発専用UIの出し分けに使う。
  static bool get isDev => appEnv != 'production';

  /// Google native sign-in 用の Web Client ID（idToken 取得に必要）。
  /// これは公開情報の Client ID（Client Secret ではない）。GCP の「ウェブ アプリケーション」
  /// タイプの OAuth Client ID を使う（Android Client ID ではない）。
  /// 優先度: .env → --dart-define → 既定値。
  static const String _googleServerClientIdDefault =
      '108132844198-mnrnatpm82umban52jullm0rltbsf47t.apps.googleusercontent.com';

  static String get googleServerClientId {
    final v = _dotenv('GOOGLE_SERVER_CLIENT_ID');
    if (v.isNotEmpty) return v;
    const fromDefine =
        String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID', defaultValue: '');
    return fromDefine.isNotEmpty ? fromDefine : _googleServerClientIdDefault;
  }

  /// Google native sign-in 用の iOS Client ID（GCP「iOS」タイプ・Bundle: jp.closetta.app）。
  /// iOS では GoogleSignIn(clientId:) に明示的に渡す（未設定だとネイティブ
  /// GIDSignIn が NSInvalidArgumentException でクラッシュするため）。
  /// 公開情報の Client ID（Secret ではない）。優先度: .env → --dart-define。
  /// 既定値は置かない（プロジェクト固有・空なら呼び出し側でガードする）。
  static String get iosGoogleClientId {
    final v = _dotenv('IOS_GOOGLE_CLIENT_ID');
    if (v.isNotEmpty) return v;
    return const String.fromEnvironment('IOS_GOOGLE_CLIENT_ID',
        defaultValue: '');
  }

  /// メール確認・パスワード再設定リンクの戻り先（Deep Link）。
  /// 既定は Deep Link スキーム（closetta://auth-callback）。localhost には戻さない。
  /// Supabase Dashboard の Site URL / Redirect URLs にも同値を登録すること。
  /// 優先度: .env → --dart-define → 既定値。
  static const String _authRedirectUrlDefault = 'closetta://auth-callback';

  static String get authRedirectUrl {
    final v = _dotenv('AUTH_REDIRECT_URL');
    if (v.isNotEmpty) return v;
    const fromDefine =
        String.fromEnvironment('AUTH_REDIRECT_URL', defaultValue: '');
    return fromDefine.isNotEmpty ? fromDefine : _authRedirectUrlDefault;
  }

  // ---- RevenueCat（Phase PROD-2）----
  // クライアントに置いてよいのは「公開 Platform API Key」のみ。
  // Secret API Key / Webhook Secret は Edge Function 側でのみ扱う（ここには置かない）。
  // 優先度: .env → --dart-define。既定値は置かない（未設定なら購入は disabled）。

  /// iOS 用 RevenueCat 公開 API キー（App Store）。
  static String get revenueCatIosKey {
    final v = _dotenv('REVENUECAT_IOS_PUBLIC_API_KEY');
    if (v.isNotEmpty) return v;
    return const String.fromEnvironment('REVENUECAT_IOS_PUBLIC_API_KEY',
        defaultValue: '');
  }

  /// Android 用 RevenueCat 公開 API キー（Google Play）。
  static String get revenueCatAndroidKey {
    final v = _dotenv('REVENUECAT_ANDROID_PUBLIC_API_KEY');
    if (v.isNotEmpty) return v;
    return const String.fromEnvironment('REVENUECAT_ANDROID_PUBLIC_API_KEY',
        defaultValue: '');
  }

  /// Premium entitlement 識別子（Dashboard と一致させる）。既定は 'premium'。
  static String get revenueCatPremiumEntitlementId {
    final v = _dotenv('REVENUECAT_PREMIUM_ENTITLEMENT_ID');
    if (v.isNotEmpty) return v;
    const fromDefine = String.fromEnvironment(
        'REVENUECAT_PREMIUM_ENTITLEMENT_ID',
        defaultValue: '');
    return fromDefine.isNotEmpty ? fromDefine : 'premium';
  }

  // ---- AdMob（Phase PROD-3）----
  // Ad Unit ID は秘密情報ではないが、テスト/本番の取り違えを防ぐため
  // .env / --dart-define で注入する。既定値は置かない（未設定なら広告なし）。
  // Debug では ADS_USE_TEST_IDS=true（既定）で Google 公式テストIDを使う。

  static String _adsEnv(String key) {
    final v = _dotenv(key);
    if (v.isNotEmpty) return v;
    // String.fromEnvironment は const 必須のためキー毎に分岐する。
    switch (key) {
      case 'ADMOB_ANDROID_BANNER_AD_UNIT_ID':
        return const String.fromEnvironment('ADMOB_ANDROID_BANNER_AD_UNIT_ID',
            defaultValue: '');
      case 'ADMOB_IOS_BANNER_AD_UNIT_ID':
        return const String.fromEnvironment('ADMOB_IOS_BANNER_AD_UNIT_ID',
            defaultValue: '');
      case 'ADMOB_ANDROID_REWARDED_AD_UNIT_ID':
        return const String.fromEnvironment(
            'ADMOB_ANDROID_REWARDED_AD_UNIT_ID',
            defaultValue: '');
      case 'ADMOB_IOS_REWARDED_AD_UNIT_ID':
        return const String.fromEnvironment('ADMOB_IOS_REWARDED_AD_UNIT_ID',
            defaultValue: '');
      default:
        return '';
    }
  }

  static String get admobAndroidBannerAdUnitId =>
      _adsEnv('ADMOB_ANDROID_BANNER_AD_UNIT_ID');
  static String get admobIosBannerAdUnitId =>
      _adsEnv('ADMOB_IOS_BANNER_AD_UNIT_ID');
  static String get admobAndroidRewardedAdUnitId =>
      _adsEnv('ADMOB_ANDROID_REWARDED_AD_UNIT_ID');
  static String get admobIosRewardedAdUnitId =>
      _adsEnv('ADMOB_IOS_REWARDED_AD_UNIT_ID');

  /// Debug 時に Google 公式テストIDを使うか（既定 true）。
  /// Release ではこのフラグに関わらずテストIDを拒否する。
  static const bool adsUseTestIds =
      bool.fromEnvironment('ADS_USE_TEST_IDS', defaultValue: true);

  // ---- Firebase / FCM（Phase PROD-4）----
  // Firebase は Dart 側 options で初期化する（google-services.json 非依存）。
  // これらは公開 identifier（Secret ではない）だが、架空のIDを置かないため
  // 既定値なし。未設定なら Push は Noop（クラッシュせず通知なしで動作）。
  // Service Account 鍵など Secret 系は Edge Functions 側のみ（ここに置かない）。

  static String _firebaseEnv(String key) {
    final v = _dotenv(key);
    if (v.isNotEmpty) return v;
    // String.fromEnvironment は const 必須のためキー毎に分岐する。
    switch (key) {
      case 'FIREBASE_PROJECT_ID':
        return const String.fromEnvironment('FIREBASE_PROJECT_ID',
            defaultValue: '');
      case 'FIREBASE_MESSAGING_SENDER_ID':
        return const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID',
            defaultValue: '');
      case 'FIREBASE_ANDROID_API_KEY':
        return const String.fromEnvironment('FIREBASE_ANDROID_API_KEY',
            defaultValue: '');
      case 'FIREBASE_ANDROID_APP_ID':
        return const String.fromEnvironment('FIREBASE_ANDROID_APP_ID',
            defaultValue: '');
      case 'FIREBASE_IOS_API_KEY':
        return const String.fromEnvironment('FIREBASE_IOS_API_KEY',
            defaultValue: '');
      case 'FIREBASE_IOS_APP_ID':
        return const String.fromEnvironment('FIREBASE_IOS_APP_ID',
            defaultValue: '');
      default:
        return '';
    }
  }

  static String get firebaseProjectId => _firebaseEnv('FIREBASE_PROJECT_ID');
  static String get firebaseMessagingSenderId =>
      _firebaseEnv('FIREBASE_MESSAGING_SENDER_ID');
  static String get firebaseAndroidApiKey =>
      _firebaseEnv('FIREBASE_ANDROID_API_KEY');
  static String get firebaseAndroidAppId =>
      _firebaseEnv('FIREBASE_ANDROID_APP_ID');
  static String get firebaseIosApiKey => _firebaseEnv('FIREBASE_IOS_API_KEY');
  static String get firebaseIosAppId => _firebaseEnv('FIREBASE_IOS_APP_ID');

  /// Firebase（FCM）が構成済みか。プラットフォーム共通の必須値のみ判定し、
  /// App ID / API Key の platform 判定は FirebaseOptions 組み立て側で行う。
  static bool get isFirebaseConfigured =>
      firebaseProjectId.isNotEmpty && firebaseMessagingSenderId.isNotEmpty;
}
