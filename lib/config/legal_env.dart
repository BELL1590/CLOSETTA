import 'package:flutter_dotenv/flutter_dotenv.dart';

/// 法務・問い合わせ関連の環境変数（Phase PROD-5）。
///
/// 優先度: .env（flutter_dotenv）→ --dart-define → 既定値。
/// URL 系の既定は空（未設定＝アプリ内下書きを表示）。
/// 秘密情報ではないため既定値を持ってよい（問い合わせメール等）。
class LegalEnv {
  static String _read(String key, String fromDefine, {String fallback = ''}) {
    if (dotenv.isInitialized) {
      final v = dotenv.maybeGet(key);
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    if (fromDefine.trim().isNotEmpty) return fromDefine.trim();
    return fallback;
  }

  static String get termsUrl => _read(
        'LEGAL_TERMS_URL',
        const String.fromEnvironment('LEGAL_TERMS_URL'),
      );

  static String get privacyUrl => _read(
        'LEGAL_PRIVACY_URL',
        const String.fromEnvironment('LEGAL_PRIVACY_URL'),
      );

  static String get tokushohoUrl => _read(
        'LEGAL_TOKUSHOHO_URL',
        const String.fromEnvironment('LEGAL_TOKUSHOHO_URL'),
      );

  static String get contactFormUrl => _read(
        'CONTACT_FORM_URL',
        const String.fromEnvironment('CONTACT_FORM_URL'),
      );

  static String get contactEmail => _read(
        'CONTACT_EMAIL',
        const String.fromEnvironment('CONTACT_EMAIL'),
        fallback: 'support@closetta.app',
      );

  static String get termsVersion => _read(
        'LEGAL_TERMS_VERSION',
        const String.fromEnvironment('LEGAL_TERMS_VERSION'),
        fallback: '2026-07-01',
      );

  static String get privacyVersion => _read(
        'LEGAL_PRIVACY_VERSION',
        const String.fromEnvironment('LEGAL_PRIVACY_VERSION'),
        fallback: '2026-07-01',
      );
}
