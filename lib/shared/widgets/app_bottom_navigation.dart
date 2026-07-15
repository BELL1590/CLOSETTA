import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../config/feature_flags.dart';
import '../../core/router/route_names.dart';

typedef _NavTab = ({String path, IconData icon, IconData sel, String label});

/// ボトムナビ付きシェル（ホーム/クローゼット/コーデ/[診断]/設定）
/// 診断タブは FeatureFlags.diagnosis が true のときだけ表示する（UI-7D 補正3）。
class AppBottomNavigation extends StatelessWidget {
  final Widget child;
  const AppBottomNavigation({super.key, required this.child});

  static const _allTabs = <_NavTab>[
    (path: RouteNames.home, icon: Icons.home_outlined, sel: Icons.home, label: 'ホーム'),
    (path: RouteNames.closet, icon: Icons.checkroom_outlined, sel: Icons.checkroom, label: 'クローゼット'),
    (path: RouteNames.outfits, icon: Icons.style_outlined, sel: Icons.style, label: 'コーデ'),
    (path: RouteNames.diagnosis, icon: Icons.insights_outlined, sel: Icons.insights, label: '診断'),
    (path: RouteNames.settings, icon: Icons.settings_outlined, sel: Icons.settings, label: '設定'),
  ];

  /// v1では診断タブを一般ユーザー向けに非表示（フラグ false のとき除外）。
  static List<_NavTab> get _tabs => [
        for (final t in _allTabs)
          if (FeatureFlags.diagnosis || t.path != RouteNames.diagnosis) t,
      ];

  int _indexFor(String location) {
    final tabs = _tabs;
    final i = tabs.indexWhere((t) => location.startsWith(t.path));
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final location = GoRouterState.of(context).uri.path;
    final index = _indexFor(location);

    return Scaffold(
      body: child,
      // 端末のフォント拡大設定でラベルが折り返さないよう倍率を抑える。
      // 「クローゼット」を常に1行で表示するためのガード。
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.1,
        child: BottomNavigationBar(
          currentIndex: index,
          // ラベルを1行に収めるためフォントを抑える（theme と一致させる）
          selectedFontSize: 11,
          unselectedFontSize: 11,
          onTap: (i) => context.go(tabs[i].path),
          items: [
            for (final t in tabs)
              BottomNavigationBarItem(
                icon: Icon(t.icon),
                activeIcon: Icon(t.sel),
                label: t.label,
              ),
          ],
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
        color: const Color(0xFFF8F2EE),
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
        child: Icon(_icon, size: 40, color: const Color(0xFFD9B8A8)),
      );
}
