import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../closet_filter_logic.dart';
import '../../../shared/widgets/closetta_category_chips.dart';
import '../../../shared/widgets/closetta_search_bar.dart';
import '../widgets/closet_filter_sheet.dart';
import '../widgets/wardrobe_item_card.dart';

/// ClosetScreen（Phase UI-2）。
///
/// 検索 + カテゴリチップ + 絞り込み（サブカテゴリ・季節）+ 並び替え。
/// フィルターはすべてローカル（全件取得 → 画面内Stateで絞り込み）。
/// 複数選択・一括削除は廃止し、アイテム操作は詳細画面から1件ずつ行う。
/// 登録上限は「全登録数」ベースで判定する（フィルター結果件数ではない）。
class ClosetScreen extends ConsumerStatefulWidget {
  const ClosetScreen({super.key});

  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  // --- 検索・フィルター・並び替え（画面内State・永続化なし） ---
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory; // null = すべて
  String? _selectedSubcategory; // null = すべて
  String _selectedSeason = kClosetSeasonAll;
  ClosetSort _selectedSort = ClosetSort.newest;

  /// アイテム登録画面の二重表示を防ぐ。
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    // ホームのカテゴリチップから渡された初期カテゴリを取り込む（§6.1）。
    // Provider は受け渡し専用。取り込んだら null に戻し、以降は画面内 State が
    // 唯一の正となる（タブ再訪時に古いカテゴリが残らない）。
    _consumeHandoffCategory();
  }

  void _consumeHandoffCategory() {
    final raw = ref.read(selectedCategoryProvider);
    if (raw == null) return;
    // 不正なカテゴリ値は「すべて」へフォールバックする（クラッシュさせない）。
    final valid = WardrobeTaxonomy.categories.any((c) => c.value == raw);
    _selectedCategory = valid ? raw : null;
    _selectedSubcategory = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(selectedCategoryProvider.notifier).state = null;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 現在のフィルター・並び替えを適用した「表示中」アイテム。
  List<WardrobeItem> _visible(List<WardrobeItem> all) => applyClosetFilters(
        items: all,
        query: _searchQuery,
        category: _selectedCategory,
        subcategory: _selectedSubcategory,
        season: _selectedSeason,
        sort: _selectedSort,
      );

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _selectedCategory != null ||
      _selectedSubcategory != null ||
      _selectedSeason != kClosetSeasonAll ||
      _selectedSort != ClosetSort.newest;

  /// サブカテゴリ・季節のいずれかが適用中（絞り込みボタンの状態表示用）。
  bool get _hasSheetFilters =>
      _selectedSubcategory != null || _selectedSeason != kClosetSeasonAll;

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedCategory = null;
      _selectedSubcategory = null;
      _selectedSeason = kClosetSeasonAll;
      _selectedSort = ClosetSort.newest;
    });
  }

  Future<void> _openFilterSheet() async {
    final result = await showClosetFilterSheet(
      context,
      category: _selectedCategory,
      subcategory: _selectedSubcategory,
      season: _selectedSeason,
    );
    // 閉じるだけ（null）では条件を変えない。
    if (result == null || !mounted) return;
    setState(() {
      _selectedSubcategory = result.subcategory;
      _selectedSeason = result.season;
    });
  }

  Future<void> _openSortSheet() async {
    final result = await showClosetSortSheet(context, selected: _selectedSort);
    if (result == null || !mounted) return;
    setState(() => _selectedSort = result);
  }

  Future<void> _onAdd() async {
    if (_opening) return;
    _opening = true;
    try {
      // await 前に依存を退避（await 後は ref を触らない）
      final limitSvc = ref.read(usageLimitServiceProvider);
      final container = ProviderScope.containerOf(context, listen: false);
      // 上限判定は UsageLimitService に一本化。
      // 登録上限は「全登録数」で判定する（フィルター結果件数ではない）。
      final summary = await container.read(usageSummaryProvider.future);
      if (!mounted) return;
      final reason = limitSvc.blockedReasonForNewItem(summary);
      if (reason != null) {
        context.push(RouteNames.paywall, extra: reason);
        return;
      }
      await context.push(RouteNames.itemForm);
      invalidateWardrobe(container);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(allItemsProvider);
    const tokens = DesignTokens.brand;
    final all = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final visible = _visible(all);
    // 登録0件のときは検索・絞り込みUIを出さない（§11.2）。
    final showFilters = all.isNotEmpty || itemsAsync.isLoading;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: ClosettaBrand.primary,
        foregroundColor: Colors.white,
        onPressed: _onAdd,
        icon: const Icon(Icons.add),
        label: const Text('アイテムを追加'),
        tooltip: 'アイテムを追加',
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(all.length),
            if (showFilters) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                    tokens.screenPadding, 12, tokens.screenPadding, 0),
                child: ClosettaSearchBar(
                  controller: _searchController,
                  onChanged: (q) => setState(() => _searchQuery = q),
                ),
              ),
              const SizedBox(height: 12),
              ClosettaCategoryChips(
                selected: _selectedCategory,
                onSelect: (c) => setState(() {
                  _selectedCategory = c;
                  // カテゴリ変更でサブカテゴリをリセットする。
                  _selectedSubcategory = null;
                }),
              ),
              const SizedBox(height: 4),
              _toolbar(all.length, visible.length),
            ],
            Expanded(child: _content(itemsAsync, all, visible)),
          ],
        ),
      ),
    );
  }

  /// 上部ヘッダー（背景と地続き・戻るボタンなし）。
  Widget _header(int total) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'クローゼット',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$total件のアイテム',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 12, color: ClosettaBrand.textSecondary),
          ),
        ],
      ),
    );
  }

  /// 件数表示 + 絞り込み・並び替えボタン。
  Widget _toolbar(int total, int shown) {
    final countLabel = _hasActiveFilters ? '$total件中 $shown件を表示' : '$total件';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              countLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, color: ClosettaBrand.textSecondary),
            ),
          ),
          _toolButton(
            key: const Key('closetFilterButton'),
            label: '絞り込み',
            icon: Icons.tune,
            active: _hasSheetFilters,
            semantics: _hasSheetFilters ? '絞り込み、適用中' : '絞り込み、未適用',
            onTap: _openFilterSheet,
          ),
          const SizedBox(width: 8),
          _toolButton(
            key: const Key('closetSortButton'),
            label: _selectedSort.label,
            icon: Icons.swap_vert,
            active: _selectedSort != ClosetSort.newest,
            semantics: '並び替え、${_selectedSort.label}',
            onTap: _openSortSheet,
          ),
        ],
      ),
    );
  }

  Widget _toolButton({
    required Key key,
    required String label,
    required IconData icon,
    required bool active,
    required String semantics,
    required VoidCallback onTap,
  }) {
    final fg = active ? Colors.white : ClosettaBrand.textPrimary;
    return Semantics(
      button: true,
      label: semantics,
      child: Material(
        key: key,
        color: active ? ClosettaBrand.primary : ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    AsyncValue<List<WardrobeItem>> itemsAsync,
    List<WardrobeItem> all,
    List<WardrobeItem> visible,
  ) {
    return itemsAsync.when(
      loading: _skeleton,
      // 技術的なエラー全文は画面に出さない（§11.4）。
      error: (_, __) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          AppCard(
            child: ClosettaEmptyState(
              icon: Icons.cloud_off_outlined,
              message: 'クローゼットを読み込めませんでした',
              description: '通信状態を確認して、もう一度お試しください。',
              actionLabel: '再読み込み',
              onAction: () => ref.invalidate(allItemsProvider),
            ),
          ),
        ],
      ),
      data: (_) {
        if (all.isEmpty) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              AppCard(
                child: ClosettaEmptyState(
                  icon: Icons.checkroom_outlined,
                  message: 'クローゼットをつくりましょう',
                  description: 'まずは、よく着るアイテムを登録してみませんか？',
                  actionLabel: 'アイテムを追加',
                  onAction: _onAdd,
                ),
              ),
            ],
          );
        }
        if (visible.isEmpty) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              AppCard(
                child: ClosettaEmptyState(
                  icon: Icons.search_off,
                  message: '条件に合うアイテムがありません',
                  description: '検索ワードや絞り込み条件を変えてみてください。',
                  actionLabel: '条件をクリア',
                  onAction: _clearFilters,
                ),
              ),
            ],
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            final container = ProviderScope.containerOf(context, listen: false);
            invalidateWardrobe(container);
            await container.read(allItemsProvider.future);
          },
          child: _grid(visible),
        );
      },
    );
  }

  /// グリッドの列数（スマホ標準幅は2列固定。非常に広い画面でだけ増やす）。
  static int _columnsFor(double width) =>
      width >= 1200 ? 4 : (width >= 840 ? 3 : 2);

  /// 行の高さ＝画像（4:5）＋文字領域。文字領域はフォント拡大に追従するため、
  /// 端末設定を大きくしてもカードが溢れない（§9）。
  static double _rowExtent(double width, int columns, TextScaler scaler) {
    const gap = 12.0;
    final tileWidth = (width - gap * (columns - 1)) / columns;
    return tileWidth / WardrobeItemCard.imageAspect +
        WardrobeItemCard.textBlockHeight(scaler);
  }

  Widget _grid(List<WardrobeItem> visible) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      const horizontalPadding = 16.0;
      final innerWidth = constraints.maxWidth - horizontalPadding * 2;
      final columns = _columnsFor(constraints.maxWidth);
      return GridView.builder(
        // FAB・下部ナビに隠れないよう下余白を大きめに取る。
        padding: const EdgeInsets.fromLTRB(
            horizontalPadding, 4, horizontalPadding, 110),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: 12,
          mainAxisExtent: _rowExtent(innerWidth, columns, scaler),
        ),
        itemCount: visible.length,
        itemBuilder: (_, i) {
          final item = visible[i];
          return WardrobeItemCard(
            item: item,
            onTap: () => context.push(RouteNames.itemDetail, extra: item.id),
          );
        },
      );
    });
  }

  /// 読み込み中はカード形状のスケルトン（画面全体を真っ白にしない）。
  Widget _skeleton() {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      const horizontalPadding = 16.0;
      final innerWidth = constraints.maxWidth - horizontalPadding * 2;
      final columns = _columnsFor(constraints.maxWidth);
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(
            horizontalPadding, 4, horizontalPadding, 110),
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: 12,
          mainAxisExtent: _rowExtent(innerWidth, columns, scaler),
        ),
        itemCount: columns * 2,
        itemBuilder: (_, __) => DecoratedBox(
          decoration: BoxDecoration(
            color: ClosettaBrand.surface,
            borderRadius: BorderRadius.circular(WardrobeItemCard.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Expanded(
                child: ColoredBox(color: ClosettaBrand.secondarySurface),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(width: 88),
                    const SizedBox(height: 8),
                    _bar(width: 56),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _bar({required double width}) => Container(
        width: width,
        height: 10,
        decoration: BoxDecoration(
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(6),
        ),
      );
}
