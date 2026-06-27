import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/repositories/auth_repository.dart';

/// SplashScreen：ログイン状態とオンボーディング完了で遷移先を分岐
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
  }

  Future<void> _decide() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    // モックモードはオンボーディング済みのデモユーザーでホームへ
    if (Env.useMock) {
      context.go(RouteNames.home);
      return;
    }

    final auth = ref.read(authRepositoryProvider);
    if (!auth.isLoggedIn) {
      context.go(RouteNames.auth);
      return;
    }
    try {
      final user = await ref.read(userRepositoryProvider).fetchCurrentProfile();
      if (!mounted) return;
      context.go((user?.onboardingCompleted ?? false)
          ? RouteNames.home
          : RouteNames.onboarding);
    } catch (_) {
      if (mounted) context.go(RouteNames.auth);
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
            Text(AppConstants.appName, style: AppTextStyles.logo),
            SizedBox(height: 8),
            Text(AppConstants.appNameJa, style: AppTextStyles.sub),
            SizedBox(height: 32),
            CircularProgressIndicator(color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}
