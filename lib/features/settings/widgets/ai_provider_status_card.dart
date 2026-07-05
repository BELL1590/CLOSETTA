import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../models/ai_provider_status.dart';

/// AIプロバイダー状態の表示カード（Phase 5.31.3・管理者向け）。
/// APIキーの実値は表示しない（設定済み/未設定のみ）。
class AiProviderStatusCard extends StatelessWidget {
  final AiProviderStatus status;
  const AiProviderStatusCard({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final s = status;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('AIプロバイダー状態'),
          _row('Provider', s.provider.isEmpty ? '-' : s.provider),
          _row('Mode', s.mode == 'gemini' ? 'Gemini' : 'Mock'),
          _row('API Key', s.apiKeyConfigured ? '設定済み' : '未設定'),
          _row('Model', s.model.isEmpty ? '-' : s.model),
          _row('API Version', s.apiVersion.isEmpty ? '-' : s.apiVersion),
          _row('Model Check', s.modelFound ? 'OK' : 'NG',
              ok: s.modelFound),
          _row('Generate', s.supportsGenerateContent ? 'OK' : 'NG',
              ok: s.supportsGenerateContent),
          _row(
            'Smoke Test',
            s.smokeTestOk == null ? '未実行' : (s.smokeTestOk! ? '成功' : '失敗'),
            ok: s.smokeTestOk,
          ),
          if (s.checkedAt.isNotEmpty) _row('Last Checked', s.checkedAt),
          if (s.reason != null && s.reason!.isNotEmpty)
            _row('Reason', s.reason!, ok: false),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                s.status == 'available'
                    ? Icons.check_circle_outline
                    : (s.status == 'not_configured'
                        ? Icons.info_outline
                        : Icons.error_outline),
                size: 18,
                color: s.status == 'available'
                    ? AppColors.success
                    : (s.status == 'not_configured'
                        ? AppColors.textSub
                        : AppColors.warning),
              ),
              const SizedBox(width: 6),
              Text(
                s.status == 'available'
                    ? '利用可能'
                    : (s.status == 'not_configured'
                        ? '未設定（モック動作）'
                        : '利用不可'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool? ok}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textSub)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ok == null
                    ? AppColors.textMain
                    : (ok ? AppColors.success : AppColors.warning),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
