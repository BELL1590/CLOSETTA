import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/router/route_names.dart';
import '../../../shared/widgets/app_button.dart';
import '../../admin/providers/admin_providers.dart';
import '../models/ai_provider_status.dart';
import '../widgets/ai_provider_status_card.dart';
import '../../../core/theme/color_tokens.dart';

/// AIプロバイダー状態画面（Phase 5.31.3・管理者のみ）。
/// [状態を確認] は Models API チェックのみ。[疎通テストを実行] のときだけ
/// 軽量 generateContent を実行する（コスト・レート制限対策）。
class AiProviderAdminScreen extends ConsumerStatefulWidget {
  const AiProviderAdminScreen({super.key});

  @override
  ConsumerState<AiProviderAdminScreen> createState() =>
      _AiProviderAdminScreenState();
}

class _AiProviderAdminScreenState extends ConsumerState<AiProviderAdminScreen> {
  bool _loading = false;
  AiProviderStatus? _status;
  String? _error;

  Future<void> _check({required bool runSmokeTest}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    // await 前に repository を退避（Phase 5.27）
    final repo = ref.read(aiProviderRepositoryProvider);
    try {
      final status = await repo.checkStatus(runSmokeTest: runSmokeTest);
      if (!mounted) return;
      setState(() => _status = status);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = humanizeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 配色は固定（実行時のテーマ分岐なし・UI-9 §17）。
    const colors = ColorTokens.brand;
    final isAdmin = ref.watch(adminStatusProvider);

    // 一般ユーザーには出さない（本防御は Edge Function の 403）
    if (isAdmin.valueOrNull != true) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(title: const Text('AIプロバイダー状態')),
        body: Center(
          child: isAdmin.isLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('権限がありません'),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => context.go(RouteNames.settings),
                      child: const Text('設定へ戻る'),
                    ),
                  ],
                ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('AIプロバイダー状態')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status == null && !_loading && _error == null)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('「状態を確認」で現在の Gemini 設定'
                  '（APIキー・モデル・generateContent対応）を確認できます。\n'
                  'APIキーの実値は表示されません。'),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_status != null && !_loading)
            AiProviderStatusCard(status: _status!),
          const SizedBox(height: 20),
          AppButton(
            label: '状態を確認',
            icon: Icons.refresh,
            loading: _loading,
            onPressed: () => _check(runSmokeTest: false),
          ),
          const SizedBox(height: 10),
          AppOutlinedButton(
            label: '疎通テストを実行',
            icon: Icons.network_check,
            loading: _loading,
            onPressed: () => _check(runSmokeTest: true),
          ),
          const SizedBox(height: 8),
          const Text(
            '疎通テストは実際に軽量な generateContent を1回呼びます'
            '（押したときだけ実行）。',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
