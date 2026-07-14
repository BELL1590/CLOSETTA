import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/color_tokens.dart';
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

  // ---- Rose 認証UI用の表示状態（Phase UI-7A・standard では未使用）----
  bool _showPassword = false;
  bool _emailSentView = false; // 新規登録後のメール確認案内ビュー
  String _sentEmail = '';
  bool _resending = false;
  String? _notice; // OAuthキャンセル等の控えめな案内（エラー扱いにしない）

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
      _notice = null;
    });
    // await 前に依存を退避（refresh 後は Router 遷移で dispose されうる）
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final userRepo = ref.read(userRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final isRose =
        ref.read(designThemeProvider) == AppDesignTheme.closettaRose;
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
      // メール確認が必要な場合はセッションが無い。Rose では確認案内ビューへ
      // 切り替える（standard の挙動・文言は従来どおり変更しない）。
      if (!_isLogin && !auth.isLoggedIn && isRose && mounted) {
        setState(() {
          _sentEmail = email;
          _emailSentView = true;
        });
      }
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
      _notice = null;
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
          // Rose では控えめな案内テキストを表示する（standard は描画しない）。
          debugPrint('[auth] social cancelled（SnackBarなし）');
          if (mounted) {
            setState(() => _notice = 'ログインはキャンセルされました');
          }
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
    // CLOSETTA Rose 選択時（前回スキンキャッシュ含む）のみ専用レイアウト。
    // 認証処理・SNSログイン・遷移ロジックは standard と完全共有する（UI-7A）。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context);
    }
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

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7A）----

  Widget _buildRose(BuildContext context) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _emailSentView
                ? _roseEmailSent(colors)
                : _roseAuthForm(context, colors),
          ),
        ),
      ),
    );
  }

  Widget _roseAuthForm(BuildContext context, ColorTokens colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text('CLOSETTA',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: 6,
                color: colors.textMain)),
        const SizedBox(height: 12),
        Text(_isLogin ? 'おかえりなさい' : 'CLOSETTAをはじめる',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textMain)),
        const SizedBox(height: 4),
        Text(
            _isLogin
                ? 'CLOSETTAで今日の服を決めましょう'
                : '手持ちの服を登録して、AIコーデを始めましょう',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.textSubtle)),
        const SizedBox(height: 28),
        // SNSログイン（既存共通部品・処理を再利用。busy 中は全ボタン無効化）
        SocialLoginButtons(
          loading: _busy,
          onGoogle: () => _social(
              () => ref.read(authRepositoryProvider).signInWithGoogle(),
              provider: 'Google'),
          onApple: () => _social(
              () => ref.read(authRepositoryProvider).signInWithApple(),
              provider: 'Apple'),
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              _socialLoading || _isLogin ? 'ログインしています' : '登録しています',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.textSubtle),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('または メールでログイン',
                  style: TextStyle(color: colors.textSubtle, fontSize: 12)),
            ),
            const Expanded(child: Divider()),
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
          obscureText: !_showPassword,
          prefixIcon: Icons.lock_outline,
          // 表示切替（IconButton は既定 48px でタップ領域 44px 以上を満たす）
          suffix: IconButton(
            tooltip: _showPassword ? 'パスワードを隠す' : 'パスワードを表示',
            icon: Icon(
                _showPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: colors.textSubtle),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
        if (_notice != null) ...[
          const SizedBox(height: 12),
          // キャンセルは失敗ではないため、エラー色を使わず控えめに知らせる
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 18, color: colors.textSubtle),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_notice!,
                      style:
                          TextStyle(fontSize: 12, color: colors.textSubtle)),
                ),
              ],
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.warning),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline,
                      size: 18, color: AppColors.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_error!,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.warning)),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        AppButton(
          label: _isLogin ? 'ログイン' : '新規登録',
          loading: _loading,
          onPressed: _busy ? null : _submit,
        ),
        if (_isLogin)
          TextButton(
            onPressed: _busy ? null : _openPasswordReset,
            child: Text('パスワードをお忘れですか？',
                style: TextStyle(color: colors.primaryDark)),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _isLogin = !_isLogin;
                    _error = null;
                    _notice = null;
                  }),
          child: Text(
            _isLogin ? 'アカウントを作る' : 'すでにアカウントをお持ちの方',
            style: TextStyle(color: colors.primaryDark),
          ),
        ),
        if (!_isLogin) ...[
          const SizedBox(height: 4),
          Text(
            '登録することで、利用規約とプライバシーポリシーに同意したものとみなされます。',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 11, height: 1.6, color: colors.textSubtle),
          ),
        ],
        const SizedBox(height: 4),
        // 法務リンク（準備中の間は既存の安全な案内に統一）
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => _legalPlaceholder('利用規約'),
              child: const Text('利用規約', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: () => _legalPlaceholder('プライバシーポリシー'),
              child: const Text('プライバシーポリシー',
                  style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ],
    );
  }

  /// 新規登録後のメール確認案内（Rose・§8）。
  Widget _roseEmailSent(ColorTokens colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.mark_email_read_outlined,
            size: 44, color: colors.primaryDark),
        const SizedBox(height: 12),
        Text('確認メールを送信しました',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textMain)),
        const SizedBox(height: 8),
        Text('メール内のリンクを開いて登録を完了してください',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.textSubtle)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surfaceSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              Text('送信先',
                  style: TextStyle(fontSize: 11, color: colors.textSubtle)),
              const SizedBox(height: 2),
              Text(_sentEmail,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: colors.textMain)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text('メールが届かない場合は、迷惑メールフォルダもご確認ください。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.textSubtle)),
        if (_resending) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text('確認メールを再送しています',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.textSubtle)),
          ),
        ],
        const SizedBox(height: 20),
        AppButton(
          label: '確認メールを再送',
          loading: _resending,
          onPressed: _resending ? null : _resendConfirmation,
        ),
        TextButton(
          onPressed: _resending
              ? null
              : () => setState(() => _emailSentView = false),
          child: Text('メールアドレスを変更する',
              style: TextStyle(color: colors.primaryDark)),
        ),
      ],
    );
  }

  /// 確認メールの再送（Rose・§8）。既存レート制限は Supabase 側に従う。
  Future<void> _resendConfirmation() async {
    if (_resending) return;
    setState(() => _resending = true);
    // await 前に依存を退避（await 後に ref は触らない）
    final auth = ref.read(authRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.resendSignUpConfirmation(_sentEmail);
      messenger.showSnackBar(
          const SnackBar(content: Text('確認メールを再送しました')));
    } catch (e, st) {
      logAuthError('[auth] resend signup email failed:', e, st);
      messenger.showSnackBar(const SnackBar(
          content: Text('再送できませんでした。しばらくしてからもう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  /// パスワード再設定（Rose・§9）。既存 sendPasswordReset を利用する。
  Future<void> _openPasswordReset() async {
    final auth = ref.read(authRepositoryProvider);
    final resetEmail = TextEditingController(text: _email.text.trim());
    var sending = false;
    var sent = false;
    String? error;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: sent
                ? [
                    const Text('再設定メールを送信しました',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    const Text('メール内のリンクから新しいパスワードを設定してください',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textSub)),
                    const SizedBox(height: 20),
                    AppButton(
                      label: '閉じる',
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ]
                : [
                    const Text('パスワードを再設定',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    const Text('登録したメールアドレスを入力してください',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textSub)),
                    const SizedBox(height: 16),
                    AppTextField(
                      label: 'メールアドレス',
                      controller: resetEmail,
                      keyboardType: TextInputType.emailAddress,
                      prefixIcon: Icons.mail_outline,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(error!,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.warning)),
                    ],
                    const SizedBox(height: 16),
                    AppButton(
                      label: '再設定メールを送る',
                      loading: sending,
                      onPressed: sending
                          ? null
                          : () async {
                              final em = resetEmail.text.trim();
                              if (em.isEmpty || !em.contains('@')) {
                                setSheet(
                                    () => error = 'メールアドレスを入力してください');
                                return;
                              }
                              setSheet(() {
                                sending = true;
                                error = null;
                              });
                              try {
                                await auth.sendPasswordReset(em);
                                if (!ctx.mounted) return;
                                setSheet(() {
                                  sending = false;
                                  sent = true;
                                });
                              } catch (e, st) {
                                logAuthError(
                                    '[auth] password reset failed:', e, st);
                                if (!ctx.mounted) return;
                                setSheet(() {
                                  sending = false;
                                  error =
                                      '送信できませんでした。入力内容や通信環境を確認してください';
                                });
                              }
                            },
                    ),
                  ],
          ),
        ),
      ),
    );
    resetEmail.dispose();
  }

  void _legalPlaceholder(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label は準備中です')),
    );
  }
}
