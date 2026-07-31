import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../legal_content.dart';

/// 法務ドキュメント表示（利用規約 / プライバシーポリシー / 特商法）。
///
/// - 公開URL（externalUrl）が設定されていれば「ブラウザで開く」導線を上部に表示
/// - 本文は下書き（legal_content.dart）を表示。正式版はそこを差し替える
/// - Android / iOS 共通（WebView は使わず OS ブラウザで開く）
class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.doc});

  final LegalDoc doc;

  Future<void> _openExternal(BuildContext context) async {
    final uri = Uri.tryParse(doc.externalUrl);
    if (uri == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      messenger.showSnackBar(
          const SnackBar(content: Text('ページを開けませんでした')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasUrl = doc.externalUrl.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(doc.title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (hasUrl) ...[
            OutlinedButton.icon(
              onPressed: () => _openExternal(context),
              icon: const Icon(Icons.open_in_new),
              label: const Text('最新版をブラウザで開く'),
            ),
            const SizedBox(height: 16),
          ] else ...[
            const Text(LegalContent.draftNotice,
                style: TextStyle(color: AppColors.textSub, fontSize: 12)),
            const SizedBox(height: 12),
          ],
          SelectableText(
            doc.draftBody.trim(),
            style: const TextStyle(fontSize: 14, height: 1.7),
          ),
        ],
      ),
    );
  }
}
