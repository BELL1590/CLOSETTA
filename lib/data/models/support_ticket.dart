import 'package:flutter/foundation.dart';

/// アプリ内問い合わせのモデル（Phase OPS-3）。
///
/// アプリは Edge Function だけを使い、チケット管理テーブルへは直接触らない。
/// 内部メモ・担当者・優先度・メール全文はアプリへ届かない（サーバーが返さない）。

/// 問い合わせカテゴリ（サーバーの allowlist と一致させる）。
enum TicketCategory {
  accountAuth('account_auth', 'アカウント・ログイン'),
  itemRegistration('item_registration', 'アイテム登録'),
  aiFeatures('ai_features', 'AI機能'),
  notifications('notifications', '通知'),
  premiumBilling('premium_billing', 'Premium・課金'),
  bug('bug', '不具合'),
  privacyDeletion('privacy_deletion', 'プライバシー・退会'),
  feedback('feedback', 'ご要望'),
  other('other', 'その他');

  const TicketCategory(this.key, this.label);

  final String key;
  final String label;

  static TicketCategory? fromKey(String? key) {
    for (final value in TicketCategory.values) {
      if (value.key == key) return value;
    }
    return null;
  }
}

/// 利用者に見せる状態。内部の細かい状態はそのまま出さず、平易な日本語にする。
enum TicketStatus {
  newTicket('new', '受付済み'),
  open('open', '対応中'),
  waitingForUser('waiting_for_user', '返信をお待ちしています'),
  waitingForSupport('waiting_for_support', '確認中'),
  resolved('resolved', '解決済み'),
  closed('closed', 'クローズ'),
  spam('spam', 'クローズ');

  const TicketStatus(this.key, this.label);

  final String key;
  final String label;

  static TicketStatus fromKey(String? key) {
    for (final value in TicketStatus.values) {
      if (value.key == key) return value;
    }
    return TicketStatus.open;
  }

  /// 返信できる状態か（closed / spam は返信不可）。
  bool get canReply => this != TicketStatus.closed && this != TicketStatus.spam;
}

@immutable
class SupportTicketSummary {
  const SupportTicketSummary({
    required this.publicId,
    required this.subject,
    required this.status,
    required this.category,
    required this.unread,
    required this.unreadCount,
    required this.lastMessageAt,
    required this.createdAt,
  });

  final String publicId;
  final String subject;
  final TicketStatus status;
  final TicketCategory? category;
  final bool unread;

  /// 運営からの未読返信数（Phase OPS-3.1）。内部メモは含まれない。
  final int unreadCount;

  final DateTime? lastMessageAt;
  final DateTime? createdAt;

  static SupportTicketSummary? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final publicId = raw['publicId'];
    final subject = raw['subject'];
    if (publicId is! String || publicId.isEmpty) return null;
    if (subject is! String) return null;
    final rawUnread = raw['unreadCount'];
    final unreadCount =
        rawUnread is num && rawUnread > 0 ? rawUnread.toInt() : 0;
    return SupportTicketSummary(
      publicId: publicId,
      subject: subject,
      status: TicketStatus.fromKey(raw['status'] as String?),
      category: TicketCategory.fromKey(raw['category'] as String?),
      unread: raw['unread'] == true || unreadCount > 0,
      unreadCount: unreadCount,
      lastMessageAt: DateTime.tryParse('${raw['lastMessageAt']}'),
      createdAt: DateTime.tryParse('${raw['createdAt']}'),
    );
  }
}

/// 会話の 1 件。本文は plain text として扱う（Markdown / HTML を解釈しない）。
@immutable
class SupportTicketMessage {
  const SupportTicketMessage({
    required this.id,
    required this.senderType,
    required this.body,
    required this.createdAt,
  });

  final String id;

  /// `user` / `admin` / `system`
  final String senderType;
  final String body;
  final DateTime? createdAt;

  bool get isFromUser => senderType == 'user';

  static SupportTicketMessage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final body = raw['body'];
    final senderType = raw['senderType'];
    if (id is! String || id.isEmpty) return null;
    if (body is! String || body.isEmpty) return null;
    if (senderType is! String) return null;
    if (!const {'user', 'admin', 'system'}.contains(senderType)) return null;
    return SupportTicketMessage(
      id: id,
      senderType: senderType,
      body: body,
      createdAt: DateTime.tryParse('${raw['createdAt']}'),
    );
  }
}

@immutable
class SupportTicketThread {
  const SupportTicketThread({
    required this.publicId,
    required this.subject,
    required this.status,
    required this.category,
    required this.messages,
    required this.unreadCount,
    required this.latestMessageId,
    required this.createdAt,
    required this.lastMessageAt,
  });

  final String publicId;
  final String subject;
  final TicketStatus status;
  final TicketCategory? category;
  final List<SupportTicketMessage> messages;

  /// 運営からの未読返信数（Phase OPS-3.1）。
  final int unreadCount;

  /// 既読化の基準にする最新 Message の ID。
  /// **表示に成功した後にだけ**既読化へ渡す。
  final String? latestMessageId;

  final DateTime? createdAt;
  final DateTime? lastMessageAt;

  static SupportTicketThread? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final publicId = raw['publicId'];
    final subject = raw['subject'];
    if (publicId is! String || publicId.isEmpty) return null;
    if (subject is! String) return null;

    final rawMessages = raw['messages'];
    final messages = <SupportTicketMessage>[];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        final message = SupportTicketMessage.tryParse(item);
        if (message != null) messages.add(message);
      }
    }

    final rawUnread = raw['unreadCount'];
    final latestId = raw['latestMessageId'];
    return SupportTicketThread(
      publicId: publicId,
      subject: subject,
      status: TicketStatus.fromKey(raw['status'] as String?),
      category: TicketCategory.fromKey(raw['category'] as String?),
      messages: messages,
      unreadCount: rawUnread is num && rawUnread > 0 ? rawUnread.toInt() : 0,
      latestMessageId:
          latestId is String && latestId.isNotEmpty ? latestId : null,
      createdAt: DateTime.tryParse('${raw['createdAt']}'),
      lastMessageAt: DateTime.tryParse('${raw['lastMessageAt']}'),
    );
  }
}

/// 問い合わせ作成の結果。
///
/// [guestAccessToken] は未ログインで作成したときだけ 1 回だけ返る。
/// **画面にもログにも出さず、端末のローカル保存にのみ入れる。**
/// 未読件数のサマリ（Phase OPS-3.1）。
///
/// 取得に失敗したときは **0 と断定せず** null を返し、Badge を出さない。
@immutable
class SupportUnreadSummary {
  const SupportUnreadSummary({
    required this.totalUnread,
    required this.ticketCount,
  });

  final int totalUnread;
  final int ticketCount;

  /// Badge の表示文字列（最大 `99+`）。
  String get badgeLabel => totalUnread > 99 ? '99+' : '$totalUnread';

  static SupportUnreadSummary? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final total = raw['totalUnread'];
    final tickets = raw['ticketCount'];
    if (total is! num || total < 0) return null;
    return SupportUnreadSummary(
      totalUnread: total.toInt(),
      ticketCount: tickets is num && tickets > 0 ? tickets.toInt() : 0,
    );
  }
}

@immutable
class SupportTicketCreated {
  const SupportTicketCreated({
    required this.publicId,
    required this.guestAccessToken,
  });

  final String publicId;
  final String? guestAccessToken;
}
