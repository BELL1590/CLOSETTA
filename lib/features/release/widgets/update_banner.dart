import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/store_links.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/release_policy.dart';
import '../providers/release_policy_providers.dart';

/// 任意更新（recommended）のバナー（Phase OPS-7 §12）。
///
/// - **閉じられる**。閉じた記録は Policy Version 単位で端末に残す
/// - **アプリ機能を止めない**（画面を覆わず、上部に 1 枚置くだけ）
/// - Store URL は **Platform 固定設定**（`StoreLinks`）から解決する。
///   Snapshot から URL を受け取らない。WebView は使わない
/// - 取得に失敗したときは何も表示しない（Home を壊さない）
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key, this.padding});

  final EdgeInsets? padding;

  static const bannerKey = Key('updateBanner');
  static const dismissKey = Key('updateBannerDismiss');
  static const openStoreKey = Key('updateBannerOpenStore');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stateAsync = ref.watch(releasePolicyProvider);

    return stateAsync.maybeWhen(
      data: (state) {
        final decision = state.decision;
        // required は専用画面で扱う。ここでは recommended だけを出す。
        if (decision.kind != UpdatePromptKind.recommended) {
          return const SizedBox.shrink();
        }
        final policy = decision.policy;
        if (policy == null) return const SizedBox.shrink();
        return _BannerBody(
          policy: policy,
          platform: state.installed.platform,
          padding: padding,
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

class _BannerBody extends ConsumerWidget {
  const _BannerBody({
    required this.policy,
    required this.platform,
    this.padding,
  });

  final UpdatePolicy policy;
  final AppPlatform? platform;
  final EdgeInsets? padding;

  Future<void> _openStore(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    for (final candidate in StoreLinks.candidatesFor(platform)) {
      final uri = Uri.tryParse(candidate);
      if (uri == null) continue;
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
      if (opened) break;
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('ストアを開けませんでした。ストアアプリから CLOSETTA を検索してください。'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeConfigured = StoreLinks.isConfiguredFor(platform);

    return Padding(
      key: UpdateBanner.bannerKey,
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
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.system_update,
                size: 18, color: ClosettaBrand.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 色だけで意味を示さず、必ず文字でも示す。
                  const Text(
                    'アップデートのお知らせ',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    policy.title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // plain text として表示する（HTML を描画しない）。
                  Text(
                    policy.message,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                  if (storeConfigured) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      key: UpdateBanner.openStoreKey,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _openStore(context),
                      child: const Text('ストアで更新する'),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              key: UpdateBanner.dismissKey,
              icon: const Icon(Icons.close, size: 18),
              color: ClosettaBrand.textSecondary,
              tooltip: '閉じる',
              onPressed: () async {
                await ref.read(releasePolicyRepositoryProvider).dismiss(policy);
                ref.invalidate(releasePolicyProvider);
              },
            ),
          ],
        ),
      ),
    );
  }
}
