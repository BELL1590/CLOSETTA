import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/faq.dart';
import '../../../domain/services/faq_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../providers/faq_providers.dart';

/// よくある質問（一覧・検索）。
///
/// - 取得元（Remote / Cache / 同梱）はユーザーへ細かく出さない（§9.2）
/// - データが無くても問い合わせ導線は必ず出す
/// - 検索は端末内のみ（サーバー検索 API は無い）
class FaqListScreen extends ConsumerStatefulWidget {
  const FaqListScreen({super.key});

  static const searchFieldKey = Key('faqSearchField');
  static const contactButtonKey = Key('faqContactButton');
  static const emptyStateKey = Key('faqEmptyState');

  @override
  ConsumerState<FaqListScreen> createState() => _FaqListScreenState();
}

class _FaqListScreenState extends ConsumerState<FaqListScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _selectedCategory;

  @override
  void initState() {
    super.initState();
    // 初回表示でローカルを即時反映し、必要なら Remote を取りに行く。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(faqControllerProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(faqControllerProvider);
    final snapshot = result.snapshot;
    final userAsync = ref.watch(currentProfileProvider);
    final plan = userAsync.maybeWhen(
      data: (user) => user?.plan ?? 'free',
      orElse: () => 'free',
    );

    final visible = FaqService.visibleArticles(
      snapshot,
      platform: FaqService.currentPlatform(),
      plan: plan,
      appVersion: AppConstants.appVersion,
    );
    final filtered = _selectedCategory == null
        ? visible
        : visible.where((a) => a.categoryKey == _selectedCategory).toList();
    final articles = FaqService.search(filtered, _query);

    // 表示できる記事があるカテゴリだけを出す。
    final usedKeys = visible.map((a) => a.categoryKey).toSet();
    final categories =
        snapshot.categories.where((c) => usedKeys.contains(c.key)).toList();

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      appBar: AppBar(title: const Text('よくある質問')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(faqControllerProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              TextField(
                key: FaqListScreen.searchFieldKey,
                controller: _searchController,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'キーワードで検索',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              const SizedBox(height: 12),

              if (categories.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _CategoryChip(
                        label: 'すべて',
                        selected: _selectedCategory == null,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      for (final category in categories)
                        _CategoryChip(
                          label: category.name,
                          selected: _selectedCategory == category.key,
                          onTap: () =>
                              setState(() => _selectedCategory = category.key),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),

              if (articles.isEmpty)
                Padding(
                  key: FaqListScreen.emptyStateKey,
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    snapshot.isEmpty
                        ? 'よくある質問を読み込めませんでした。\n'
                            'お手数ですが、お問い合わせからご連絡ください。'
                        : '該当する質問が見つかりませんでした。',
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                )
              else
                for (final article in articles)
                  _FaqListTile(
                    article: article,
                    categoryName: _categoryName(snapshot, article.categoryKey),
                    onTap: () => context.push(
                      RouteNames.faqDetail,
                      extra: article,
                    ),
                  ),

              const SizedBox(height: 16),
              // データの有無に関わらず、問い合わせ導線は必ず残す。
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '解決しない場合',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'ご不明点が解決しない場合は、お問い合わせからご連絡ください。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.6,
                        color: ClosettaBrand.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: FaqListScreen.contactButtonKey,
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
      ),
    );
  }

  String _categoryName(FaqSnapshot snapshot, String key) {
    for (final category in snapshot.categories) {
      if (category.key == key) return category.name;
    }
    return '';
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _FaqListTile extends StatelessWidget {
  const _FaqListTile({
    required this.article,
    required this.categoryName,
    required this.onTap,
  });

  final FaqArticle article;
  final String categoryName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (categoryName.isNotEmpty)
                        Text(
                          categoryName,
                          style: const TextStyle(
                            fontSize: 11,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                      Text(
                        article.title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      if (article.summary != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          article.summary!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    size: 20, color: ClosettaBrand.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
