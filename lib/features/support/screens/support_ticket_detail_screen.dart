import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/support_ticket.dart';
import '../../../data/repositories/support_ticket_repository.dart';
import '../../../domain/services/push/installation_id_store.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart'
    show ClosettaDangerButton, ClosettaScreenHeader;
import '../providers/support_providers.dart';

/// 問い合わせ詳細（Phase OPS-3 §13.6）。
///
/// 表示するのは会話・状態・返信・クローズ・FAQ への導線だけ。
/// **内部メモ・担当者・優先度・メールアドレスは表示しない**（サーバーも返さない）。
/// 本文は plain text として表示する（HTML を描画しない）。
class SupportTicketDetailScreen extends ConsumerStatefulWidget {
  const SupportTicketDetailScreen({super.key, required this.publicId});

  final String publicId;

  static const replyFieldKey = Key('supportTicketReplyField');
  static const replyButtonKey = Key('supportTicketReplyButton');
  static const closeButtonKey = Key('supportTicketCloseButton');
  static const faqButtonKey = Key('supportTicketFaqButton');

  @override
  ConsumerState<SupportTicketDetailScreen> createState() =>
      _SupportTicketDetailScreenState();
}

class _SupportTicketDetailScreenState
    extends ConsumerState<SupportTicketDetailScreen> {
  final _replyController = TextEditingController();
  bool _sending = false;
  bool _closing = false;
  String? _message;

  /// 既読化済みの Message ID（同じ内容で何度も送らないための目印）。
  String? _markedReadMessageId;

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  /// 既読化（Phase OPS-3.1 §9）。
  ///
  /// **Thread の取得と表示に成功した後にだけ**呼ぶ。
  /// 失敗しても閲覧を妨げない（画面には出さない）。
  Future<void> _markReadAfterDisplay(SupportTicketThread thread) async {
    final latestId = thread.latestMessageId;
    if (latestId == null) return;
    if (_markedReadMessageId == latestId) return;
    _markedReadMessageId = latestId;
    if (thread.unreadCount <= 0) return;

    final installationId = await const InstallationIdStore().getOrCreate();
    final ok = await ref.read(supportTicketRepositoryProvider).markRead(
          publicId: thread.publicId,
          lastReadMessageId: latestId,
          installationId: installationId,
        );
    if (!ok || !mounted) return;
    ref.invalidate(myTicketsProvider);
    ref.invalidate(supportUnreadSummaryProvider);
  }

  Future<void> _send() async {
    if (_sending) return;
    final body = _replyController.text.trim();
    if (body.isEmpty) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      final ok = await ref
          .read(supportTicketRepositoryProvider)
          .postMessage(publicId: widget.publicId, message: body);
      if (!mounted) return;
      if (ok) {
        // 成功したときだけ入力を空にする（失敗時は本文を保持）。
        _replyController.clear();
        _markedReadMessageId = null;
        ref.invalidate(ticketThreadProvider(widget.publicId));
        ref.invalidate(myTicketsProvider);
        ref.invalidate(supportUnreadSummaryProvider);
        setState(() => _message = '送信しました。');
      } else {
        setState(() => _message = '送信できませんでした。時間をおいてお試しください。');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _close() async {
    if (_closing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('お問い合わせを閉じますか？'),
        content: const Text('解決した場合は閉じてください。'
            '閉じたあとでも、返信すると再開できます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _closing = true;
      _message = null;
    });
    try {
      final ok = await ref
          .read(supportTicketRepositoryProvider)
          .close(widget.publicId);
      if (!mounted) return;
      if (ok) {
        ref.invalidate(ticketThreadProvider(widget.publicId));
        ref.invalidate(myTicketsProvider);
        setState(() => _message = 'お問い合わせを閉じました。');
      } else {
        setState(() => _message = '処理できませんでした。時間をおいてお試しください。');
      }
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final threadAsync = ref.watch(ticketThreadProvider(widget.publicId));

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'お問い合わせ',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: threadAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => _ErrorBody(publicId: widget.publicId),
                data: (thread) {
                  if (thread == null) {
                    return _ErrorBody(publicId: widget.publicId);
                  }
                  // 描画が確定してから既読化する（開く前に既読にしない）。
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _markReadAfterDisplay(thread);
                  });
                  return _ThreadBody(
                    thread: thread,
                    replyController: _replyController,
                    sending: _sending,
                    closing: _closing,
                    message: _message,
                    onSend: _send,
                    onClose: _close,
                    onChanged: () => setState(() {}),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.publicId});

  final String publicId;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(DesignTokens.brand.screenPadding),
      children: [
        AppCard(
          padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '受付番号 $publicId のお問い合わせを表示できませんでした。',
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.7,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'この端末以外から送ったお問い合わせは表示できません。'
                'お手数ですが、メールでのお問い合わせをご利用ください。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.7,
                  color: ClosettaBrand.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => context.push(RouteNames.contact),
                icon: const Icon(Icons.mail_outline, size: 18),
                label: const Text('お問い合わせ'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ThreadBody extends StatelessWidget {
  const _ThreadBody({
    required this.thread,
    required this.replyController,
    required this.sending,
    required this.closing,
    required this.message,
    required this.onSend,
    required this.onClose,
    required this.onChanged,
  });

  final SupportTicketThread thread;
  final TextEditingController replyController;
  final bool sending;
  final bool closing;
  final String? message;
  final VoidCallback onSend;
  final VoidCallback onClose;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final canReply = thread.status.canReply;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.brand.screenPadding,
        8,
        DesignTokens.brand.screenPadding,
        32,
      ),
      children: [
        Row(
          children: [
            Text(
              thread.publicId,
              style: const TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: ClosettaBrand.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: ClosettaBrand.secondarySurface,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                thread.status.label,
                style: const TextStyle(
                  fontSize: 11,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          thread.subject,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: 1.5,
            color: ClosettaBrand.textPrimary,
          ),
        ),
        const SizedBox(height: 16),
        for (final msg in thread.messages)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    msg.isFromUser ? 'あなた' : 'CLOSETTA サポート',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: msg.isFromUser
                          ? ClosettaBrand.textSecondary
                          : ClosettaBrand.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // plain text として表示する（HTML・Markdown を解釈しない）。
                  Text(
                    msg.body,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: ClosettaBrand.textPrimary,
                    ),
                  ),
                  if (msg.createdAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _formatDate(msg.createdAt!),
                      style: const TextStyle(
                        fontSize: 11,
                        color: ClosettaBrand.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message!,
            style: const TextStyle(
              fontSize: 13,
              color: ClosettaBrand.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (canReply) ...[
          const Text(
            '返信する',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: SupportTicketDetailScreen.replyFieldKey,
            controller: replyController,
            maxLines: 5,
            maxLength: SupportTicketRepository.maxBodyLength,
            decoration: const InputDecoration(
              hintText: '追加のご質問や状況をお書きください。',
              counterText: '',
            ),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 8),
          ClosettaPrimaryButton(
            key: SupportTicketDetailScreen.replyButtonKey,
            label: sending ? '送信しています…' : '送信する',
            icon: Icons.send_outlined,
            onPressed:
                sending || replyController.text.trim().isEmpty ? null : onSend,
          ),
          const SizedBox(height: 12),
          ClosettaDangerButton(
            key: SupportTicketDetailScreen.closeButtonKey,
            label: closing ? '処理しています…' : 'このお問い合わせを閉じる',
            onPressed: closing ? null : onClose,
          ),
        ] else
          AppCard(
            padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
            child: const Text(
              'このお問い合わせは閉じられています。'
              '再度ご相談がある場合は、新しくお問い合わせください。',
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                color: ClosettaBrand.textSecondary,
              ),
            ),
          ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          key: SupportTicketDetailScreen.faqButtonKey,
          onPressed: () => context.push(RouteNames.faq),
          icon: const Icon(Icons.help_outline, size: 18),
          label: const Text('よくある質問を見る'),
        ),
      ],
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
