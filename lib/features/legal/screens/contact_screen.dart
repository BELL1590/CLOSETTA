import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';

import '../../../config/legal_config.dart';
import '../../../config/legal_env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart';

/// お問い合わせ導線（Phase PROD-5 / 固定ブランド化は Phase UI-7 §22）。
///
/// - メール（mailto:）を主導線とし、任意で問い合わせフォームURLも表示
/// - 本文へ自動で入れるのはアプリ名・バージョン・OS のみ
///   （user ID・メール・Token・端末識別子は付与しない。送信前に編集できる）
/// - WebView は使わず OS の標準アプリ（メール / ブラウザ）で開く
class ContactScreen extends StatelessWidget {
  const ContactScreen({super.key});

  static const mailButtonKey = Key('contactMailButton');
  static const formButtonKey = Key('contactFormButton');
  static const copyEmailKey = Key('contactCopyEmail');

  /// mailto の本文（返信に役立つ最小情報のみ）。
  static String mailBody(String platform) => '\n\n----------\n'
      'アプリ: ${AppConstants.appName} v${AppConstants.appVersion}\n'
      'OS: $platform\n'
      '（お問い合わせ内容を上に記入してください）';

  static const String mailSubject = 'CLOSETTA お問い合わせ';

  Future<void> _sendMail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final email = LegalConfig.contactEmail;
    // 不正・未設定のアドレスでは mailto を実行しない（§22）。
    if (!LegalEnv.isValidContactEmail(email)) {
      messenger
          .showSnackBar(const SnackBar(content: Text('お問い合わせ先が設定されていません')));
      return;
    }
    final platform =
        Theme.of(context).platform == TargetPlatform.iOS ? 'iOS' : 'Android';
    final uri = Uri(
      scheme: 'mailto',
      path: email,
      // subject / body は Uri が安全にエンコードする。
      queryParameters: {
        'subject': mailSubject,
        'body': mailBody(platform),
      },
    );
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger
            .showSnackBar(const SnackBar(content: Text('メールアプリを開けませんでした')));
      }
    } catch (e) {
      debugPrint('[contact] mailto failed type=${e.runtimeType}');
      messenger.showSnackBar(const SnackBar(content: Text('メールアプリを開けませんでした')));
    }
  }

  Future<void> _openForm(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(LegalConfig.contactFormUrl);
    // https のみ（LegalEnv 側で検証済みだが二重に守る）。
    if (uri == null || !uri.isScheme('https')) {
      messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
      }
    } catch (e) {
      debugPrint('[contact] open form failed type=${e.runtimeType}');
      messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
    }
  }

  Future<void> _copyEmail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: LegalConfig.contactEmail));
    messenger.showSnackBar(const SnackBar(content: Text('送信先をコピーしました')));
  }

  @override
  Widget build(BuildContext context) {
    final hasForm = LegalConfig.contactFormUrl.isNotEmpty;
    final email = LegalConfig.contactEmail;
    final platform =
        Theme.of(context).platform == TargetPlatform.iOS ? 'iOS' : 'Android';

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'お問い合わせ',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  8,
                  DesignTokens.brand.screenPadding,
                  32,
                ),
                children: [
                  AppCard(
                    padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                    child: const Text(
                      '不具合やご不明点がある場合は、メールまたは問い合わせフォームからご連絡ください。',
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.7,
                          color: ClosettaBrand.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ClosettaPrimaryButton(
                    key: mailButtonKey,
                    label: 'メールで問い合わせる',
                    icon: Icons.mail_outline,
                    onPressed: () => _sendMail(context),
                  ),
                  const SizedBox(height: 12),
                  // メールアプリを開けない場合のために送信先を明示し、コピーできるようにする。
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('送信先',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: ClosettaBrand.textSecondary)),
                              const SizedBox(height: 2),
                              SelectableText(
                                email,
                                style: const TextStyle(
                                    fontSize: 13,
                                    color: ClosettaBrand.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: copyEmailKey,
                          onPressed: () => _copyEmail(context),
                          icon: const Icon(Icons.copy_outlined, size: 20),
                          color: ClosettaBrand.textSecondary,
                          tooltip: '送信先をコピー',
                        ),
                      ],
                    ),
                  ),
                  if (hasForm) ...[
                    const SizedBox(height: 12),
                    ClosettaSecondaryButton(
                      key: formButtonKey,
                      label: '問い合わせフォームを開く',
                      icon: Icons.open_in_new,
                      onPressed: () => _openForm(context),
                    ),
                  ],
                  const SizedBox(height: 24),
                  ItemFormSection(
                    title: '送信時に含まれる情報',
                    description: 'メール本文の雛形に、以下だけを記載します。送信前に編集できます。',
                    child: AppCard(
                      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                      child: Text(
                        'アプリ: ${AppConstants.appName} '
                        'v${AppConstants.appVersion}\nOS: $platform',
                        style: const TextStyle(
                            fontSize: 13,
                            height: 1.7,
                            color: ClosettaBrand.textPrimary),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '※ アカウントやデータに関するお問い合わせの際は、'
                    'ご登録のメールアドレスからお送りいただくとスムーズです。',
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.7,
                        color: ClosettaBrand.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
