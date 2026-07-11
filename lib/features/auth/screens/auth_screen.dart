import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/auth_error_log.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../widgets/social_login_buttons.dart';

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
  bool _socialLoading = false;
  String? _error;

  bool get _busy => _loading || _socialLoading;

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
    // await 前に依存を退避（refresh 後は Router 遷移で dispose されうる）
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final userRepo = ref.read(userRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    try {
      if (_isLogin) {
        await auth.signInWithEmail(email, password);
      } else {
        analytics.log(AppEvents.signupStarted);
        await auth.signUpWithEmail(email, password);
        analytics.log(AppEvents.signupCompleted);
      }
      // users 行が無ければ作成・補完（ログイン方式に依らず一本化・Phase 5.27）
      await userRepo.ensureCurrentUserProfile();
      // 認証状態を再判定 → Router の redirect が Onboarding/Home へ遷移させる
      await authController.refresh();
    } catch (e, st) {
      // 原因調査用ログ（SnackBar/表示文言は従来どおり humanizeError のまま）。
      logAuthError(
          _isLogin ? '[auth] sign in failed:' : '[auth] sign up failed:',
          e,
          st);
      if (mounted) setState(() => _error = humanizeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _social(
    Future<SocialSignInResult> Function() run, {
    String provider = 'Google',
  }) async {
    if (_busy) return; // 多重タップ・同時ログイン処理の禁止
    setState(() {
      _socialLoading = true;
      _error = null;
    });
    // await 前に依存を退避（refresh 後は Router 遷移で dispose されうる）
    final userRepo = ref.read(userRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await run();
      debugPrint('[auth] social 結果: $result（provider=$provider）');
      switch (result) {
        case SocialSignInResult.success:
          // ログイン方式に依らず public.users を整える（共通化）。
          debugPrint('[auth] ensureCurrentUserProfile 開始');
          await userRepo.ensureCurrentUserProfile();
          debugPrint('[auth] ensureCurrentUserProfile 成功');
          debugPrint('[auth] authController.refresh 開始');
          await authController.refresh();
          debugPrint('[auth] authController.refresh 成功（Router が遷移）');
        case SocialSignInResult.cancelled:
          // ユーザーが閉じただけ。SnackBar は出さない。
          debugPrint('[auth] social cancelled（SnackBarなし）');
        case SocialSignInResult.notConfigured:
          // Supabase 未設定。設定ミスとして案内する。
          debugPrint('[auth] social notConfigured（Supabase未設定）');
          if (mounted) {
            messenger.showSnackBar(SnackBar(
                content: Text('$providerログインに失敗しました。設定を確認してください。')));
          }
      }
    } catch (e, st) {
      // tokenMissing（SocialSignInException）や signInWithIdToken 失敗など。
      // 秘密情報は logAuthError / この分岐では扱わない。
      logAuthError('[auth] social sign in failed:', e, st);
      debugPrint('[auth] ensureProfile/refresh 前後いずれかで失敗した可能性: '
          '${e.runtimeType}');
      if (mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text('$providerログインに失敗しました。設定を確認してください。')));
      }
    } finally {
      if (mounted) setState(() => _socialLoading = false);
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
                const Text('毎朝の「何着よう」を、もっとラクに。',
                    textAlign: TextAlign.center, style: AppTextStyles.sub),
                const SizedBox(height: 4),
                Text(_isLogin ? 'おかえりなさい' : 'はじめましょう',
                    textAlign: TextAlign.center, style: AppTextStyles.sub),
                const SizedBox(height: 32),
                // SNSログイン（Platform 別：iOS は Apple + Google、Android は Google）
                SocialLoginButtons(
                  loading: _socialLoading,
                  onGoogle: () => _social(
                      () => ref.read(authRepositoryProvider).signInWithGoogle(),
                      provider: 'Google'),
                  onApple: () => _social(
                      () => ref.read(authRepositoryProvider).signInWithApple(),
                      provider: 'Apple'),
                ),
                const SizedBox(height: 20),
                const Row(
                  children: [
                    Expanded(child: Divider()),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('または メールでログイン',
                          style: TextStyle(
                              color: AppColors.textSub, fontSize: 12)),
                    ),
                    Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 20),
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
                  onPressed: _busy ? null : _submit,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _busy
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
