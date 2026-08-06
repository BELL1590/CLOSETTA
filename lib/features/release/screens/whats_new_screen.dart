import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/release_policy.dart';
import '../../../data/repositories/release_policy_repository.dart';
import '../../../shared/widgets/app_card.dart';
import '../../item_form/widgets/item_form_parts.dart' show ClosettaScreenHeader;
import '../providers/release_policy_providers.dart';

/// 新機能・更新履歴（Phase OPS-7 §14）。
///
/// - 表示するのは公開 Snapshot だけ。Internal Summary / Checklist /
///   管理者 ID / Commit / Store Reference はサーバーが返さない
/// - 本文は plain text として表示する（HTML を描画しない・リンク化しない）
/// - Remote 取得に失敗しても起動を妨げない（「取得できません」と出すだけ）
class WhatsNewScreen extends ConsumerWidget {
  const WhatsNewScreen({super.key});

  static const emptyKey = Key('whatsNewEmpty');
  static const currentVersionKey = Key('whatsNewCurrentVersion');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stateAsync = ref.watch(releasePolicyProvider);

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: '新機能・更新履歴',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  8,
                  DesignTokens.brand.screenPadding,
                  32,
                ),
                children: [
                  stateAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (_, __) => const _UnavailableNotice(),
                    data: (state) => _Body(state: state),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.state});

  final ReleasePolicyState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = state.installed;
    final releases = state.recentReleases;

    // 表示したら「見た」ことを記録する（次回は自動案内しない）。
    final latest = state.latestRelease;
    if (latest != null) {
      Future.microtask(() => ref
          .read(releasePolicyRepositoryProvider)
          .markReleaseSeen(latest.buildNumber));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          key: WhatsNewScreen.currentVersionKey,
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
                installed.versionName.isEmpty
                    ? 'バージョンを取得できませんでした'
                    : 'v${installed.versionName}'
                        '${installed.buildNumber != null ? ' (${installed.buildNumber})' : ''}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (releases.isEmpty)
          const _UnavailableNotice(key: WhatsNewScreen.emptyKey)
        else
          ...releases.map((release) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ReleaseCard(release: release),
              )),
      ],
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.release});

  final PublicRelease release;

  @override
  Widget build(BuildContext context) {
    final releasedAt = release.releasedAt?.toLocal();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'v${release.versionName}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                release.platform == AppPlatform.android ? 'Android' : 'iOS',
                style: const TextStyle(
                  fontSize: 11,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
              const Spacer(),
              if (releasedAt != null)
                Text(
                  '${releasedAt.year}/${releasedAt.month}/${releasedAt.day}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: ClosettaBrand.textSecondary,
                  ),
                ),
            ],
          ),
          if (release.releaseNotes != null) ...[
            const SizedBox(height: 8),
            // plain text として表示する（HTML を描画しない・リンク化しない）。
            Text(
              release.releaseNotes!,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                color: ClosettaBrand.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UnavailableNotice extends StatelessWidget {
  const _UnavailableNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '更新履歴を取得できませんでした',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '通信状況を確認して、しばらくしてからもう一度お試しください。'
            'アプリは通常どおりご利用いただけます。',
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
