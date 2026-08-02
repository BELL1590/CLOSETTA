import '../features/legal/legal_content.dart';
import 'legal_env.dart';

/// 法務・問い合わせの設定（Phase PROD-5）。
///
/// 外部公開URL・問い合わせ先・同意バージョンを一元管理する。
/// URL は .env / --dart-define で差し替え可能（未設定ならアプリ内の下書き本文を表示）。
/// 本文（下書き）は `legal_content.dart` にあり、正式文面へ差し替えやすい構造。
class LegalConfig {
  /// 利用規約の公開URL（空ならアプリ内下書きを表示）。
  static String get termsUrl => LegalEnv.termsUrl;

  /// プライバシーポリシーの公開URL。
  static String get privacyUrl => LegalEnv.privacyUrl;

  /// 特定商取引法に基づく表記の公開URL。
  static String get tokushohoUrl => LegalEnv.tokushohoUrl;

  /// 問い合わせフォームのURL（任意。空ならメール導線のみ）。
  static String get contactFormUrl => LegalEnv.contactFormUrl;

  /// 問い合わせ先メールアドレス。
  static String get contactEmail => LegalEnv.contactEmail;

  /// 同意管理のバージョン（規約・プライバシーを更新したら上げる）。
  /// この値が保存済みと異なるユーザーには再同意を促せる（保存は日時と共に行う）。
  static String get termsVersion => LegalEnv.termsVersion;
  static String get privacyVersion => LegalEnv.privacyVersion;

  /// リリースビルドとして不備がある設定を列挙する（空なら問題なし）。
  /// 起動時のログ確認と CI/テストでの検証に使う（**アプリは落とさない**）。
  ///
  /// 各法務文書は次のいずれかを満たす必要がある（Phase UI-7 §19）。
  /// - A. 有効な https 公開URLが設定済み
  /// - B. アプリ内本文が正式版（下書き表示・未入力プレースホルダーがない）
  ///
  /// 秘密情報は含めない（URL 全文・メール本文などはメッセージへ出さない）。
  static List<String> releaseConfigIssues() {
    final issues = <String>[];
    if (!LegalEnv.isValidContactEmail(contactEmail)) {
      issues.add('CONTACT_EMAIL が未設定または不正です');
    }
    for (final e in {
      'LEGAL_TERMS_URL': termsUrl,
      'LEGAL_PRIVACY_URL': privacyUrl,
      'LEGAL_TOKUSHOHO_URL': tokushohoUrl,
      'CONTACT_FORM_URL': contactFormUrl,
    }.entries) {
      // 空は許可（アプリ内本文を表示）。設定時は https 必須。
      if (!LegalEnv.isValidLegalUrl(e.value)) {
        issues.add('${e.key} は https 形式で指定してください');
      }
    }
    // 公開URLがない文書は、アプリ内本文が正式版であること。
    for (final doc in LegalDoc.values) {
      if (doc.externalUrl.isNotEmpty) continue;
      if (doc.hasPlaceholder) {
        issues.add('${doc.title} は公開URLが未設定で、'
            'アプリ内本文に下書き表示・未入力箇所が残っています');
      }
    }
    if (termsVersion.trim().isEmpty) issues.add('LEGAL_TERMS_VERSION が空です');
    if (privacyVersion.trim().isEmpty) {
      issues.add('LEGAL_PRIVACY_VERSION が空です');
    }
    return issues;
  }
}
