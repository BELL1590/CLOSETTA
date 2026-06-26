import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/routing/app_routes.dart';

/// ボトムナビ付きシェル（仕様書 4.3）
/// ホーム / クローゼット / コーデ / 診断 / 設定
class MainShell extends StatelessWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  static const _tabs = [
    (path: AppRoutes.home, icon: Icons.home_outlined, sel: Icons.home, label: 'ホーム'),
    (path: AppRoutes.closet, icon: Icons.checkroom_outlined, sel: Icons.checkroom, label: 'クローゼット'),
    (path: AppRoutes.outfits, icon: Icons.style_outlined, sel: Icons.style, label: 'コーデ'),
    (path: AppRoutes.diagnosis, icon: Icons.insights_outlined, sel: Icons.insights, label: '診断'),
    (path: AppRoutes.settings, icon: Icons.settings_outlined, sel: Icons.settings, label: '設定'),
  ];

  int _indexFor(String location) {
    final i = _tabs.indexWhere((t) => location.startsWith(t.path));
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final index = _indexFor(location);

    return Scaffold(
      body: child,
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: index,
        onTap: (i) => context.go(_tabs[i].path),
        items: [
          for (final t in _tabs)
            BottomNavigationBarItem(
              icon: Icon(t.icon),
              activeIcon: Icon(t.sel),
              label: t.label,
            ),
        ],
      ),
    );
  }
}
