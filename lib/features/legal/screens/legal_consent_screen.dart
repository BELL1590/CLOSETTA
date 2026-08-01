import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../legal_content.dart';

/// 利用規約等への必須同意画面（Phase PROD-5.1）。
///
/// 認証成功後・オンボーディング/ホームへ進む前に、同意が必要なユーザーにだけ表示する。
/// 表示条件の判定は AuthController の共通 post-auth 処理（認証方式に依らない）。
///
/// - チェックボックスは初期 false。チェックされるまで同意ボタンは無効
/// - 法務ページはプッシュ遷移（戻ってもチェック状態を維持）
/// - 保存成功を await してから通常画面へ進む（fire-and-forget にしない）
/// - 保存失敗時は画面を維持し、エラー表示＋再試行できる
/// - 保存中はチェックボックス・ボタンを操作不可（二重タップ防止）
/// - standard / Rose 両デザイン（ColorTokens 経由）・Semantics 対応
class LegalConsentScreen extends ConsumerStatefulWidget {
  const LegalConsentScreen({super.key});

  @override
  ConsumerState<LegalConsentScreen> createState() => _LegalConsentScreenState();
}

class _LegalConsentScreenState extends ConsumerState<LegalConsentScreen> {
  /// 同意チェック（初期状態は必ず未選択）。
  bool _agreed = false;
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    // 二重タップ・重複保存の防止（未チェック時は押せない）。
    if (_saving || !_agreed) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    // await 前に退避（成功後は Router 遷移でこの画面が dispose されうる）。
    final controller = ref.read(authControllerProvider.notifier);
    try {
      // 保存成功を待ってから通常画面へ進む（fire-and-forget にしない）。
      final ok = await controller.submitConsent();
      if (!ok && mounted) {
        setState(() => _error =
            '同意の保存に失敗しました。通信状態を確認して、もう一度お試しください。');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            '同意の保存に失敗しました。通信状態を確認して、もう一度お試しください。');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 「同意せず終了」：確認ダイアログ → ログアウト（Push Token 解除含む）。
  Future<void> _declineAndExit() async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('同意せずに終了しますか？'),
        content: const Text(
            '同意いただけない場合、CLOSETTA をご利用いただけません。\n'
            'ログアウトして認証画面に戻ります。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('戻る')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('同意せず終了',
                  style: TextStyle(color: AppColors.warning))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // await 前に退避（ログアウト後は Router 遷移で dispose されうる）。
    final auth = ref.read(authRepositoryProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final push = ref.read(pushControllerProvider);
    setState(() => _saving = true);
    try {
      // Push は JWT が生きているうちに解除する（PROD-4 と同順序）。
      await push.onLogout();
      await auth.signOut();
      await controller.refresh(); // Router が認証画面へ戻す
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'ログアウトに失敗しました。もう一度お試しください。';
        });
      }
    }
  }

  void _openLegal(LegalDoc doc) {
    // push で開く（戻り時にこの画面の State＝チェック状態が保持される）。
    context.push(RouteNames.legal, extra: doc);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(colorTokensProvider);
    final canSubmit = _agreed && !_saving;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Icon(Icons.assignment_turned_in_outlined,
                    size: 44, color: colors.primaryDark),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text('利用規約等への同意',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: colors.textMain)),
                ),
                const SizedBox(height: 12),
                Text(
                    'CLOSETTA のご利用には、利用規約およびプライバシーポリシーへの同意が必要です。'
                    '内容をご確認のうえ、同意にチェックしてください。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, height: 1.7, color: colors.textSubtle)),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _openLegal(LegalDoc.terms),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('利用規約を確認する'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed:
                      _saving ? null : () => _openLegal(LegalDoc.privacy),
                  icon: const Icon(Icons.privacy_tip_outlined),
                  label: const Text('プライバシーポリシーを確認する'),
                ),
                const SizedBox(height: 20),
                // 同意チェック（初期 false・保存中は操作不可）
                Semantics(
                  checked: _agreed,
                  child: CheckboxListTile(
                    value: _agreed,
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _agreed = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: colors.primary,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        '利用規約およびプライバシーポリシーを確認し、内容に同意します',
                        style:
                            TextStyle(fontSize: 13, color: colors.textMain)),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.warning)),
                  ),
                ],
                const SizedBox(height: 20),
                AppButton(
                  label: _error == null ? '同意して登録を完了' : '再試行する',
                  loading: _saving,
                  onPressed: canSubmit ? _submit : null,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _saving ? null : _declineAndExit,
                  child: const Text('同意せず終了'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
