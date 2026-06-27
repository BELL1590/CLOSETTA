import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';

/// AuthScreen：メール登録 / ログイン
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isLogin = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.length < 6) {
      setState(() => _error = 'メールアドレスと6文字以上のパスワードを入力してください');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    try {
      final userRepo = ref.read(userRepositoryProvider);
      if (_isLogin) {
        await auth.signInWithEmail(email, password);
      } else {
        analytics.log(AppEvents.signupStarted);
        await auth.signUpWithEmail(email, password);
        analytics.log(AppEvents.signupCompleted);
      }
      // users 行が無ければ作成（トリガ未適用環境のフォールバック）
      await userRepo.createUserProfileIfNeeded();
      if (!mounted) return;
      final user = await userRepo.fetchCurrentProfile();
      if (!mounted) return;
      context.go((user?.onboardingCompleted ?? false)
          ? RouteNames.home
          : RouteNames.onboarding);
    } catch (e) {
      setState(() => _error = humanizeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                const Text('CLOSETTA',
                    textAlign: TextAlign.center, style: AppTextStyles.logo),
                const SizedBox(height: 8),
                Text(_isLogin ? 'おかえりなさい' : 'はじめましょう',
                    textAlign: TextAlign.center, style: AppTextStyles.sub),
                const SizedBox(height: 32),
                AppTextField(
                  label: 'メールアドレス',
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  prefixIcon: Icons.mail_outline,
                ),
                const SizedBox(height: 12),
                AppTextField(
                  label: 'パスワード（6文字以上）',
                  controller: _password,
                  obscureText: true,
                  prefixIcon: Icons.lock_outline,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(color: AppColors.warning)),
                ],
                const SizedBox(height: 24),
                AppButton(
                  label: _isLogin ? 'ログイン' : '新規登録',
                  loading: _loading,
                  onPressed: _submit,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _isLogin = !_isLogin;
                            _error = null;
                          }),
                  child: Text(
                    _isLogin ? 'アカウントを作る' : 'すでにアカウントをお持ちの方',
                    style: const TextStyle(color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
