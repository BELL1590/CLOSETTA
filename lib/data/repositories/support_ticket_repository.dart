import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../config/env.dart';
import '../datasources/support/guest_ticket_store.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/support_ticket.dart';

/// アプリ内問い合わせの取得・送信（Phase OPS-3）。
///
/// - チケット管理テーブルへは直接アクセスしない。**Edge Function のみ**
/// - user_id は送らない（サーバーが JWT から取り出す）
/// - Guest Token は `x-ticket-access-token` ヘッダで送る（URL には入れない）
/// - 失敗しても例外を投げず、呼び出し側がメール導線へ戻せるようにする
class SupportTicketRepository {
  const SupportTicketRepository({
    GuestTicketStore guestStore = const GuestTicketStore(),
  }) : _guestStore = guestStore;

  final GuestTicketStore _guestStore;

  static const String createFunction = 'create-support-ticket';
  static const String listFunction = 'list-my-support-tickets';
  static const String threadFunction = 'get-support-ticket-thread';
  static const String postFunction = 'post-support-ticket-message';
  static const String closeFunction = 'submit-ticket-close';
  static const String markReadFunction = 'mark-support-ticket-read';
  static const String unreadSummaryFunction = 'get-support-unread-summary';
  static const Duration timeout = Duration(seconds: 15);

  static const int maxSubjectLength = 120;
  static const int maxBodyLength = 5000;

