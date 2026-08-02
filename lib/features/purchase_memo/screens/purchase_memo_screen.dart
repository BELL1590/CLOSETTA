import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/closetta_search_bar.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../purchase_memo_filter_logic.dart';
import '../widgets/purchase_memo_card.dart';
import '../widgets/purchase_memo_filter_sheet.dart';

/// テスト・実機での識別用キー。
class PurchaseMemoScreenKeys {
  const PurchaseMemoScreenKeys._();
  static const filterButton = Key('purchaseMemoFilterButton');
  static const sortButton = Key('purchaseMemoSortButton');
  static const statusChips = Key('purchaseMemoStatusChips');
  static Key statusChip(String? status) =>
      Key('purchaseMemoStatusChip:${status ?? 'all'}');
}

/// PurchaseMemoScreen（Phase UI-6 Part B）。
///
/// 検索 + ステータスチップ + 絞り込み（カテゴリ/サブカテゴリ/優先度/チェック）
/// + 並び替え。フィルターはすべてローカル（全件取得 → 画面内Stateで絞り込み）。
/// 複数選択・一括削除は廃止し、メモは1件ずつ操作する。
class PurchaseMemoScreen extends ConsumerStatefulWidget {
  const PurchaseMemoScreen({super.key});

  @override
  ConsumerState<PurchaseMemoScreen> createState() => _PurchaseMemoScreenState();
}

class _PurchaseMemoScreenState extends ConsumerState<PurchaseMemoScreen> {
  // --- 検索・フィルター・並び替え（画面内State・永続化なし） ---
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _statusFilter; // null = すべて
  String? _category; // null = すべて
  String? _subcategory; // null = すべて
  String? _priority; // null=すべて / kMemoPriorityUnset=未設定
  PurchaseMemoCheckFilter _check = PurchaseMemoCheckFilter.all;
  PurchaseMemoSort _sort = PurchaseMemoSort.newest;

  /// 追加画面の二重表示防止。
  bool _opening = false;

  /// ステータス変更・削除の進行中ID（二重操作防止）。
  final Set<String> _busyIds = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PurchaseMemo> _visible(List<PurchaseMemo> all) => applyMemoFilters(
        items: all,
        query: _query,
        status: _statusFilter,
        category: _category,
        subcategory: _subcategory,
        priority: _priority,
        check: _check,
        sort: _sort,
      );

  bool get _hasActiveFilters =>
      _query.trim().isNotEmpty ||
      _statusFilter != null ||
      _hasSheetFilters ||
      _sort != PurchaseMemoSort.newest;

