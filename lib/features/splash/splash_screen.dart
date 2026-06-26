import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/env.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/datasources/supabase/supabase_client.dart';

/// SplashScreen（仕様書 6.1）
/// ログイン状態とオンボーディング完了状態で遷移先を分岐する。
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _decideRoute());
  }

  Future<void> _decideRoute() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    // バックエンド未設定（モックモード）は直接ホームへ
    if (!Env.isConfigured) {
      context.go(AppRoutes.home);
      return;
    }

    if (!SupabaseService.isLoggedIn) {
      context.go(AppRoutes.auth);
      return;
    }

    try {
      final user = await ref.read(userRepositoryProvider).fetchCurrentUser();
      if (!mounted) return;
      if (user == null || !user.onboardingCompleted) {
        context.go(AppRoutes.onboarding);
      } else {
        context.go(AppRoutes.home);
      }
    } catch (_) {
      if (mounted) context.go(AppRoutes.auth);
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'CLOSETTA',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryDark,
                letterSpacing: 2,
              ),
            ),
            SizedBox(height: 8),
            Text('クローゼッタ',
                style: TextStyle(color: AppColors.textSub, fontSize: 14)),
            SizedBox(height: 32),
            CircularProgressIndicator(color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}
