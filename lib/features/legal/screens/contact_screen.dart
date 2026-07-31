import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/legal_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';

/// お問い合わせ導線（Phase PROD-5）。
///
/// - メール（mailto:）を主導線とし、任意で問い合わせフォームURLも表示
/// - 返信に役立つ最小情報（アプリバージョン・OS）を本文へ雛形として付与
///   （個人情報は含めない。ユーザーが送信前に確認・編集できる）
/// - WebView は使わず OS の標準アプリ（メール / ブラウザ）で開く
class ContactScreen extends StatelessWidget {
  const ContactScreen({super.key});

  Future<void> _sendMail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final platform = Theme.of(context).platform == TargetPlatform.iOS
        ? 'iOS'
        : 'Android';
    final subject = Uri.encodeComponent('CLOSETTA お問い合わせ');
    final body = Uri.encodeComponent(
      '\n\n----------\n'
      'アプリ: ${AppConstants.appName} v${AppConstants.appVersion}\n'
      'OS: $platform\n'
      '（お問い合わせ内容を上に記入してください）',
    );
    final uri = Uri.parse(
        'mailto:${LegalConfig.contactEmail}?subject=$subject&body=$body');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      messenger.showSnackBar(SnackBar(
          content: Text('メールアプリを開けませんでした（${LegalConfig.contactEmail}）')));
    }
  }

  Future<void> _openForm(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(LegalConfig.contactFormUrl);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      messenger.showSnackBar(
          const SnackBar(content: Text('ページを開けませんでした')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasForm = LegalConfig.contactFormUrl.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('お問い合わせ')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
              'ご不明点・不具合のご報告は、以下からお気軽にご連絡ください。',
              style: TextStyle(fontSize: 14, height: 1.6)),
          const SizedBox(height: 24),
          AppButton(
            label: 'メールで問い合わせる',
            onPressed: () => _sendMail(context),
          ),
          const SizedBox(height: 8),
          Text('送信先：${LegalConfig.contactEmail}',
              style: const TextStyle(color: AppColors.textSub, fontSize: 12)),
          if (hasForm) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => _openForm(context),
              icon: const Icon(Icons.open_in_new),
              label: const Text('問い合わせフォームを開く'),
            ),
          ],
          const SizedBox(height: 24),
          const Text(
              '※ アカウントやデータに関するお問い合わせの際は、ご登録のメールアドレスからお送りいただくとスムーズです。',
              style: TextStyle(color: AppColors.textSub, fontSize: 12, height: 1.6)),
        ],
      ),
    );
  }
}
