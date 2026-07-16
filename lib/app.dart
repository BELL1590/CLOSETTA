import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_design_theme.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_theme_color.dart';
import 'data/models/user_profile.dart';

class ClosettaApp extends ConsumerWidget {
  const ClosettaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // プロフィール取得後は users.theme_color を正としてキャッシュへ同期（Phase 5.25.1）。
    ref.listen<AsyncValue<UserProfile?>>(currentProfileProvider, (_, next) {
      next.whenData((u) {
        if (u == null) return;
        final c = AppThemeColor.fromValue(u.themeColor);
        ref.read(cachedThemeColorProvider.notifier).state = c;
        // 補助キャッシュ保存は fire-and-forget（失敗してもアプリを止めない）。
        ref.read(themeColorCacheProvider).saveLastThemeColor(c);
        // デザインスキンも同様に同期（認証前画面の前回スキン表示用・UI-7A）。
        final skin = AppDesignTheme.fromValue(u.designTheme);
        ref.read(cachedDesignThemeProvider.notifier).state = skin;
        ref.read(designThemeCacheProvider).saveLastDesignTheme(skin);
        // RevenueCat を Supabase user.id で関連付け（PROD-2）。
        // isAvailable=false（mock/未対応/キー未設定）なら内部で no-op。
        final rc = ref.read(revenueCatServiceProvider);
        rc.configure(appUserId: u.id);
        // 広告 SDK（AdMob）：オンボーディング完了後・Free のみ初期化（PROD-3）。
        // フロー: UMP 同意 → canRequestAds → MobileAds.initialize → iOS ATT。
        // Premium・plan 不明・mock では初期化しない（Noop / ガード）。
        if (u.onboardingCompleted && !u.isPremium) {
          final ads = ref.read(adsServiceProvider);
          ads.initialize().then((_) => ads.requestAttIfNeeded());
        }
        // Push 同期（PROD-4）：リスナー登録・通知ON時のToken登録・
        // terminated 起動の通知タップ処理。権限 prompt はここでは出さない。
        // mock / Firebase 未設定では Noop。
        ref.read(pushControllerProvider).syncOnLogin(u);
      });
    });
    // 通知タップの Deep Link（allowlist 検証済み route のみ・認証後に消費）。
    ref.listen<String?>(pendingPushRouteProvider, (_, route) {
      if (route == null) return;
      ref.read(pendingPushRouteProvider.notifier).state = null;
      router.go(route);
    });
    // テーマカラー×デザインスキンを ThemeData 全体へ反映（Phase 5.24.2 / 5.29）。
    final colors = ref.watch(colorTokensProvider);
    final skin = ref.watch(designThemeProvider);
    return MaterialApp.router(
      title: 'CLOSETTA',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.fromTokens(colors, skin),
      routerConfig: router,
    );
  }
}
