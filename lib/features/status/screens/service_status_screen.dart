import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/service_status.dart';
import '../../../data/repositories/service_status_repository.dart';
import '../../../shared/widgets/app_card.dart';
import '../../item_form/widgets/item_form_parts.dart' show ClosettaScreenHeader;
import '../providers/service_status_providers.dart';

/// サービス状況（Phase OPS-4 §12.2）。
///
/// - 表示するのは公開 Snapshot だけ。内部 Key・管理者 ID は出さない
/// - 本文は plain text として表示する（HTML を描画しない・リンク化しない）
/// - 取得できないときは **「正常」と断定せず**「状況を取得できません」と出す
/// - 問い合わせ・FAQ への固定導線を置く
class ServiceStatusScreen extends ConsumerWidget {
  const ServiceStatusScreen({super.key});

  static const emptyKey = Key('serviceStatusEmpty');
  static const contactKey = Key('serviceStatusContact');
  static const faqKey = Key('serviceStatusFaq');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(serviceStatusProvider);

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'サービス状況',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  // 手動更新は必ず取り直す。
                  await ref
                      .read(serviceStatusRepositoryProvider)
                      .load(force: true);
                  ref.invalidate(serviceStatusProvider);
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.brand.screenPadding,
                    8,
                    DesignTokens.brand.screenPadding,
                    32,
                  ),
                  children: [
                    statusAsync.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (_, __) => const _UnavailableNotice(),
                      data: (result) => _StatusBody(result: result),
                    ),
                    const SizedBox(height: 16),
                    _SupportLinks(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailableNotice extends StatelessWidget {
  const _UnavailableNotice();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ServiceStatusScreen.emptyKey,
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '状況を取得できません',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '通信環境をご確認のうえ、しばらくしてからお試しください。\n'
            'アプリの他の機能は引き続きご利用いただけます。',
            style: TextStyle(
              fontSize: 13,
              height: 1.7,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBody extends StatelessWidget {
  const _StatusBody({required this.result});

  final ServiceStatusResult result;

  @override
  Widget build(BuildContext context) {
    final snapshot = result.snapshot;
    if (snapshot == null) return const _UnavailableNotice();

    final active = snapshot.activeIncidents;
    final scheduled = snapshot.scheduledIncidents;
    final resolved = snapshot.resolvedIncidents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _OverallCard(
          status: snapshot.overallStatus,
          generatedAt: snapshot.generatedAt,
          isFromCache: result.isFromCache,
        ),
        if (active.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _SectionTitle('現在発生している問題'),
          for (final incident in active) _IncidentCard(incident: incident),
        ],
        if (scheduled.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _SectionTitle('予定されているメンテナンス'),
          for (final incident in scheduled) _IncidentCard(incident: incident),
        ],
        const SizedBox(height: 16),
        const _SectionTitle('機能ごとの状況'),
        _ComponentsCard(components: snapshot.components),
        if (resolved.isNotEmpty) ...[
          const SizedBox(height: 16),
          const _SectionTitle('解決済み'),
          for (final incident in resolved) _IncidentCard(incident: incident),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: ClosettaBrand.textPrimary,
        ),
      ),
    );
  }
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({
    required this.status,
    required this.generatedAt,
    required this.isFromCache,
  });

  final ServiceOverallStatus status;
  final DateTime? generatedAt;
  final bool isFromCache;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                status.isNormal
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
                size: 20,
                color: status.isNormal
                    ? ClosettaBrand.textSecondary
                    : ClosettaBrand.primary,
              ),
              const SizedBox(width: 8),
              // 状態は色だけでなく必ず文字で示す。
              Text(
                status.label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            generatedAt == null
                ? '最終更新: 不明'
                : '最終更新: ${_formatDate(generatedAt!)}'
                    '${isFromCache ? '（保存済みの情報）' : ''}',
            style: const TextStyle(
              fontSize: 11,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _IncidentCard extends StatelessWidget {
  const _IncidentCard({required this.incident});

  final ServiceIncident incident;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${incident.severity.label}・${incident.status.label}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: ClosettaBrand.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              incident.title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.5,
                color: ClosettaBrand.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            // plain text として表示する（HTML を解釈しない）。
            Text(
              incident.summary,
              style: const TextStyle(
                fontSize: 13,
                height: 1.7,
                color: ClosettaBrand.textPrimary,
              ),
            ),
            if (incident.scheduledStartAt != null &&
                incident.scheduledEndAt != null) ...[
              const SizedBox(height: 6),
              Text(
                '予定: ${_formatDate(incident.scheduledStartAt!)} 〜 '
                '${_formatDate(incident.scheduledEndAt!)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
            ],
            if (incident.updates.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final update in incident.updates.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (update.status != null) update.status!.label,
                          if (update.createdAt != null)
                            _formatDate(update.createdAt!),
                        ].join('・'),
                        style: const TextStyle(
                          fontSize: 11,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        update.message,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.7,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ComponentsCard extends StatelessWidget {
  const _ComponentsCard({required this.components});

  final List<ServiceComponentStatus> components;

  @override
  Widget build(BuildContext context) {
    if (components.isEmpty) {
      return AppCard(
        padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
        child: const Text(
          '機能ごとの状況はありません。',
          style: TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary),
        ),
      );
    }
    return AppCard(
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        children: [
          for (final component in components)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    // 内部 Key は表示しない（表示名だけ）。
                    child: Text(
                      component.name,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    component.impact.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          component.impact == ComponentImpact.operational
                              ? FontWeight.w400
                              : FontWeight.w700,
                      color: component.impact == ComponentImpact.operational
                          ? ClosettaBrand.textSecondary
                          : ClosettaBrand.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SupportLinks extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '解決しない場合',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: ServiceStatusScreen.faqKey,
                onPressed: () => context.push(RouteNames.faq),
                icon: const Icon(Icons.help_outline, size: 18),
                label: const Text('よくある質問'),
              ),
              OutlinedButton.icon(
                key: ServiceStatusScreen.contactKey,
                onPressed: () => context.push(RouteNames.contact),
                icon: const Icon(Icons.mail_outline, size: 18),
                label: const Text('お問い合わせ'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatDate(DateTime date) {
  final local = date.toLocal();
  return '${local.year}/${local.month.toString().padLeft(2, '0')}/'
      '${local.day.toString().padLeft(2, '0')} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
