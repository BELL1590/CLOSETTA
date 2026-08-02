import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_category_chips.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/closetta_search_bar.dart';
import '../../closet/closet_filter_logic.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../../share_card/share_card_sheet.dart';

/// テスト・実機での識別用キーと寸法。
class WearLogScreenKeys {
  const WearLogScreenKeys._();
  static const saveButton = Key('wearLogSaveButton');
  static const shareButton = Key('wearLogShareButton');
  static const dateCard = Key('wearLogDateCard');

  /// 列数（スマホ2列・840px以上3列・1200px以上4列）。
  static int columnsFor(double width) =>
      width >= 1200 ? 4 : (width >= 840 ? 3 : 2);
}

/// WearLogScreen（Phase UI-5 Part B）：着た日とアイテムを選んで記録する。
///
/// コーデ・アイテム詳細から遷移した場合は outfitId と初期選択を引き継ぐ。
/// ここでの複数選択は「1つの記録に複数アイテムを入れる」ためのもので、
/// クローゼット一覧の管理用選択モード（UI-2で廃止）とは別物。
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

  /// 選択状態の唯一の正（Provider と二重管理しない）。
  final Set<String> _selected = {};

  final _memo = TextEditingController();
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory; // null = すべて

  bool _saving = false;

  /// 初期選択を所有アイテムと照合済みか（照合前に点数を出さない）。
  bool _initialSelectionResolved = false;

  @override
  void dispose() {
    _memo.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// 渡された初期IDを所有アイテムと照合して選択状態にする（§11）。
  ///
  /// 重複・空文字・削除済み・所有外を取り除く。すべて無効でも落ちない。
  void _resolveInitialSelection(List<WardrobeItem> owned) {
    if (_initialSelectionResolved) return;
    final ownedIds = {for (final i in owned) i.id};
    final valid = <String>{
      for (final id in widget.initialItemIds)
        if (id.trim().isNotEmpty && ownedIds.contains(id)) id,
    };
    final dropped = widget.initialItemIds.length - valid.length;
    if (dropped > 0) {
      // 件数だけ記録する（item ID は出さない）。
      debugPrint('[wear-log] 初期選択から除外 count=$dropped');
    }
    _selected
      ..clear()
      ..addAll(valid);
    _initialSelectionResolved = true;
  }

  // ---- 保存・共有 ----

  Future<void> _save(List<WardrobeItem> owned) async {
    if (_saving) return;
    final ownedIds = {for (final i in owned) i.id};
    final itemIds = _selected.where(ownedIds.contains).toSet().toList();
    if (itemIds.isEmpty) return;

    setState(() => _saving = true);
    // await 前に依存を退避（await 後は ref を触らない）
    final repo = ref.read(wardrobeRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final memo = _memo.text.trim();
    try {
      await repo.addWearLog(
        wornDate: _date,
        outfitId: widget.outfitId,
        itemIds: itemIds,
        memo: memo.isEmpty ? null : memo,
      );
      analytics.log(AppEvents.wearLogAdded,
          properties: {'item_count': itemIds.length});
      // 着用回数・最終着用日に加えて、記録一覧も更新する（§20.1）。
      invalidateWearData(container);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('着用記録を保存しました')));
      context.pop();
    } catch (e) {
      // 例外全文は出さない。画面も閉じず、入力を保持して再試行できるようにする。
      debugPrint('[wear-log] 保存失敗 type=${e.runtimeType}');
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(
          content: Text('着用記録を保存できませんでした。通信状態を確認して、もう一度お試しください。')));
    }
  }

  /// 選択中アイテム＋日付＋メモから共有カードを開く（保存はしない）。
  Future<void> _share(List<WardrobeItem> owned) async {
    final chosen = owned.where((i) => _selected.contains(i.id)).toList();
    if (chosen.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('共有できるアイテムがありませんでした。')),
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

  Future<void> _pickDate() async {
    if (_saving) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      // 未来日は選べない。
      lastDate: DateTime.now(),
    );
    // キャンセル時は値を変えない。
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedCategory = null;
    });
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    const tokens = DesignTokens.brand;
    final itemsAsync = ref.watch(allItemsProvider);
    final owned = itemsAsync.valueOrNull;
    if (owned != null) _resolveInitialSelection(owned);

    final selectedItems = owned == null
        ? const <WardrobeItem>[]
        : owned.where((i) => _selected.contains(i.id)).toList();
    // 検索・カテゴリはローカルStateのみ（クローゼット一覧とは共有しない）。
    final visible = owned == null
        ? const <WardrobeItem>[]
        : applyClosetFilters(
            items: owned,
            query: _searchQuery,
            category: _selectedCategory,
          );
    final count = _initialSelectionResolved ? selectedItems.length : 0;
    final canSave = owned != null && count > 0 && !_saving;

    return PopScope(
      // 保存中の離脱を防ぐ。
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        bottomNavigationBar: ClosettaFormBottomBar(
          key: WearLogScreenKeys.saveButton,
          label: count > 0 ? '$count点を記録する' : 'アイテムを選んでください',
          semanticsLabel: count > 0 ? '$count点を記録する' : 'アイテムを選んでください',
          loading: _saving,
          stageMessage: '着用記録を保存しています…',
          onPressed: canSave ? () => _save(owned) : null,
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaScreenHeader(
                title: '着用を記録',
                onBack: _saving ? null : () => context.pop(),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      tokens.screenPadding, 4, tokens.screenPadding, 24),
                  children: [
                    _dateCard(),
                    SizedBox(height: tokens.sectionGap),
                    _selectedSummary(selectedItems),
                    SizedBox(height: tokens.sectionGap),
                    _pickerSection(itemsAsync, owned, visible),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'メモ（任意）',
                      child: TextField(
                        controller: _memo,
                        maxLines: 3,
                        enabled: !_saving,
                        decoration: const InputDecoration(
                          hintText: '例：友人とランチ',
                        ),
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    Semantics(
                      button: true,
                      label: '選択したアイテムの共有カードを作る',
                      child: OutlinedButton.icon(
                        key: WearLogScreenKeys.shareButton,
                        onPressed: (owned != null && count > 0 && !_saving)
                            ? () => _share(owned)
                            : null,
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
            ],
          ),
        ),
      ),
    );
  }

  /// 着た日の選択カード（§12）。
  Widget _dateCard() {
    return Semantics(
      button: true,
      label: '着た日、${AppDateUtils.ymdJa(_date)}',
      child: AppCard(
        key: WearLogScreenKeys.dateCard,
        onTap: _saving ? null : _pickDate,
        child: Row(
          children: [
            const Icon(Icons.calendar_today_outlined,
                size: 20, color: ClosettaBrand.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '着た日',
                    style: TextStyle(
                        fontSize: 11, color: ClosettaBrand.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    AppDateUtils.ymdJa(_date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: ClosettaBrand.textSecondary),
          ],
        ),
      ),
    );
  }

  /// 現在の選択の要約（§13）。画像タップで記録から外す。
  Widget _selectedSummary(List<WardrobeItem> selected) {
    return ItemFormSection(
      title: '選択中',
      child: selected.isEmpty
          ? const Text(
              'まだ選択されていません',
              style:
                  TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${selected.length}点',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.primary,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 88,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: selected.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final item = selected[i];
                      final name = item.itemName?.isNotEmpty == true
                          ? item.itemName!
                          : item.mainCategory;
                      return Semantics(
                        button: true,
                        label: '$nameを記録から外す',
                        child: SizedBox(
                          width: 70,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: ClosettaItemThumbnail(
                                  item: item,
                                  radius: DesignTokens.chipRadius,
                                  onTap: _saving
                                      ? null
                                      : () => setState(
                                          () => _selected.remove(item.id)),
                                ),
                              ),
                              const Positioned(
                                top: 4,
                                right: 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: ClosettaBrand.surface,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(Icons.close,
                                        size: 14,
                                        color: ClosettaBrand.textSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  /// アイテム検索・カテゴリ・選択グリッド（§14〜§16）。
  Widget _pickerSection(
    AsyncValue<List<WardrobeItem>> itemsAsync,
    List<WardrobeItem>? owned,
    List<WardrobeItem> visible,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '着用したアイテム',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: ClosettaBrand.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        if (owned != null && owned.isNotEmpty) ...[
          ClosettaSearchBar(
            controller: _searchController,
            onChanged: (q) => setState(() => _searchQuery = q),
          ),
          const SizedBox(height: 12),
          // 画面端まで伸ばすため、左右パディングを打ち消す。
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 0),
            child: ClosettaCategoryChips(
              selected: _selectedCategory,
              onSelect: (c) => setState(() => _selectedCategory = c),
            ),
          ),
          const SizedBox(height: 4),
        ],
        itemsAsync.when(
          loading: () => _gridSkeleton(),
          error: (_, __) => AppCard(
            child: ClosettaEmptyState(
              icon: Icons.cloud_off_outlined,
              message: 'アイテムを読み込めませんでした',
              description: '通信状態を確認して、もう一度お試しください。',
              actionLabel: '再読み込み',
              onAction: () => ref.invalidate(allItemsProvider),
            ),
          ),
          data: (all) {
            if (all.isEmpty) {
              return AppCard(
                child: ClosettaEmptyState(
                  icon: Icons.checkroom_outlined,
                  message: '登録アイテムがありません',
                  description: '先にクローゼットへアイテムを追加してください',
                  actionLabel: 'アイテムを追加',
                  onAction: _openItemForm,
                ),
              );
            }
            if (visible.isEmpty) {
              return AppCard(
                child: ClosettaEmptyState(
                  icon: Icons.search_off,
                  message: '条件に合うアイテムがありません',
                  actionLabel: '検索条件をクリア',
                  onAction: _clearFilters,
                ),
              );
            }
            return _grid(visible);
          },
        ),
      ],
    );
  }

  Future<void> _openItemForm() async {
    final container = ProviderScope.containerOf(context, listen: false);
    await context.push(RouteNames.itemForm);
    invalidateWardrobe(container);
  }

  Widget _grid(List<WardrobeItem> items) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 12.0;
      final columns = WearLogScreenKeys.columnsFor(constraints.maxWidth);
      final tileWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
      // 画像(4:5) + 名前1行 + カテゴリ1行 + 余白（フォント拡大に追従）
      final textHeight = scaler.scale(12) * 1.4 + scaler.scale(11) * 1.4 + 22;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent: tileWidth / (4 / 5) + textHeight,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => _pickerCard(items[i]),
      );
    });
  }

  /// 選択できるアイテムカード（色だけでなくチェックでも状態を示す）。
  Widget _pickerCard(WardrobeItem item) {
    final selected = _selected.contains(item.id);
    final name =
        item.itemName?.isNotEmpty == true ? item.itemName! : item.mainCategory;
    final radius = BorderRadius.circular(DesignTokens.chipRadius);

    return Semantics(
      button: true,
      selected: selected,
      label: '$name、${selected ? '選択中' : '未選択'}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _saving
              ? null
              : () => setState(() {
                    if (selected) {
                      _selected.remove(item.id);
                    } else {
                      _selected.add(item.id);
                    }
                  }),
          borderRadius: radius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClosettaItemThumbnail(
                      item: item,
                      radius: DesignTokens.chipRadius,
                    ),
                    if (selected)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: ClosettaBrand.primary.withValues(alpha: 0.2),
                          borderRadius: radius,
                          border: Border.all(
                              color: ClosettaBrand.primary, width: 2),
                        ),
                      ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: selected
                              ? ClosettaBrand.primary
                              : ClosettaBrand.surface,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            selected
                                ? Icons.check
                                : Icons.radio_button_unchecked,
                            size: 16,
                            color: selected
                                ? Colors.white
                                : ClosettaBrand.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              Text(
                item.mainCategory,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gridSkeleton() {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 12.0;
      final columns = WearLogScreenKeys.columnsFor(constraints.maxWidth);
      final tileWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent: tileWidth / (4 / 5),
        ),
        itemCount: columns * 2,
        itemBuilder: (_, __) => DecoratedBox(
          decoration: BoxDecoration(
            color: ClosettaBrand.secondarySurface,
            borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
          ),
        ),
      );
    });
  }
}
