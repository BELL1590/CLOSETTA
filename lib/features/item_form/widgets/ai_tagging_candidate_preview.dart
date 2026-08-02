import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../models/ai_image_tagging_candidate.dart';

/// AI候補の確認シート（Phase UI-3 §6.2）。
///
/// 自動保存はせず、「候補を反映」でのみ true を返す（キャンセル/閉じるは
/// null/false）。候補が長い場合はスクロールし、操作ボタンは常に見える。
Future<bool?> showAiTaggingCandidatePreview(
  BuildContext context, {
  required AiImageTaggingCandidate candidate,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.85,
        ),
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('画像からの候補',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  )),
              SizedBox(height: 4),
              Text('内容を確認して「候補を反映」を押すとフォームに入力されます。',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: ClosettaBrand.textSecondary)),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row('カテゴリ', c.category),
                if (c.subCategory != null && c.subCategory!.isNotEmpty)
                  _row('サブカテゴリ', c.subCategory!),
                if (c.colors.isNotEmpty) _row('色', c.colors.join('・')),
                if (c.seasons.isNotEmpty) _row('季節', c.seasons.join('・')),
                if (c.scenes.isNotEmpty) _row('シーン', c.scenes.join('・')),
                if (c.name != null && c.name!.isNotEmpty) _row('名前候補', c.name!),
                if (c.memo != null && c.memo!.isNotEmpty) _row('メモ', c.memo!),
                if (c.warnings.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final w in c.warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('・$w',
                          style: const TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: ClosettaBrand.textSecondary)),
                    ),
                ],
                if (c.limit > 0) ...[
                  const SizedBox(height: 12),
                  Text('アイテム登録枠 ${c.used} / ${c.limit}点',
                      style: const TextStyle(
                          fontSize: 11, color: ClosettaBrand.textSecondary)),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(
            children: [
              Expanded(
                child: ClosettaSecondaryButton(
                  label: 'キャンセル',
                  onPressed: onCancel,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ClosettaPrimaryButton(
                  label: '候補を反映',
                  onPressed: onApply,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12, color: ClosettaBrand.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                  color: ClosettaBrand.textPrimary,
                )),
          ),
        ],
      ),
    );
  }
}
