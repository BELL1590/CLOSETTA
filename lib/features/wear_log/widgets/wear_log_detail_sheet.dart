import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/models/wear_log.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../share_card/share_card_sheet.dart';
import 'wear_log_parts.dart';

/// 記録の読み取り専用ボトムシート（Phase UI-5 §21）。
///
/// 一覧で取得済みの [WearLog] とアイテムをそのまま使い、再取得はしない。
/// 編集・削除は今回のPhaseでは追加しない。
Future<void> showWearLogDetailSheet(
  BuildContext context, {
  required WearLog log,
  required List<WardrobeItem> items,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
    ),
    builder: (sheetContext) => _WearLogDetailSheet(log: log, items: items),
  );
}

class _WearLogDetailSheet extends ConsumerWidget {
  const _WearLogDetailSheet({required this.log, required this.items});

  final WearLog log;
  final List<WardrobeItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memo = log.memo;
    final canShare = items.isNotEmpty;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppDateUtils.ymdJa(log.wornDate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ClosettaChip(label: '${log.itemIds.length}点'),
                ],
              ),
            ),
            if (log.outfitId != null)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ClosettaChip(label: 'コーデから記録', icon: Icons.style),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '着用アイテム',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (items.isEmpty)
                      const Text(
                        'アイテム情報を表示できません',
                        style: TextStyle(
                            fontSize: 12, color: ClosettaBrand.textSecondary),
                      )
                    else
                      _itemGrid(context),
                    if (memo != null && memo.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const Text(
                        'メモ',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        memo,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.6,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: OutlinedButton.icon(
                onPressed: canShare ? () => _share(context, ref) : null,
                icon: const Icon(Icons.ios_share, size: 16),
                label: const Text('共有カードを作る'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 2列のアイテムカード（タップでアイテム詳細へ）。
  Widget _itemGrid(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final item in items)
          SizedBox(
            width: 96,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 96 / (4 / 5),
                  child: ClosettaItemThumbnail(
                    item: item,
                    radius: DesignTokens.chipRadius,
                    semanticLabel: item.itemName ?? item.mainCategory,
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(RouteNames.itemDetail, extra: item.id);
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  (item.itemName?.isNotEmpty == true)
                      ? item.itemName!
                      : item.mainCategory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
                Text(
                  item.mainCategory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 10, color: ClosettaBrand.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void _share(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) return;
    final memo = log.memo?.trim();
    showShareCardSheet(
      context,
      ref,
      ShareCardPayload.fromWearLog(
        dateLabel: AppDateUtils.ymdJa(log.wornDate),
        items: items,
        memo: (memo == null || memo.isEmpty) ? null : memo,
      ),
    );
  }
}

/// 記録カードとシートで共通の「解決済みアイテム」計算。
List<WardrobeItem> resolveWearLogItems(
  WearLog log,
  List<WardrobeItem> owned,
) {
  final byId = {for (final i in owned) i.id: i};
  return log.itemIds.map((id) => byId[id]).whereType<WardrobeItem>().toList();
}

/// 月見出しの表示文（例：2026年8月）。
String monthLabel(WearLogMonthGroup group) => '${group.year}年${group.month}月';
