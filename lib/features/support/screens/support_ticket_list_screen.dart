import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/support_ticket.dart';
import '../../../shared/widgets/app_card.dart';
import '../../item_form/widgets/item_form_parts.dart' show ClosettaScreenHeader;
import '../providers/support_providers.dart';

/// 自分の問い合わせ一覧（Phase OPS-3 §13.4 / §13.5）。
///
/// 認証済みは本人分、未認証は「この端末で作成した分」だけを表示する。
/// 取得に失敗しても、問い合わせ導線は必ず残す。
class SupportTicketListScreen extends ConsumerWidget {
  const SupportTicketListScreen({super.key});

  static const emptyKey = Key('supportTicketListEmpty');
  static const contactKey = Key('supportTicketListContact');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticketsAsync = ref.watch(myTicketsProvider);

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'お問い合わせ履歴',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(myTicketsProvider);
                  ref.invalidate(supportUnreadSummaryProvider);
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.brand.screenPadding,
                    8,
                    DesignTokens.brand.screenPadding,
                    32,
                  ),
                  children: [
                    ticketsAsync.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (_, __) => const _EmptyNotice(
                        message: '履歴を読み込めませんでした。\n'
                            'お手数ですが、お問い合わせからご連絡ください。',
                      ),
                      data: (tickets) {
                        if (tickets.isEmpty) {
                          return const _EmptyNotice(
                            key: SupportTicketListScreen.emptyKey,
                            message: 'お問い合わせの履歴はありません。',
                          );
                        }
                        return Column(
                          children: [
                            for (final ticket in tickets)
                              _TicketTile(
                                ticket: ticket,
                                onTap: () => context.push(
                                  RouteNames.supportTicketDetail,
                                  extra: ticket.publicId,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    AppCard(
                      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'この端末以外からは表示できません',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: ClosettaBrand.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'ログインせずに送ったお問い合わせは、送信した端末でのみ'
                            '確認できます。機種変更やアプリの再インストールを行うと'
                            '表示できなくなります。',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.7,
                              color: ClosettaBrand.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              key: SupportTicketListScreen.contactKey,
                              onPressed: () => context.push(RouteNames.contact),
                              icon: const Icon(Icons.mail_outline, size: 18),
                              label: const Text('お問い合わせ'),
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _EmptyNotice extends StatelessWidget {
  const _EmptyNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        message,
        style: const TextStyle(
          fontSize: 14,
          height: 1.7,
          color: ClosettaBrand.textSecondary,
        ),
      ),
    );
  }
}

class _TicketTile extends StatelessWidget {
  const _TicketTile({required this.ticket, required this.onTap});

  final SupportTicketSummary ticket;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            ticket.publicId,
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: ClosettaBrand.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          // 状態は色だけでなく必ず文字で示す。
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: ClosettaBrand.secondarySurface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              ticket.status.label,
                              style: const TextStyle(
                                fontSize: 11,
                                color: ClosettaBrand.textPrimary,
                              ),
                            ),
                          ),
                          if (ticket.unread) ...[
                            const SizedBox(width: 6),
                            // 色だけに頼らず、件数を文字でも示す。
                            Container(
                              constraints: const BoxConstraints(minWidth: 18),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: ClosettaBrand.primary,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                ticket.unreadCount > 0
                                    ? (ticket.unreadCount > 99
                                        ? '新着99+'
                                        : '新着${ticket.unreadCount}')
                                    : '新着',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ticket.subject,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      if (ticket.lastMessageAt != null)
                        Text(
                          _formatDate(ticket.lastMessageAt!),
                          style: const TextStyle(
                            fontSize: 11,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    size: 20, color: ClosettaBrand.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.year}/${local.month.toString().padLeft(2, '0')}/'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}
