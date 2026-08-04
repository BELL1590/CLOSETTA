import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../data/models/faq.dart';
import '../../../domain/services/faq_service.dart';
import '../../../domain/services/push/installation_id_store.dart';
import '../../../shared/widgets/app_card.dart';
import '../providers/faq_providers.dart';
import '../widgets/faq_markdown_body.dart';

/// FAQ 詳細（本文・評価・問い合わせ導線）。
///
/// - 本文は許可した Markdown だけを描画する（HTML・画像・外部リンクは出さない）
/// - 「解決しなかった」を選んだときだけ理由を選べる
/// - 自由記述・個人情報は送らない
/// - 送信に失敗しても FAQ の閲覧を妨げない
class FaqDetailScreen extends ConsumerStatefulWidget {
  const FaqDetailScreen({super.key, required this.article});

  final FaqArticle article;

  static const helpfulKey = Key('faqHelpfulButton');
  static const notHelpfulKey = Key('faqNotHelpfulButton');
  static const contactButtonKey = Key('faqDetailContactButton');

  @override
  ConsumerState<FaqDetailScreen> createState() => _FaqDetailScreenState();
}

/// 「解決しなかった」理由（allowlist。自由記述は無い）。
const Map<String, String> kFaqReasonLabels = {
  'not_solved': '解決しなかった',
  'outdated': '内容が古い',
  'unclear': '分かりにくい',
  'wrong_platform': '端末に合わない',
  'other': 'その他',
};

class _FaqDetailScreenState extends ConsumerState<FaqDetailScreen> {
  bool _submitting = false;
  bool _submitted = false;
  bool _showReasons = false;
  String? _message;

  Future<void> _submit({required bool helpful, String? reasonCode}) async {
    if (_submitting || _submitted) return;
    setState(() {
      _submitting = true;
      _message = null;
    });
    try {
      final installationId = await const InstallationIdStore().getOrCreate();
      final snapshotVersion =
          ref.read(faqControllerProvider).snapshot.snapshotVersion;
      final ok = await ref.read(faqRepositoryProvider).submitFeedback(
            articleId: widget.article.id,
            installationId: installationId,
            helpful: helpful,
            reasonCode: reasonCode,
            platform: _platformOrNull(),
            appVersion: AppConstants.appVersion,
            snapshotVersion: snapshotVersion == 0 ? null : snapshotVersion,
          );
      if (!mounted) return;
      setState(() {
        _submitted = ok;
        _showReasons = false;
        // 失敗しても内部エラーは見せない。閲覧は続けられる。
        _message = ok ? 'ご回答ありがとうございました。' : '送信できませんでした。時間をおいてお試しください。';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String? _platformOrNull() {
    final platform = FaqService.currentPlatform();
    return (platform == 'android' || platform == 'ios') ? platform : null;
  }

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    final snapshot = ref.watch(faqControllerProvider).snapshot;
    final categoryName = snapshot.categories
        .where((c) => c.key == article.categoryKey)
        .map((c) => c.name)
        .firstOrNull;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      appBar: AppBar(title: const Text('よくある質問')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (categoryName != null)
              Text(
                categoryName,
                style: const TextStyle(
                  fontSize: 12,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              article.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                height: 1.5,
                color: ClosettaBrand.textPrimary,
              ),
            ),
            if (article.updatedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                '更新: ${_formatDate(article.updatedAt!)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FaqMarkdownBody(source: article.bodyMarkdown),
            const SizedBox(height: 24),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'この回答は役に立ちましたか？',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_submitted)
                    Text(
                      _message ?? 'ご回答ありがとうございました。',
                      style: const TextStyle(
                        fontSize: 13,
                        color: ClosettaBrand.textSecondary,
                      ),
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          key: FaqDetailScreen.helpfulKey,
                          onPressed:
                              _submitting ? null : () => _submit(helpful: true),
                          child: const Text('役に立った'),
                        ),
                        OutlinedButton(
                          key: FaqDetailScreen.notHelpfulKey,
                          onPressed: _submitting
                              ? null
                              : () => setState(() => _showReasons = true),
                          child: const Text('解決しなかった'),
                        ),
                      ],
                    ),
                    if (_showReasons) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'よろしければ理由をお選びください',
                        style: TextStyle(
                          fontSize: 13,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in kFaqReasonLabels.entries)
                            ActionChip(
                              label: Text(entry.value),
                              onPressed: _submitting
                                  ? null
                                  : () => _submit(
                                        helpful: false,
                                        reasonCode: entry.key,
                                      ),
                            ),
                        ],
                      ),
                    ],
                    if (_message != null && !_submitted) ...[
                      const SizedBox(height: 10),
                      Text(
                        _message!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '解決しない場合',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: FaqDetailScreen.contactButtonKey,
                      onPressed: () => context.push(RouteNames.contact),
                      icon: const Icon(Icons.mail_outline, size: 18),
                      label: const Text('お問い合わせ'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.year}/${local.month.toString().padLeft(2, '0')}/'
        '${local.day.toString().padLeft(2, '0')}';
  }
}
