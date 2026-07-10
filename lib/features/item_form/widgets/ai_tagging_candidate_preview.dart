import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../models/ai_image_tagging_candidate.dart';

/// AI候補の確認シート（Phase 5.32）。自動保存はせず、
/// 「反映する」でのみ true を返す（キャンセル/閉じるは null/false）。
Future<bool?> showAiTaggingCandidatePreview(
  BuildContext context, {
  required AiImageTaggingCandidate candidate,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheetCtx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: AiTaggingCandidatePreview(
          candidate: candidate,
          onApply: () => Navigator.of(sheetCtx).pop(true),
          onCancel: () => Navigator.of(sheetCtx).pop(false),
        ),
      ),
    ),
  );
}

class AiTaggingCandidatePreview extends StatelessWidget {
  final AiImageTaggingCandidate candidate;
  final VoidCallback onApply;
  final VoidCallback onCancel;

  const AiTaggingCandidatePreview({
    super.key,
    required this.candidate,
    required this.onApply,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('画像からの候補',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('内容を確認して「反映する」を押すとフォームに入力されます。',
            style: TextStyle(fontSize: 12, color: AppColors.textSub)),
        const SizedBox(height: 16),
        _row('カテゴリ', c.category),
        if (c.subCategory != null && c.subCategory!.isNotEmpty)
          _row('サブカテゴリ', c.subCategory!),
        if (c.colors.isNotEmpty) _row('色', c.colors.join('・')),
        if (c.seasons.isNotEmpty) _row('季節', c.seasons.join('・')),
        if (c.scenes.isNotEmpty) _row('シーン', c.scenes.join('・')),
        if (c.name != null && c.name!.isNotEmpty) _row('名前候補', c.name!),
        if (c.memo != null && c.memo!.isNotEmpty) _row('メモ', c.memo!),
        // トレンド（Phase 5.34B・空なら非表示）
        if (c.trendTags.isNotEmpty) _row('トレンド', c.trendTags.join(' / ')),
        if (c.warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final w in c.warnings)
            Text('・$w',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.warning)),
        ],
        if (c.limit > 0) ...[
          const SizedBox(height: 8),
          Text('アイテム登録枠 ${c.used} / ${c.limit}点',
              style:
                  const TextStyle(fontSize: 11, color: AppColors.textSub)),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onCancel,
                child: const Text('キャンセル'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: onApply,
                child: const Text('反映する'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textSub)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
