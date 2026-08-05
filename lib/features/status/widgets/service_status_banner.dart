import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/service_status.dart';
import '../providers/service_status_providers.dart';

/// アプリ内の障害告知バナー（Phase OPS-4 §12.3 / §12.4）。
///
/// - 表示対象は「公開 / バナー有効 / 未解決」のものだけ
/// - 重大度は **色だけでなく必ず文字**でも示す
/// - 遷移先は固定 Route のみ（サービス状況 / FAQ / お問い合わせ）。
///   **外部 URL・任意 Route は扱わない**
/// - `bannerDismissible = false` でも **アプリの操作は妨げない**
///   （画面を覆わず、上部に 1 枚置くだけ）
/// - 取得に失敗したときは何も表示しない（Home を壊さない）
class ServiceStatusBanner extends ConsumerWidget {
  const ServiceStatusBanner({super.key, this.padding});

  /// 置き場所に合わせた外側余白。既定は画面の左右余白。
  final EdgeInsets? padding;

  static const bannerKey = Key('serviceStatusBanner');
  static const dismissKey = Key('serviceStatusBannerDismiss');
  static const detailKey = Key('serviceStatusBannerDetail');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bannerAsync = ref.watch(serviceBannerProvider);

    // 読み込み中・失敗時は何も出さない（Home の表示を妨げない）。
    return bannerAsync.maybeWhen(
      data: (incident) {
        if (incident == null) return const SizedBox.shrink();
        return _BannerBody(incident: incident, padding: padding);
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

class _BannerBody extends ConsumerWidget {
  const _BannerBody({required this.incident, this.padding});

  final ServiceIncident incident;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final severe = incident.severity.isSevere;
    final background =
        severe ? ClosettaBrand.primarySoft : ClosettaBrand.secondarySurface;

    return Padding(
      key: ServiceStatusBanner.bannerKey,
      padding: padding ??
          EdgeInsets.fromLTRB(
            DesignTokens.brand.screenPadding,
            8,
            DesignTokens.brand.screenPadding,
            0,
          ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
          border: Border.all(color: ClosettaBrand.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  severe ? Icons.error_outline : Icons.info_outline,
                  size: 18,
                  color: severe
                      ? ClosettaBrand.primary
                      : ClosettaBrand.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 重大度は色だけでなく文字でも示す。
                      Text(
                        '${incident.severity.label}・${incident.status.label}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        incident.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        incident.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.6,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (incident.bannerDismissible)
                  IconButton(
                    key: ServiceStatusBanner.dismissKey,
                    onPressed: () async {
                      await ref
                          .read(serviceStatusRepositoryProvider)
                          .dismissBanner(incident);
                      ref.invalidate(serviceBannerProvider);
                    },
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: '閉じる',
                    visualDensity: VisualDensity.compact,
                    color: ClosettaBrand.textSecondary,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: ServiceStatusBanner.detailKey,
                onPressed: () => context.push(RouteNames.serviceStatus),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('詳細を見る'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
