import 'package:flutter_test/flutter_test.dart';

import 'package:closetta/data/datasources/support/guest_ticket_store.dart';
import 'package:closetta/data/models/support_ticket.dart';

/// Phase OPS-3：問い合わせモデルと Guest 参照情報の検証。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  group('TicketCategory', () {
    test('9 カテゴリを持つ（サーバーの allowlist と同数）', () {
      expect(TicketCategory.values.length, 9);
    });

    test('key から復元できる', () {
      expect(TicketCategory.fromKey('premium_billing'),
          TicketCategory.premiumBilling);
      expect(TicketCategory.fromKey('other'), TicketCategory.other);
    });

    test('未知の key は null（勝手に別カテゴリへ丸めない）', () {
      expect(TicketCategory.fromKey('unknown'), isNull);
      expect(TicketCategory.fromKey(null), isNull);
    });

    test('すべてのカテゴリに日本語ラベルがある', () {
      for (final category in TicketCategory.values) {
        expect(category.label.isNotEmpty, isTrue);
      }
    });
  });

  group('TicketStatus', () {
    test('key から復元できる', () {
      expect(TicketStatus.fromKey('waiting_for_user'),
          TicketStatus.waitingForUser);
      expect(TicketStatus.fromKey('resolved'), TicketStatus.resolved);
    });

    test('未知の key は open へ丸める（画面が壊れない）', () {
      expect(TicketStatus.fromKey('unknown'), TicketStatus.open);
      expect(TicketStatus.fromKey(null), TicketStatus.open);
    });

    test('closed / spam は返信できない', () {
      expect(TicketStatus.closed.canReply, isFalse);
      expect(TicketStatus.spam.canReply, isFalse);
    });

    test('new / open / waiting 系 / resolved は返信できる', () {
      for (final status in [
        TicketStatus.newTicket,
        TicketStatus.open,
        TicketStatus.waitingForUser,
        TicketStatus.waitingForSupport,
        TicketStatus.resolved,
      ]) {
        expect(status.canReply, isTrue, reason: status.key);
      }
    });

    test('spam を利用者向けに「スパム」と表示しない', () {
      expect(TicketStatus.spam.label, isNot(contains('スパム')));
      expect(TicketStatus.spam.label, TicketStatus.closed.label);
    });

    test('状態ラベルが空でない（色だけに依存しない）', () {
      for (final status in TicketStatus.values) {
        expect(status.label.isNotEmpty, isTrue, reason: status.key);
      }
    });
  });

  group('SupportTicketSummary.tryParse', () {
    test('正しい JSON を読める', () {
      final summary = SupportTicketSummary.tryParse({
        'publicId': 'CLST-20260110-AB12CD',
        'subject': 'アイテムを登録できません',
        'status': 'waiting_for_support',
        'category': 'bug',
        'unread': true,
        'lastMessageAt': '2026-01-10T10:00:00.000Z',
        'createdAt': '2026-01-10T09:00:00.000Z',
      });
      expect(summary, isNotNull);
      expect(summary!.publicId, 'CLST-20260110-AB12CD');
      expect(summary.status, TicketStatus.waitingForSupport);
      expect(summary.category, TicketCategory.bug);
      expect(summary.unread, isTrue);
    });

    test('publicId が無い / 空なら null', () {
      expect(SupportTicketSummary.tryParse({'subject': 'x'}), isNull);
      expect(
        SupportTicketSummary.tryParse({'publicId': '', 'subject': 'x'}),
        isNull,
      );
    });

    test('Map 以外は null', () {
      expect(SupportTicketSummary.tryParse('文字列'), isNull);
      expect(SupportTicketSummary.tryParse(null), isNull);
    });

    test('日付が不正でも落ちない', () {
      final summary = SupportTicketSummary.tryParse({
        'publicId': 'CLST-20260110-AB12CD',
        'subject': 'x',
        'lastMessageAt': 'not-a-date',
      });
      expect(summary, isNotNull);
      expect(summary!.lastMessageAt, isNull);
    });
  });

  group('SupportTicketMessage.tryParse', () {
    test('senderType が allowlist 外なら捨てる', () {
      expect(
        SupportTicketMessage.tryParse({
          'id': 'm1',
          'senderType': 'internal_note',
          'body': '内部メモ',
        }),
        isNull,
      );
    });

    test('user / admin / system は読める', () {
      for (final sender in ['user', 'admin', 'system']) {
        final message = SupportTicketMessage.tryParse({
          'id': 'm1',
          'senderType': sender,
          'body': '本文',
        });
        expect(message, isNotNull, reason: sender);
      }
    });

    test('本文が空なら捨てる', () {
      expect(
        SupportTicketMessage.tryParse({
          'id': 'm1',
          'senderType': 'user',
          'body': '',
        }),
        isNull,
      );
    });

    test('isFromUser が sender_type で決まる', () {
      final mine = SupportTicketMessage.tryParse(
          {'id': 'm1', 'senderType': 'user', 'body': 'x'});
      final theirs = SupportTicketMessage.tryParse(
          {'id': 'm2', 'senderType': 'admin', 'body': 'y'});
      expect(mine!.isFromUser, isTrue);
      expect(theirs!.isFromUser, isFalse);
    });

    test('HTML を含む本文もそのまま文字列として保持する（解釈しない）', () {
      final message = SupportTicketMessage.tryParse({
        'id': 'm1',
        'senderType': 'admin',
        'body': '<b>強調</b>',
      });
      expect(message!.body, '<b>強調</b>');
    });
  });

  group('SupportTicketThread.tryParse', () {
    test('壊れた message を捨てて残りを読む', () {
      final thread = SupportTicketThread.tryParse({
        'publicId': 'CLST-20260110-AB12CD',
        'subject': '件名',
        'status': 'open',
        'messages': [
          {'id': 'm1', 'senderType': 'user', 'body': 'あ'},
          {'id': '', 'senderType': 'user', 'body': 'い'},
          'not a map',
          {'id': 'm2', 'senderType': 'admin', 'body': 'う'},
        ],
      });
      expect(thread, isNotNull);
      expect(thread!.messages.length, 2);
    });

    test('messages が無くても null にしない', () {
      final thread = SupportTicketThread.tryParse({
        'publicId': 'CLST-20260110-AB12CD',
        'subject': '件名',
      });
      expect(thread, isNotNull);
      expect(thread!.messages, isEmpty);
    });
  });

  group('GuestTicketRef.tryParse', () {
    test('publicId と 16 文字以上の Token が必要', () {
      expect(
        GuestTicketRef.tryParse({
          'publicId': 'CLST-20260110-AB12CD',
          'accessToken': 'short',
          'savedAt': '2026-01-10T00:00:00.000Z',
        }),
        isNull,
      );
      expect(
        GuestTicketRef.tryParse({
          'publicId': '',
          'accessToken': '0123456789abcdef0123',
          'savedAt': '2026-01-10T00:00:00.000Z',
        }),
        isNull,
      );
    });

    test('正しい JSON を読める', () {
      final ref = GuestTicketRef.tryParse({
        'publicId': 'CLST-20260110-AB12CD',
        'accessToken': '0123456789abcdef0123',
        'savedAt': '2026-01-10T00:00:00.000Z',
      });
      expect(ref, isNotNull);
      expect(ref!.publicId, 'CLST-20260110-AB12CD');
    });

    test('toJson が savedAt を ISO8601 で書く', () {
      final ref = GuestTicketRef(
        publicId: 'CLST-20260110-AB12CD',
        accessToken: '0123456789abcdef0123',
        savedAt: DateTime.utc(2026, 1, 10),
      );
      expect(ref.toJson()['savedAt'], '2026-01-10T00:00:00.000Z');
    });

    test('Map 以外は null', () {
      expect(GuestTicketRef.tryParse('x'), isNull);
      expect(GuestTicketRef.tryParse(null), isNull);
    });
  });

  group('GuestTicketStore', () {
    test('保存上限が 20 件', () {
      expect(GuestTicketStore.maxEntries, 20);
    });
  });
}
