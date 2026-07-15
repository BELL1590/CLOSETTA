import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/analytics_service.dart';
import '../../share_card/share_card_sheet.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading.dart';

/// WearLogScreen：今日着たアイテムを記録（着用回数・コスパが更新される）。
/// コーデから遷移した場合は outfitId と使用アイテムを引き継ぐ（§9）。
class WearLogScreen extends ConsumerStatefulWidget {
  final String? outfitId;
  final List<String> initialItemIds;
  const WearLogScreen({
    super.key,
    this.outfitId,
    this.initialItemIds = const [],
  });

  @override
  ConsumerState<WearLogScreen> createState() => _WearLogScreenState();
}

class _WearLogScreenState extends ConsumerState<WearLogScreen> {
  DateTime _date = DateTime.now();
  final Set<String> _selected = {};
  final _memo = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selected.addAll(widget.initialItemIds);
  }

  @override
  void dispose() {
    _memo.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('着用したアイテムを選んでください')),
      );
      return;
    }
    setState(() => _saving = true);
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final repo = ref.read(wardrobeRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await repo.addWearLog(
        wornDate: _date,
        outfitId: widget.outfitId,
        itemIds: _selected.toList(),
        memo: _memo.text.trim().isEmpty ? null : _memo.text.trim(),
      );
      analytics.log(AppEvents.wearLogAdded,
          properties: {'item_count': _selected.length});
      invalidateWardrobe(container);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('着用記録を保存しました')));
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存に失敗しました: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 選択中アイテム＋日付＋メモから共有カードを開く（Phase 5.36）。
  Future<void> _share() async {
    final all =
        ref.read(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final chosen = all.where((i) => _selected.contains(i.id)).toList();
    if (chosen.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('着用したアイテムを選んでください')),
      );
      return;
    }
    final memo = _memo.text.trim();
    await showShareCardSheet(
      context,
      ref,
      ShareCardPayload.fromWearLog(
        dateLabel: AppDateUtils.ymdJa(_date),
        items: chosen,
        memo: memo.isEmpty ? null : memo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(allItemsProvider);
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-7E）。
    // 保存・共有・集計・事前選択は standard と処理を共有する。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context, itemsAsync);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('着用記録'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: '共有カード',
            onPressed: _selected.isEmpty ? null : _share,
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: AppButton(
          label: '${_selected.length}点を記録する',
          loading: _saving,
          onPressed: _save,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (picked != null) setState(() => _date = picked);
            },
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined,
                    color: AppColors.primaryDark),
                const SizedBox(width: 12),
                Text(AppDateUtils.ymdJa(_date),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                const Icon(Icons.chevron_right, color: AppColors.textSub),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('着用したアイテムを選択'),
          itemsAsync.when(
            loading: () => const AppLoading(),
            error: (e, __) => Text('読み込みに失敗しました\n$e'),
            data: (items) {
              if (items.isEmpty) {
                return const Text('登録アイテムがありません',
                    style: TextStyle(color: AppColors.textSub));
              }
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.8,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _selectable(items[i]),
              );
            },
          ),
          const SizedBox(height: 16),
          const SectionTitle('メモ（任意）'),
          TextField(
            controller: _memo,
            maxLines: 2,
            decoration: const InputDecoration(hintText: '例: 友人とランチ'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _selectable(WardrobeItem item) {
    final selected = _selected.contains(item.id);
    return GestureDetector(
      onTap: () => setState(() {
        selected ? _selected.remove(item.id) : _selected.add(item.id);
      }),
      child: Stack(
        children: [
          Positioned.fill(
            child: WardrobeImage(item: item, preferThumbnail: true),
          ),
          if (selected)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(16),
                ),
                child:
                    const Icon(Icons.check_circle, color: Colors.white, size: 32),
              ),
            ),
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7E）----

  Widget _buildRose(
      BuildContext context, AsyncValue<List<WardrobeItem>> itemsAsync) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('着用を記録'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: '共有カード',
            onPressed: _selected.isEmpty ? null : _share,
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.of(context).padding.bottom + 12),
        child: AppButton(
          label: _selected.isEmpty
              ? '着用を記録'
              : '${_selected.length}点の着用を記録',
          loading: _saving,
          // 0件・保存中は disabled（二重送信防止）
          onPressed: (_selected.isEmpty || _saving) ? null : _save,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // 着用日（既存の日付選択・未来日禁止バリデーションを共有）
          _roseSectionLabel(colors, '着用日'),
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_today_outlined,
                        color: colors.primaryDark),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(AppDateUtils.ymdJa(_date),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: colors.textMain)),
                    ),
                    Icon(Icons.chevron_right, color: colors.textSubtle),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),

          Row(
            children: [
              _roseSectionLabel(colors, '着たアイテムを選択'),
              const Spacer(),
              if (_selected.isNotEmpty)
                Text('選択中 ${_selected.length}件',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.primaryDark)),
            ],
          ),
          const SizedBox(height: 8),
          itemsAsync.when(
            loading: () => const AppLoading(),
            error: (e, __) => Text('読み込みに失敗しました\n$e',
                style: TextStyle(color: colors.textSubtle)),
            data: (items) {
              if (items.isEmpty) {
                return Text('登録アイテムがありません',
                    style: TextStyle(color: colors.textSubtle));
              }
              return LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 600
                      ? 4
                      : (constraints.maxWidth >= 380 ? 3 : 2);
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.8,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _roseSelectable(colors, items[i]),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 20),
          _roseSectionLabel(colors, 'メモ（任意）'),
          const SizedBox(height: 8),
          TextField(
            controller: _memo,
            maxLines: 2,
            decoration: const InputDecoration(hintText: '例: 友人とランチ'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _roseSectionLabel(ColorTokens colors, String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.textSubtle)),
      );

  Widget _roseSelectable(ColorTokens colors, WardrobeItem item) {
    final selected = _selected.contains(item.id);
    return Semantics(
      label: selected ? '選択中' : null,
      button: true,
      child: GestureDetector(
        onTap: () => setState(() {
          selected ? _selected.remove(item.id) : _selected.add(item.id);
        }),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              WardrobeImage(item: item, preferThumbnail: true),
              if (selected)
                Container(
                  color: colors.primary.withValues(alpha: 0.28),
                  alignment: Alignment.center,
                  child: Icon(Icons.check_circle,
                      color: colors.primaryDark, size: 30),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
