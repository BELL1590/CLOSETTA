import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../legal_content.dart';

/// 同意画面（Phase PROD-5.1）。
///
/// 未同意、または規約バージョン更新で再同意が必要なときに、ホームへ進む前に表示する。
/// 認証方式（メールOTP / Google / Apple）に依らず AuthController が判定するため、
/// 既存ユーザー・セッション復元でも同じ導線を通る。
///
/// - 利用規約 / プライバシーポリシーへのリンクを設置
/// - 明示的な同意ボタンを押した時だけ保存する
/// - 保存が成功してから通常画面へ進む（失敗時は再試行可能・自動再試行しない）
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _saving = false;
  String? _error;

  Future<void> _agree() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    // await 前に退避（成功後は Router 遷移でこの画面が dispose されうる）。
    final controller = ref.read(authControllerProvider.notifier);
    try {
      final ok = await controller.submitConsent();
      if (!ok && mounted) {
        // 一時的な保存失敗。ボタンで再試行できるようにする（無限ループしない）。
        setState(() => _error =
            '同意を保存できませんでした。通信状態を確認して、もう一度お試しください。');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            '同意を保存できませんでした。通信状態を確認して、もう一度お試しください。');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openLegal(LegalDoc doc) {
    context.push(RouteNames.legal, extra: doc);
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
                const SizedBox(height: 8),
                const Icon(Icons.assignment_turned_in_outlined,
                    size: 44, color: AppColors.primaryDark),
                const SizedBox(height: 16),
                const Text('利用規約への同意のお願い',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                const Text(
                    'CLOSETTA をご利用いただくには、利用規約とプライバシーポリシーへの同意が必要です。'
                    '内容が更新された場合にも、あらためて同意をお願いしています。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, height: 1.7, color: AppColors.textSub)),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () => _openLegal(LegalDoc.terms),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('利用規約を読む'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _openLegal(LegalDoc.privacy),
                  icon: const Icon(Icons.privacy_tip_outlined),
                  label: const Text('プライバシーポリシーを読む'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.warning)),
                  ),
                ],
                const SizedBox(height: 28),
                AppButton(
                  label: '同意して続ける',
                  loading: _saving,
                  onPressed: _saving ? null : _agree,
                ),
                const SizedBox(height: 12),
                // 同意しない場合はログアウト（アプリを使わない選択肢を残す）。
                TextButton(
                  onPressed: _saving ? null : _signOut,
                  child: const Text('同意しない（ログアウト）'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    final auth = ref.read(authRepositoryProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final push = ref.read(pushControllerProvider);
    await push.onLogout();
    await auth.signOut();
    await controller.refresh();
  }
}
