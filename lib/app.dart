import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/models/user_profile.dart';

class ClosettaApp extends ConsumerWidget {
  const ClosettaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // プロフィール取得後の各種同期（テーマは固定のため同期しない・UI-1）。
    ref.listen<AsyncValue<UserProfile?>>(currentProfileProvider, (_, next) {
      next.whenData((u) {
        if (u == null) return;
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
    // CLOSETTA 専用の固定ライトテーマ（1種類のみ・UI-1 §3）。
    return MaterialApp.router(
      title: 'CLOSETTA',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      // v1 は日本語固定（DatePicker 等の Material/Cupertino 文言・UI-6 §28）。
      locale: const Locale('ja', 'JP'),
      supportedLocales: const [Locale('ja', 'JP')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
