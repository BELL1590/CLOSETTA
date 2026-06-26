import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/wardrobe_item.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/closet/closet_screen.dart';
import '../../features/outfits/outfit_screen.dart';
import '../../features/diagnosis/diagnosis_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/item_form/item_form_screen.dart';
import '../../features/closet/item_detail_screen.dart';
import '../../features/ai_outfit/ai_outfit_screen.dart';
import '../../features/wear_log/wear_log_screen.dart';
import '../../features/purchase_memo/purchase_memo_screen.dart';
import '../../features/share_card/share_card_screen.dart';
import '../../features/billing/paywall_screen.dart';
import '../../features/splash/splash_screen.dart';
import '../../shared/widgets/main_shell.dart';
import 'app_routes.dart';

final GlobalKey<NavigatorState> _rootKey = GlobalKey<NavigatorState>();
final GlobalKey<NavigatorState> _shellKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: _rootKey,
  initialLocation: AppRoutes.splash,
  routes: [
    GoRoute(
      path: AppRoutes.splash,
      builder: (_, __) => const SplashScreen(),
    ),
    GoRoute(
      path: AppRoutes.auth,
      builder: (_, __) => const AuthScreen(),
    ),
    GoRoute(
      path: AppRoutes.onboarding,
      builder: (_, __) => const OnboardingScreen(),
    ),

    // ボトムナビ付きシェル
    ShellRoute(
      navigatorKey: _shellKey,
      builder: (_, __, child) => MainShell(child: child),
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (_, __) => const HomeScreen(),
        ),
        GoRoute(
          path: AppRoutes.closet,
          builder: (_, __) => const ClosetScreen(),
        ),
        GoRoute(
          path: AppRoutes.outfits,
          builder: (_, __) => const OutfitScreen(),
        ),
        GoRoute(
          path: AppRoutes.diagnosis,
          builder: (_, __) => const DiagnosisScreen(),
        ),
        GoRoute(
          path: AppRoutes.settings,
          builder: (_, __) => const SettingsScreen(),
        ),
      ],
    ),

    // フルスクリーン系（ルートナビゲータ）
    GoRoute(
      path: AppRoutes.itemForm,
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ItemFormScreen(item: state.extra as WardrobeItem?),
    ),
    GoRoute(
      path: AppRoutes.itemDetail,
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          ItemDetailScreen(itemId: state.extra as String),
    ),
    GoRoute(
      path: AppRoutes.aiOutfit,
      parentNavigatorKey: _rootKey,
      builder: (_, __) => const AiOutfitScreen(),
    ),
    GoRoute(
      path: AppRoutes.wearLog,
      parentNavigatorKey: _rootKey,
      builder: (_, __) => const WearLogScreen(),
    ),
    GoRoute(
      path: AppRoutes.purchaseMemo,
      parentNavigatorKey: _rootKey,
      builder: (_, __) => const PurchaseMemoScreen(),
    ),
    GoRoute(
      path: AppRoutes.shareCard,
      parentNavigatorKey: _rootKey,
      builder: (_, state) {
        final extra = (state.extra as Map?) ?? {};
        return ShareCardScreen(
          cardType: (extra['card_type'] ?? 'outfit').toString(),
          sourceId: extra['source_id'] as String?,
        );
      },
    ),
    GoRoute(
      path: AppRoutes.paywall,
      parentNavigatorKey: _rootKey,
      builder: (_, state) =>
          PaywallScreen(reason: state.extra as String?),
    ),
  ],
);
