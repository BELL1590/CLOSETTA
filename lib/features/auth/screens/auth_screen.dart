import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/auth_error_log.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../domain/services/analytics_service.dart';
import '../../legal/legal_content.dart';
import '../../../shared/widgets/app_button.dart';
import '../widgets/social_login_buttons.dart';

/// 認証フローの段階（Phase PROD-5）。
/// パスワード認証を廃止し、SNS ログイン＋メール6桁OTPへ統一する。
enum _AuthStep { social, emailInput, otpInput }

/// AuthScreen：SNSログイン + メール6桁OTP
///
/// - Android：Google + メール。iOS：Apple + Google + メール（SocialLoginButtons）
/// - メール → 6桁コード送信 → コード入力 → ログイン/新規登録
/// - パスワード・新規登録タブ・再設定は廃止（マジックリンクも不採用）
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen>
    with WidgetsBindingObserver {
  final _email = TextEditingController();
  final _otp = TextEditingController();

  _AuthStep _step = _AuthStep.social;
  bool _loading = false; // OTP 送信 / 検証の in-flight
  bool _socialLoading = false;
  String? _error;
  String? _notice; // OAuth キャンセル等の控えめな案内（エラー扱いにしない）
  String _sentEmail = '';

  // 再送クールダウン（§9）。Timer 重複なし・dispose で破棄・復帰時に再計算。
  static const int _resendCooldownSeconds = 60;
  int _resendRemaining = 0;
  DateTime? _resendDeadline;
  Timer? _resendTimer;

  bool get _busy => _loading || _socialLoading;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resendTimer?.cancel();
    _email.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // バックグラウンド復帰時は残り時間を deadline から再計算する（§9）。
    if (state == AppLifecycleState.resumed) _recalcResend();
  }

  // ---- 再送タイマー ----

  void _startResendCooldown() {
    _resendDeadline =
        DateTime.now().add(const Duration(seconds: _resendCooldownSeconds));
    _resendTimer?.cancel();
    _resendTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _recalcResend());
    _recalcResend();
  }

  void _recalcResend() {
    final deadline = _resendDeadline;
    if (deadline == null) return;
    final remaining = deadline.difference(DateTime.now()).inSeconds;
    final next = remaining > 0 ? remaining : 0;
    if (next == 0) _resendTimer?.cancel();
    if (mounted && next != _resendRemaining) {
      setState(() => _resendRemaining = next);
    } else {
      _resendRemaining = next;
    }
  }

  // ---- ロジック（standard / Rose 共有）----

  bool _isValidEmail(String email) {
    // 厳密すぎない一般的なメール形式（前後空白は呼び出し側で除去）。
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  }

  /// メールアドレスをマスクする（be***@example.com・§8）。
  String _maskEmail(String email) {
    final at = email.indexOf('@');
    if (at <= 0) return email;
    final local = email.substring(0, at);
    final domain = email.substring(at);
    final visible = local.length <= 2 ? local.substring(0, 1) : local.substring(0, 2);
    return '$visible***$domain';
  }

  /// 6桁コードを送信する（§7）。
  Future<void> _sendOtp() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (!_isValidEmail(email)) {
      setState(() => _error = 'メールアドレスを確認してください');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    analytics.log(AppEvents.emailOtpStarted);
    try {
      await auth.sendEmailOtp(email);
      analytics.log(AppEvents.emailOtpSent);
      if (!mounted) return;
      setState(() {
        _sentEmail = email;
        _otp.clear();
        _step = _AuthStep.otpInput;
      });
      _startResendCooldown();
    } catch (e, st) {
      // 例外全文・内部コードは表示しない（固定文言・§10）。
      logAuthError('[auth] send email otp failed:', e, st);
      analytics.log(AppEvents.emailOtpSendFailed);
      if (mounted) {
        setState(() => _error = '認証コードを送信できませんでした。時間をおいて再度お試しください。');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 6桁コードを検証してログイン/新規登録する（§8/§12）。
  Future<void> _verifyOtp() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (code.length != 6 || int.tryParse(code) == null) {
      setState(() => _error = '認証コードが正しくありません');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    // await 前に依存を退避（成功後は Router 遷移で dispose されうる）。
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final userRepo = ref.read(userRepositoryProvider);
    final consent = ref.read(consentRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    analytics.log(AppEvents.emailOtpVerifyStarted);
    try {
      await auth.verifyEmailOtp(email: _sentEmail, token: code);
      // ログイン方式に依らず public.users を整える（共通化・Phase 5.27）。
      await userRepo.ensureCurrentUserProfile();
      // 続行＝規約・プライバシーへの同意（メール入力画面で明示）。
      // 同意したバージョン・日時を保存（冪等・失敗しても導線は止めない）。
      unawaited(consent.recordCurrentConsent());
      analytics.log(AppEvents.emailOtpVerified);
      // 新規/既存判定はメールではなく、プロフィールの onboarding 状態で行う
      // （AuthController.resolve → Router redirect が Onboarding/Home へ）。
      await authController.refresh();
    } catch (e, st) {
      logAuthError('[auth] verify email otp failed:', e, st);
      analytics.log(AppEvents.emailOtpVerifyFailed);
      if (mounted) {
        setState(() => _error = _humanizeOtpError(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Supabase 例外を固定文言へ変換する（内部コード・全文は出さない・§10）。
  String _humanizeOtpError(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('expired') || msg.contains('token has expired')) {
      return '認証コードの有効期限が切れています';
    }
    if (msg.contains('invalid') ||
        msg.contains('otp') ||
        msg.contains('token')) {
      return '認証コードが正しくありません';
    }
    if (msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('timeout') ||
        msg.contains('connection')) {
      return '通信に失敗しました';
    }
    return '時間をおいて再度お試しください';
  }

  /// コードを再送する（クールダウン中は無効・§9）。
  Future<void> _resendOtp() async {
    if (_busy || _resendRemaining > 0) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final auth = ref.read(authRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.resendEmailOtp(_sentEmail);
      analytics.log(AppEvents.emailOtpResent);
      _startResendCooldown();
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('認証コードを再送しました')));
      }
    } catch (e, st) {
      logAuthError('[auth] resend email otp failed:', e, st);
      if (mounted) {
        setState(() => _error = '時間をおいて再度お試しください');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goToEmailInput() {
    setState(() {
      _step = _AuthStep.emailInput;
      _error = null;
      _notice = null;
    });
  }

  void _backToSocial() {
    setState(() {
      _step = _AuthStep.social;
      _error = null;
    });
  }

  void _changeEmail() {
    _resendTimer?.cancel();
    setState(() {
      _step = _AuthStep.emailInput;
      _otp.clear();
      _error = null;
    });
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
    // await 前に依存を退避（refresh 後は Router 遷移で dispose されうる）。
    final userRepo = ref.read(userRepositoryProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await run();
      switch (result) {
        case SocialSignInResult.success:
          await userRepo.ensureCurrentUserProfile();
          await authController.refresh();
        case SocialSignInResult.cancelled:
          // ユーザーが閉じただけ。エラー扱いにせず控えめに知らせる。
          if (mounted) {
            setState(() => _notice = 'ログインはキャンセルされました');
          }
        case SocialSignInResult.notConfigured:
          if (mounted) {
            messenger.showSnackBar(SnackBar(
                content: Text('$providerログインに失敗しました。設定を確認してください。')));
          }
      }
    } catch (e, st) {
      logAuthError('[auth] social sign in failed:', e, st);
      if (mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text('$providerログインに失敗しました。設定を確認してください。')));
      }
    } finally {
      if (mounted) setState(() => _socialLoading = false);
    }
  }

  // ---- 描画 ----

  @override
  Widget build(BuildContext context) {
    final isRose =
        ref.watch(designThemeProvider) == AppDesignTheme.closettaRose;
    final colors = isRose ? ref.watch(colorTokensProvider) : null;
    return Scaffold(
      backgroundColor: colors?.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(isRose ? 20 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(isRose, colors),
                const SizedBox(height: 28),
                switch (_step) {
                  _AuthStep.social => _socialStep(isRose, colors),
                  _AuthStep.emailInput => _emailStep(isRose, colors),
                  _AuthStep.otpInput => _otpStep(isRose, colors),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool isRose, ColorTokens? colors) {
    final mainText = colors?.textMain ?? AppColors.textMain;
    final subText = colors?.textSubtle ?? AppColors.textSub;
    if (isRose) {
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
                  color: mainText)),
          const SizedBox(height: 12),
          Text('おかえりなさい',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: mainText)),
          const SizedBox(height: 4),
          Text('CLOSETTAで今日の服を決めましょう',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: subText)),
        ],
      );
    }
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: 24),
        Text('CLOSETTA',
            textAlign: TextAlign.center, style: AppTextStyles.logo),
        SizedBox(height: 8),
        Text('毎朝の「何着よう」を、もっとラクに。',
            textAlign: TextAlign.center, style: AppTextStyles.sub),
      ],
    );
  }

  // --- step: SNS + メールで続ける ---

  Widget _socialStep(bool isRose, ColorTokens? colors) {
    final subText = colors?.textSubtle ?? AppColors.textSub;
    final primaryDark = colors?.primaryDark ?? AppColors.primaryDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SocialLoginButtons(
          loading: _socialLoading,
          onGoogle: () => _social(
              () => ref.read(authRepositoryProvider).signInWithGoogle(),
              provider: 'Google'),
          onApple: () => _social(
              () => ref.read(authRepositoryProvider).signInWithApple(),
              provider: 'Apple'),
        ),
        if (_socialLoading) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text('ログインしています',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: subText)),
          ),
        ],
        const SizedBox(height: 20),
        _orDivider('または', subText),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: _busy ? null : _goToEmailInput,
          icon: Icon(Icons.mail_outline, color: primaryDark),
          style: OutlinedButton.styleFrom(
            foregroundColor: primaryDark,
            minimumSize: const Size.fromHeight(52),
          ),
          label: const Text('メールで続ける'),
        ),
        if (_notice != null) ...[
          const SizedBox(height: 12),
          _noticeBox(_notice!, colors),
        ],
        const SizedBox(height: 16),
        _legalRow(subText),
      ],
    );
  }

  // --- step: メールアドレス入力 ---

  Widget _emailStep(bool isRose, ColorTokens? colors) {
    final mainText = colors?.textMain ?? AppColors.textMain;
    final subText = colors?.textSubtle ?? AppColors.textSub;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('メールで続ける',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: mainText)),
        const SizedBox(height: 8),
        Text('入力したメールアドレスに6桁の認証コードを送ります',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: subText)),
        const SizedBox(height: 20),
        _fieldLabel('メールアドレス', mainText),
        const SizedBox(height: 6),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _sendOtp(),
          decoration: const InputDecoration(
            hintText: 'you@example.com',
            prefixIcon: Icon(Icons.mail_outline),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _errorBox(_error!, colors),
        ],
        const SizedBox(height: 20),
        AppButton(
          label: '認証コードを送る',
          loading: _loading,
          onPressed: _busy ? null : _sendOtp,
        ),
        TextButton(
          onPressed: _busy ? null : _backToSocial,
          child: Text('戻る',
              style: TextStyle(color: colors?.primaryDark ?? AppColors.primaryDark)),
        ),
        const SizedBox(height: 4),
        Text('初めての方はアカウントが作成されます',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: subText)),
        const SizedBox(height: 8),
        // 新規登録時の同意（§6）。タップで各法務ページを開ける。
        _consentNotice(subText, colors),
      ],
    );
  }

  /// 「続けると規約・プライバシーに同意」の注意書き＋法務リンク（§6）。
  Widget _consentNotice(Color color, ColorTokens? colors) {
    final linkColor = colors?.primaryDark ?? AppColors.primaryDark;
    final linkStyle = TextStyle(
        fontSize: 11, color: linkColor, fontWeight: FontWeight.w600);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('続けると', style: TextStyle(fontSize: 11, color: color)),
        GestureDetector(
          onTap: () => _openLegal(LegalDoc.terms),
          child: Text('利用規約', style: linkStyle),
        ),
        Text('と', style: TextStyle(fontSize: 11, color: color)),
        GestureDetector(
          onTap: () => _openLegal(LegalDoc.privacy),
          child: Text('プライバシーポリシー', style: linkStyle),
        ),
        Text('に同意したものとみなします',
            style: TextStyle(fontSize: 11, color: color)),
      ],
    );
  }

  void _openLegal(LegalDoc doc) {
    context.push(RouteNames.legal, extra: doc);
  }

  // --- step: OTP 入力 ---

  Widget _otpStep(bool isRose, ColorTokens? colors) {
    final mainText = colors?.textMain ?? AppColors.textMain;
    final subText = colors?.textSubtle ?? AppColors.textSub;
    final primaryDark = colors?.primaryDark ?? AppColors.primaryDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('認証コードを入力',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: mainText)),
        const SizedBox(height: 8),
        Text('${_maskEmail(_sentEmail)} に送信しました',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: subText)),
        const SizedBox(height: 20),
        _fieldLabel('6桁の認証コード', mainText),
        const SizedBox(height: 6),
        TextField(
          controller: _otp,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.done,
          maxLength: 6,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          style: const TextStyle(fontSize: 22, letterSpacing: 8),
          textAlign: TextAlign.center,
          onSubmitted: (_) => _verifyOtp(),
          decoration: const InputDecoration(
            hintText: '______',
            counterText: '',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _errorBox(_error!, colors),
        ],
        const SizedBox(height: 20),
        AppButton(
          label: '認証する',
          loading: _loading,
          onPressed: _busy ? null : _verifyOtp,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: (_busy || _resendRemaining > 0) ? null : _resendOtp,
          child: Text(
            _resendRemaining > 0
                ? 'コードを再送（$_resendRemaining秒）'
                : 'コードを再送',
            style: TextStyle(color: primaryDark),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : _changeEmail,
          child: Text('メールアドレスを変更', style: TextStyle(color: primaryDark)),
        ),
      ],
    );
  }

  // ---- 共通パーツ ----

  Widget _orDivider(String label, Color color) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(label, style: TextStyle(color: color, fontSize: 12)),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }

  Widget _fieldLabel(String label, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(label,
          style: TextStyle(fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _noticeBox(String text, ColorTokens? colors) {
    final surface = colors?.surfaceSoft ?? AppColors.surface;
    final border = colors?.border ?? AppColors.border;
    final subText = colors?.textSubtle ?? AppColors.textSub;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: subText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12, color: subText)),
          ),
        ],
      ),
    );
  }

  Widget _errorBox(String text, ColorTokens? colors) {
    final surface = colors?.surfaceSoft ?? AppColors.surface;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.warning),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, size: 18, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legalRow(Color color) {
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton(
          onPressed: () => _openLegal(LegalDoc.terms),
          child: const Text('利用規約', style: TextStyle(fontSize: 12)),
        ),
        TextButton(
          onPressed: () => _openLegal(LegalDoc.privacy),
          child:
              const Text('プライバシーポリシー', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}
