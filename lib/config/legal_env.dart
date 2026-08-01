import 'package:flutter_dotenv/flutter_dotenv.dart';

/// 法務・問い合わせ関連の環境変数（Phase PROD-5 / 5.1）。
///
/// 優先度: .env（flutter_dotenv）→ --dart-define → 既定値。
/// URL は「空を許可、設定されている場合は https 形式のみ有効」。
/// 不正な値は空として扱い、アプリ内の下書き本文へ安全にフォールバックする。
class LegalEnv {
  static String _read(String key, String fromDefine, {String fallback = ''}) {
    if (dotenv.isInitialized) {
      final v = dotenv.maybeGet(key);
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    if (fromDefine.trim().isNotEmpty) return fromDefine.trim();
    return fallback;
  }

  /// 法務URLとして妥当か（空は許可＝アプリ内下書きを使う）。
  /// 設定する場合は https のみ（http / 独自スキームは不可）。
  static bool isValidLegalUrl(String value) {
    final v = value.trim();
    if (v.isEmpty) return true;
    final uri = Uri.tryParse(v);
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty;
  }

  /// 問い合わせ先メールとして妥当か。
  /// 空・形式不正・プレースホルダ（example.com 等）は不可。
  static bool isValidContactEmail(String value) {
    final v = value.trim();
    if (v.isEmpty) return false;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) return false;
    const placeholderDomains = {
      'example.com',
      'example.org',
      'example.net',
      'test.com',
      'localhost',
      // 当プロジェクトで実在しないドメイン（旧既定値の取り違え防止）
      'closetta.app',
    };
    final domain = v.split('@').last.toLowerCase();
    return !placeholderDomains.contains(domain);
  }

  /// URL 用の読み出し（不正な値は空にフォールバック）。
  static String _readUrl(String key, String fromDefine) {
    final v = _read(key, fromDefine);
    return isValidLegalUrl(v) ? v : '';
  }

  static String get termsUrl => _readUrl(
        'LEGAL_TERMS_URL',
        const String.fromEnvironment('LEGAL_TERMS_URL'),
      );

  static String get privacyUrl => _readUrl(
        'LEGAL_PRIVACY_URL',
        const String.fromEnvironment('LEGAL_PRIVACY_URL'),
      );

  static String get tokushohoUrl => _readUrl(
        'LEGAL_TOKUSHOHO_URL',
        const String.fromEnvironment('LEGAL_TOKUSHOHO_URL'),
      );

  static String get contactFormUrl => _readUrl(
        'CONTACT_FORM_URL',
        const String.fromEnvironment('CONTACT_FORM_URL'),
      );

  /// 問い合わせ先メール（実際に運用するアドレス）。
  static String get contactEmail => _read(
        'CONTACT_EMAIL',
        const String.fromEnvironment('CONTACT_EMAIL'),
        fallback: 'support@closetta.net',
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
