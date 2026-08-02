import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/route_names.dart';
import '../../core/theme/closetta_brand.dart';

typedef _NavTab = ({String path, IconData icon, IconData sel, String label});

/// ボトムナビ付きシェル（Phase UI-1 §6）。
///
/// タブは**4項目に固定**：ホーム / クローゼット / 提案 / 記録。
/// 白背景・上に細い境界線・選択中はローズ・未選択はグレー・ラベルは常時表示。
/// 既存のルートと画面はそのまま使う（タブ切替で再取得は行わない）。
class AppBottomNavigation extends StatelessWidget {
  final Widget child;
  const AppBottomNavigation({super.key, required this.child});

  static const tabs = <_NavTab>[
    (
      path: RouteNames.home,
      icon: Icons.home_outlined,
      sel: Icons.home,
      label: 'ホーム'
    ),
    (
      path: RouteNames.closet,
      icon: Icons.checkroom_outlined,
      sel: Icons.checkroom,
      label: 'クローゼット'
    ),
    (
      path: RouteNames.outfits,
      icon: Icons.auto_awesome_outlined,
      sel: Icons.auto_awesome,
      label: '提案'
    ),
    (
      path: RouteNames.records,
      icon: Icons.event_note_outlined,
      sel: Icons.event_note,
      label: '記録'
    ),
  ];

  /// 現在地に対応するタブ。タブ外（設定など）は 0 を返す。
  int _indexFor(String location) {
    final i = tabs.indexWhere((t) => location.startsWith(t.path));
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final index = _indexFor(location);

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: child,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: ClosettaBrand.surface,
          border: Border(
            top: BorderSide(color: ClosettaBrand.border),
          ),
        ),
        // 端末のフォント拡大でラベルが折り返さないよう倍率を抑える
        // （「クローゼット」を常に1行に収めるためのガード）。
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.1,
          child: SafeArea(
            top: false,
            child: BottomNavigationBar(
              currentIndex: index,
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.transparent,
              elevation: 0,
              selectedItemColor: ClosettaBrand.primary,
              unselectedItemColor: ClosettaBrand.textSecondary,
              showSelectedLabels: true,
              showUnselectedLabels: true,
              selectedFontSize: 11,
              unselectedFontSize: 11,
              // 同じタブの再タップでは遷移しない（不要な再構築・再取得を避ける）。
              onTap: (i) {
                if (i == index && location.startsWith(tabs[i].path)) return;
                context.go(tabs[i].path);
              },
              items: [
                for (final t in tabs)
                  BottomNavigationBarItem(
                    icon: Icon(t.icon),
                    activeIcon: Icon(t.sel),
                    label: t.label,
                    tooltip: t.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// アイテムサムネイル（画像なしはカテゴリ別アイコン）
class ItemThumbnail extends StatelessWidget {
  final String? imageUrl;
  final String category;
  final double radius;

  const ItemThumbnail({
    super.key,
    required this.imageUrl,
    required this.category,
    this.radius = 16,
  });

  IconData get _icon {
    switch (category) {
      case 'トップス':
        return Icons.dry_cleaning_outlined;
      case 'ボトムス':
        return Icons.architecture;
      case 'アウター':
        return Icons.checkroom;
      case '靴':
        return Icons.ice_skating_outlined;
      case 'バッグ':
        return Icons.shopping_bag_outlined;
      case '雨具':
        return Icons.umbrella_outlined;
      case '防寒具':
        return Icons.ac_unit;
      default:
        return Icons.diamond_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: ClosettaBrand.secondarySurface,
        width: double.infinity,
        child: (imageUrl != null && imageUrl!.isNotEmpty)
            ? CachedNetworkImage(
                imageUrl: imageUrl!,
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    const Center(child: CircularProgressIndicator()),
                errorWidget: (_, __, ___) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() => Center(
        child: Icon(_icon, size: 40, color: ClosettaBrand.disabled),
      );
}