  /// 絞り込みシートで設定できる条件が適用中か。
  bool get _hasSheetFilters =>
      _category != null ||
      _subcategory != null ||
      _priority != null ||
      _check != PurchaseMemoCheckFilter.all;

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _query = '';
      _statusFilter = null;
      _category = null;
      _subcategory = null;
      _priority = null;
      _check = PurchaseMemoCheckFilter.all;
      _sort = PurchaseMemoSort.newest;
    });
  }

  Future<void> _openFilterSheet() async {
    final result = await showPurchaseMemoFilterSheet(
      context,
      category: _category,
      subcategory: _subcategory,
      priority: _priority,
      check: _check,
    );
    // 閉じるだけ（null）では条件を変えない。
    if (result == null || !mounted) return;
    setState(() {
      _category = result.category;
      _subcategory = result.subcategory;
      _priority = result.priority;
      _check = result.check;
    });
  }

  Future<void> _openSortSheet() async {
    final result = await showPurchaseMemoSortSheet(context, selected: _sort);
    if (result == null || !mounted) return;
    setState(() => _sort = result);
  }

  @override
  Widget build(BuildContext context) {
    const tokens = DesignTokens.brand;
    final async = ref.watch(purchaseMemosProvider);
    final all = async.valueOrNull ?? const <PurchaseMemo>[];
    final visible = _visible(all);
    final showFilters = all.isNotEmpty || async.isLoading;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClosettaScreenHeader(
              title: '購入予定メモ',
              onBack: () => context.pop(),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Text(
                '気になるアイテムを、買う前に整理',
                style:
                    TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(purchaseMemosProvider);
                  await ref.read(purchaseMemosProvider.future);
                },
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          tokens.screenPadding, 16, tokens.screenPadding, 0),
                      child: _heroCta(),
                    ),
                    if (showFilters) ...[
                      SizedBox(height: tokens.sectionGap),
                      Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: tokens.screenPadding),
                        child: ClosettaSearchBar(
                          controller: _searchController,
                          hintText: '購入予定メモを検索',
                          onChanged: (q) => setState(() => _query = q),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _statusChips(),
                      const SizedBox(height: 4),
                      _toolbar(all.length, visible.length),
                    ],
                    _content(async, all, visible),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// メモ追加のヒーローカード（§6）。
  Widget _heroCta() {
    return Semantics(
      button: true,
      label: '購入予定メモを追加',
      child: Material(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _onAdd,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.bookmark_border,
                        size: 20, color: ClosettaBrand.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '気になるものをメモ',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '欲しい理由や予算を整理して、買いすぎを防ぎましょう',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: ClosettaBrand.textSecondary),
                ),
                const SizedBox(height: 16),
                ClosettaPrimaryButton(
                  label: 'メモを追加',
                  icon: Icons.add,
                  onPressed: _onAdd,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ステータスの横スクロールチップ（§7）。
  Widget _statusChips() {
    Widget chip(String? value, String label) {
      final selected = _statusFilter == value;
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          key: PurchaseMemoScreenKeys.statusChip(value),
          color: selected ? ClosettaBrand.primary : ClosettaBrand.primarySoft,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // フィルター変更で他条件はクリアしない。
            onTap: () => setState(() => _statusFilter = value),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : ClosettaBrand.primary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 52,
      child: ListView(
        key: PurchaseMemoScreenKeys.statusChips,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          chip(null, 'すべて'),
          for (final e in PurchaseMemoStatus.labels.entries) ...[
            const SizedBox(width: 8),
            chip(e.key, e.value),
          ],
        ],
      ),
    );
  }

  /// 件数表示 + 絞り込み・並び替え。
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
            key: PurchaseMemoScreenKeys.filterButton,
            label: '絞り込み',
            icon: Icons.tune,
            active: _hasSheetFilters,
            semantics: _hasSheetFilters ? '絞り込み、適用中' : '絞り込み、未適用',
            onTap: _openFilterSheet,
          ),
          const SizedBox(width: 8),
          _toolButton(
            key: PurchaseMemoScreenKeys.sortButton,
            label: _sort.label,
            icon: Icons.swap_vert,
            active: _sort != PurchaseMemoSort.newest,
            semantics: '並び替え、${_sort.label}',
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
    AsyncValue<List<PurchaseMemo>> async,
    List<PurchaseMemo> all,
    List<PurchaseMemo> visible,
  ) {
    return async.when(
      loading: _skeleton,
      // 技術的なエラー全文は画面に出さない（§12）。
      error: (_, __) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: AppCard(
          child: ClosettaEmptyState(
            icon: Icons.cloud_off_outlined,
            message: '購入予定メモを読み込めませんでした',
            description: '通信状態を確認して、もう一度お試しください。',
            actionLabel: '再読み込み',
            onAction: () => ref.invalidate(purchaseMemosProvider),
          ),
        ),
      ),
      data: (_) {
        if (all.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: AppCard(
              child: ClosettaEmptyState(
                icon: Icons.bookmark_border,
                message: 'まだ購入予定メモがありません',
                description: '気になるアイテムを残して、買う前に整理してみましょう',
                actionLabel: '最初のメモを追加',
                onAction: _onAdd,
              ),
            ),
          );
        }
        if (visible.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: AppCard(
              child: ClosettaEmptyState(
                icon: Icons.search_off,
                message: '条件に合うメモがありません',
                description: '検索ワードや条件を変えてみてください',
                actionLabel: '条件をクリア',
                onAction: _clearFilters,
              ),
            ),
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          itemCount: visible.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final m = visible[i];
            return PurchaseMemoCard(
              memo: m,
              busy: _busyIds.contains(m.id),
              onTap: () => _onEdit(m),
              onStatusChange: (s) => _changeStatus(m, s),
              onDelete: () => _confirmDeleteOne(m),
            );
          },
        );
      },
    );
  }

  /// 読み込み中のカード型スケルトン（真っ白にしない）。
  Widget _skeleton() {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 80,
              height: 100,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: ClosettaBrand.secondarySurface,
                  borderRadius: BorderRadius.circular(DesignTokens.chipRadius),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(width: 140),
                  const SizedBox(height: 8),
                  _bar(width: 80),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar({required double width}) => Container(
        width: width,
        height: 12,
        decoration: BoxDecoration(
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(6),
        ),
      );

  // ---- 操作 ----

  Future<void> _onAdd() async {
    if (_opening) return;
    _opening = true;
    try {
      // await 前に依存を退避（await 後は ref を触らない）
      final svc = ref.read(usageLimitServiceProvider);
      final container = ProviderScope.containerOf(context, listen: false);
      // 件数制限は全登録数で判定し、編集は止めない。
      final summary = await container.read(usageSummaryProvider.future);
      if (!mounted) return;
      final reason = svc.blockedReasonForNewMemo(summary);
      if (reason != null) {
        context.push(RouteNames.paywall, extra: reason);
        return;
      }
      await context.push(RouteNames.purchaseMemoForm);
      invalidatePurchaseMemos(container);
    } finally {
      _opening = false;
    }
  }

  Future<void> _onEdit(PurchaseMemo memo) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await context.push(RouteNames.purchaseMemoForm, extra: {'memo': memo});
    invalidatePurchaseMemos(container);
  }

  Future<void> _changeStatus(PurchaseMemo memo, String status) async {
    if (_busyIds.contains(memo.id) || memo.status == status) return;
    setState(() => _busyIds.add(memo.id));
    final repo = ref.read(purchaseMemoRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.updateStatus(memo.id, status);
      invalidatePurchaseMemos(container);
    } catch (e) {
      debugPrint('[purchase-memo] ステータス更新に失敗 type=${e.runtimeType}');
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('ステータスを更新できませんでした。もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _busyIds.remove(memo.id));
    }
  }

  Future<void> _confirmDeleteOne(PurchaseMemo memo) async {
    if (_busyIds.contains(memo.id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('この購入予定メモを削除しますか？'),
        content: const Text('画像も削除されます。この操作は元に戻せません。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除する',
                  style: TextStyle(color: ClosettaDangerButton.danger))),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busyIds.add(memo.id));
    // await 前に依存を退避
    final repo = ref.read(purchaseMemoRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.deleteMemo(memo.id);
      evictMemoImageCache(container,
          imageStoragePath: memo.imageStoragePath,
          thumbnailStoragePath: memo.thumbnailStoragePath);
      invalidatePurchaseMemos(container);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('メモを削除しました')));
    } catch (e) {
      // 失敗時はカードを消さない（例外全文も出さない）。
      debugPrint('[purchase-memo] 削除に失敗 type=${e.runtimeType}');
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('削除できませんでした。通信状態を確認して、もう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _busyIds.remove(memo.id));
    }
  }
}
