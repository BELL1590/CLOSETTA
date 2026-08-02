import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../legal_content.dart';

/// 法務ドキュメント表示（利用規約 / プライバシーポリシー / 特商法）。
///
/// - 公開URL（externalUrl）が設定されていれば、そちらが正。
///   アプリ内には要約と「最新版をブラウザで開く」導線だけを出し、
///   古い下書き本文を正式文面のように並べない（UI-7 §18.1）。
/// - 公開URLがなければアプリ内の本文（legal_content.dart）を表示する。
/// - WebView は使わず OS の外部ブラウザで開く（https のみ）。
class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.doc});

  final LegalDoc doc;

  static const openExternalKey = Key('legalOpenExternal');

  Future<void> _openExternal(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(doc.externalUrl);
    // https 以外は開かない（LegalEnv 側でも検証済みだが二重に守る）。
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
      // URL 全文・例外全文は画面にもログにも出さない（§28 / §30）。
      debugPrint('[legal] open external failed type=${e.runtimeType}');
      messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasUrl = doc.externalUrl.isNotEmpty;
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: doc.title,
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
                children: hasUrl ? _externalBody(context) : _inAppBody(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 外部URLあり：要約＋ブラウザ導線のみ（下書きは表示しない）。
  List<Widget> _externalBody(BuildContext context) => [
        const Text(
          LegalContent.externalNotice,
          style: TextStyle(
              fontSize: 13, height: 1.7, color: ClosettaBrand.textSecondary),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
          child: SelectableText(
            doc.externalSummary,
            style: const TextStyle(
              fontSize: 14,
              height: 1.8,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 20),
        ClosettaPrimaryButton(
          key: openExternalKey,
          label: '最新版をブラウザで開く',
          icon: Icons.open_in_new,
          onPressed: () => _openExternal(context),
        ),
      ];

  /// 外部URLなし：アプリ内本文。下書き・未入力が残る場合はその旨を明示する。
  List<Widget> _inAppBody(BuildContext context) => [
        if (doc.hasPlaceholder) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ClosettaBrand.secondarySurface,
              borderRadius: BorderRadius.circular(DesignTokens.smallRadius),
            ),
            child: const Text(
              LegalContent.draftNotice,
              style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: ClosettaBrand.textSecondary),
            ),
          ),
          const SizedBox(height: 16),
        ],
        AppCard(
          padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
          child: SelectableText(
            doc.draftBody.trim(),
            style: const TextStyle(
              fontSize: 14,
              height: 1.8,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
      ];
}
