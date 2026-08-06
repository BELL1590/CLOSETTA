import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/store_links.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/release_policy.dart';
import '../../../features/legal/legal_content.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../providers/release_policy_providers.dart';

/// 必須更新の案内（Phase OPS-7 §13）。
///
/// 守ること:
/// - **必須更新中も** サービス状況 / FAQ / お問い合わせ / 利用規約 /
///   プライバシーポリシー / 特商法 / アカウント削除案内 を開ける
/// - コア機能（クローゼット・AI・記録）は更新完了まで使わせないが、
///   **クラッシュや無限 Redirect にしない**
/// - Store URL は **Platform 固定設定**（`StoreLinks`）から解決する。
///   DB / Snapshot から受け取らない。WebView は使わない
/// - URL 未設定・起動失敗でも強制ロックせず、FAQ / 問い合わせを残す
class RequiredUpdateScreen extends ConsumerStatefulWidget {
  const RequiredUpdateScreen({super.key});

  static const storeButtonKey = Key('requiredUpdateStore');
  static const storeUnavailableKey = Key('requiredUpdateStoreUnavailable');
  static const supportSectionKey = Key('requiredUpdateSupport');

  @override
  ConsumerState<RequiredUpdateScreen> createState() =>
      _RequiredUpdateScreenState();
}

class _RequiredUpdateScreenState extends ConsumerState<RequiredUpdateScreen> {
  bool _launching = false;
  bool _launchFailed = false;

  Future<void> _openStore(AppPlatform? platform) async {
    if (_launching) return;
    setState(() {
      _launching = true;
      _launchFailed = false;
    });
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      // 固定設定の候補を順に試す（market → web）。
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
    } finally {
      if (mounted) {
        setState(() {
          _launching = false;
          _launchFailed = !opened;
        });
      }
    }
    if (!opened && mounted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('ストアを開けませんでした。ストアアプリから CLOSETTA を検索して更新してください。'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final policyAsync = ref.watch(releasePolicyProvider);
    final policy = policyAsync.valueOrNull?.decision.policy;
    final platform = policyAsync.valueOrNull?.installed.platform;
    final installed = policyAsync.valueOrNull?.installed;
    final storeConfigured = StoreLinks.isConfiguredFor(platform);

    return PopScope(
      // 更新するまでコア機能へは戻さない。ただしサポート導線は開ける。
      canPop: false,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              DesignTokens.brand.screenPadding,
              32,
              DesignTokens.brand.screenPadding,
              32,
            ),
            children: [
              const Icon(Icons.system_update,
                  size: 48, color: ClosettaBrand.primary),
              const SizedBox(height: 16),
              Text(
                policy?.title ?? 'アプリの更新が必要です',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                policy?.message ?? '最新版へ更新すると、引き続きご利用いただけます。',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              if (installed != null && installed.versionName.isNotEmpty)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'お使いのバージョン',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'v${installed.versionName}'
                        '${installed.buildNumber != null ? ' (${installed.buildNumber})' : ''}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              if (storeConfigured)
                ClosettaPrimaryButton(
                  key: RequiredUpdateScreen.storeButtonKey,
                  label: 'ストアで更新する',
                  icon: Icons.open_in_new,
                  loading: _launching,
                  onPressed: () => _openStore(platform),
                )
              else
                const _StoreUnavailableNotice(
                    key: RequiredUpdateScreen.storeUnavailableKey),
              if (_launchFailed) ...[
                const SizedBox(height: 12),
                const Text(
                  'ストアを開けませんでした。ストアアプリから CLOSETTA を検索して更新してください。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: ClosettaBrand.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 32),
              const _SupportLinks(key: RequiredUpdateScreen.supportSectionKey),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreUnavailableNotice extends StatelessWidget {
  const _StoreUnavailableNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ストアへのリンクを準備中です',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'お使いのストアアプリから CLOSETTA を検索して更新してください。'
            'お困りのときは、下のお問い合わせからご連絡ください。',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// **必須更新中でも開ける導線**（指示書 §13）。
class _SupportLinks extends StatelessWidget {
  const _SupportLinks({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '更新前でもご利用いただけます',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ClosettaBrand.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        ClosettaSecondaryButton(
          label: 'サービス状況',
          icon: Icons.monitor_heart_outlined,
          onPressed: () => context.push(RouteNames.serviceStatus),
        ),
        const SizedBox(height: 8),
        ClosettaSecondaryButton(
          label: 'よくある質問',
          icon: Icons.help_outline,
          onPressed: () => context.push(RouteNames.faq),
        ),
        const SizedBox(height: 8),
        ClosettaSecondaryButton(
          label: 'お問い合わせ',
          icon: Icons.mail_outline,
          onPressed: () => context.push(RouteNames.contact),
        ),
        const SizedBox(height: 8),
        ClosettaSecondaryButton(
          label: '利用規約',
          icon: Icons.description_outlined,
          onPressed: () =>
              context.push(RouteNames.legal, extra: LegalDoc.terms),
        ),
        const SizedBox(height: 8),
        ClosettaSecondaryButton(
          label: 'プライバシーポリシー',
          icon: Icons.privacy_tip_outlined,
          onPressed: () =>
              context.push(RouteNames.legal, extra: LegalDoc.privacy),
        ),
        const SizedBox(height: 8),
        ClosettaSecondaryButton(
          label: '特定商取引法に基づく表記',
          icon: Icons.gavel_outlined,
          onPressed: () =>
              context.push(RouteNames.legal, extra: LegalDoc.tokushoho),
        ),
        const SizedBox(height: 16),
        const Text(
          'アカウントの削除をご希望の場合は、お問い合わせからご連絡ください。',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: ClosettaBrand.textSecondary,
          ),
        ),
      ],
    );
  }
}