  /// 問い合わせを作成する。
  ///
  /// 未ログインの場合はサーバーが Guest Token を 1 回だけ返すので、
  /// そのまま端末へ保存する（画面には出さない）。
  Future<SupportTicketCreated?> create({
    required TicketCategory category,
    required String subject,
    required String message,
    required String installationId,
    String? contactEmail,
    String? platform,
    String? appVersion,
  }) async {
    if (Env.useMock) return null;
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke(createFunction, body: {
        'category': category.key,
        'subject': subject.trim(),
        'message': message.trim(),
        'installationId': installationId,
        if (contactEmail != null && contactEmail.isNotEmpty)
          'contactEmail': contactEmail.trim(),
        if (platform != null) 'platform': platform,
        if (appVersion != null) 'appVersion': appVersion,
        'locale': 'ja',
        'clientMessageId': const Uuid().v4(),
      }).timeout(timeout);

      final data = res.data;
      if (data is! Map) return null;
      final publicId = data['publicId'];
      if (publicId is! String || publicId.isEmpty) return null;

      final token = data['guestAccessToken'];
      final created = SupportTicketCreated(
        publicId: publicId,
        guestAccessToken: token is String && token.isNotEmpty ? token : null,
      );

      if (created.guestAccessToken != null) {
        await _guestStore.save(GuestTicketRef(
          publicId: created.publicId,
          accessToken: created.guestAccessToken!,
          savedAt: DateTime.now(),
        ));
      }
      return created;
    } catch (e) {
      // 例外の中身は出さない（メール・本文・Token を残さない）。
      debugPrint('[support] create ticket failed: ${e.runtimeType}');
      return null;
    }
  }

  /// 自分の問い合わせ一覧。
  ///
  /// 認証済みなら JWT で本人分、未認証なら端末に保存した
  /// publicId + Token の組を個別照会する（全件検索はしない）。
  Future<List<SupportTicketSummary>> listMine() async {
    if (Env.useMock) return const [];
    try {
      final guests = await _guestStore.readAll();
      final res = await SupabaseClientProvider.client.functions
          .invoke(listFunction, body: {
        'tickets': guests
            .map((g) => {
                  'publicId': g.publicId,
                  'accessToken': g.accessToken,
                })
            .toList(),
      }).timeout(timeout);

      final data = res.data;
      if (data is! Map) return const [];
      final rawList = data['tickets'];
      if (rawList is! List) return const [];
      final tickets = <SupportTicketSummary>[];
      for (final item in rawList) {
        final ticket = SupportTicketSummary.tryParse(item);
        if (ticket != null) tickets.add(ticket);
      }
      return tickets;
    } catch (e) {
      debugPrint('[support] list tickets failed: ${e.runtimeType}');
      return const [];
    }
  }

  /// 会話スレッド。内部メモ・担当者・優先度はサーバーが返さない。
  Future<SupportTicketThread?> fetchThread(String publicId) async {
    if (Env.useMock) return null;
    try {
      final headers = await _accessHeaders(publicId);
      final res = await SupabaseClientProvider.client.functions
          .invoke(
            threadFunction,
            body: {'publicId': publicId},
            headers: headers,
          )
          .timeout(timeout);
      final data = res.data;
      if (data is! Map) return null;
      return SupportTicketThread.tryParse(data['ticket']);
    } catch (e) {
      debugPrint('[support] fetch thread failed: ${e.runtimeType}');
      return null;
    }
  }

  /// 返信を送る。冪等キーで二重送信を防ぐ。
  Future<bool> postMessage({
    required String publicId,
    required String message,
  }) async {
    if (Env.useMock) return false;
    try {
      final headers = await _accessHeaders(publicId);
      final res = await SupabaseClientProvider.client.functions
          .invoke(
            postFunction,
            body: {
              'publicId': publicId,
              'message': message.trim(),
              'clientMessageId': const Uuid().v4(),
            },
            headers: headers,
          )
          .timeout(timeout);
      final data = res.data;
      if (data is! Map) return false;
      return data['success'] == true;
    } catch (e) {
      debugPrint('[support] post message failed: ${e.runtimeType}');
      return false;
    }
  }

  /// 問い合わせを閉じる（再開は返信で行う）。
  Future<bool> close(String publicId) async {
    if (Env.useMock) return false;
    try {
      final headers = await _accessHeaders(publicId);
      final res = await SupabaseClientProvider.client.functions
          .invoke(
            closeFunction,
            body: {'publicId': publicId},
            headers: headers,
          )
          .timeout(timeout);
      final data = res.data;
      if (data is! Map) return false;
      return data['success'] == true;
    } catch (e) {
      debugPrint('[support] close ticket failed: ${e.runtimeType}');
      return false;
    }
  }

  /// 既読化（Phase OPS-3.1 §9）。
  ///
  /// **Thread の表示に成功した後にだけ**呼ぶ。画面を開く前に既読にしない。
  /// 失敗しても閲覧を妨げないため、例外を投げず false を返す。
  Future<bool> markRead({
    required String publicId,
    String? lastReadMessageId,
    String? installationId,
  }) async {
    if (Env.useMock) return false;
    try {
      final headers = await _accessHeaders(publicId);
      final res = await SupabaseClientProvider.client.functions
          .invoke(
            markReadFunction,
            body: {
              'publicId': publicId,
              if (lastReadMessageId != null)
                'lastReadMessageId': lastReadMessageId,
              if (installationId != null) 'installationId': installationId,
            },
            headers: headers,
          )
          .timeout(timeout);
      final data = res.data;
      if (data is! Map) return false;
      return data['success'] == true;
    } catch (e) {
      debugPrint('[support] mark read failed: ${e.runtimeType}');
      return false;
    }
  }

  /// 未読件数のサマリ（Phase OPS-3.1 §10）。
  ///
  /// 取得に失敗したときは **0 と断定せず null** を返す（Badge を出さない）。
  Future<SupportUnreadSummary?> fetchUnreadSummary() async {
    if (Env.useMock) return null;
    try {
      final guests = await _guestStore.readAll();
      final res = await SupabaseClientProvider.client.functions
          .invoke(unreadSummaryFunction, body: {
        'tickets': guests
            .map((g) => {
                  'publicId': g.publicId,
                  'accessToken': g.accessToken,
                })
            .toList(),
      }).timeout(timeout);
      return SupportUnreadSummary.tryParse(res.data);
    } catch (e) {
      debugPrint('[support] unread summary failed: ${e.runtimeType}');
      return null;
    }
  }

  /// Guest Token をヘッダへ載せる（URL Query には入れない）。
  Future<Map<String, String>> _accessHeaders(String publicId) async {
    final ref = await _guestStore.findByPublicId(publicId);
    if (ref == null) return const {};
    return {'x-ticket-access-token': ref.accessToken};
  }
}
