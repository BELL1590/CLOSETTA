import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// 管理者一斉配信（enqueue-admin-broadcast-notification）と送信基盤の
/// セキュリティ・冪等性をソース検査で担保する。
///
/// 改行を含むパターンを比較するため、読み込み時に LF へ正規化する
/// （Windows の CRLF チェックアウトでも同じ条件で検査する）。
void main() {
  final enqueue = readSourceSync(
      'supabase/functions/enqueue-admin-broadcast-notification/index.ts');
  final send =
      readSourceSync('supabase/functions/send-notification-jobs/index.ts');
  final sql =
      readSourceSync('supabase/migrations/0026_notification_broadcasts.sql');

  group('enqueue-admin-broadcast-notification', () {
    test('JWT本人特定 + admin再確認 / 非adminは403', () {
      expect(enqueue.contains('authClient.auth.getUser()'), isTrue);
      expect(enqueue.contains('.from("admin_users")'), isTrue);
      expect(enqueue.contains('403'), isTrue);
    });

    test('その場で全端末へ送信せず notification_jobs へ投入（202）', () {
      expect(enqueue.contains('.from("notification_jobs")'), isTrue);
      expect(enqueue.contains('202'), isTrue);
      // FCM へ直接送信しない（送信は Cron）
      expect(enqueue.contains('fcm.googleapis.com'), isFalse);
    });

    test('対象は 有効Token かつ master + announcement ON のみ', () {
      expect(enqueue.contains('.is("invalidated_at", null)'), isTrue);
      expect(enqueue.contains('.eq("master_enabled", true)'), isTrue);
      expect(enqueue.contains('.eq("announcement_enabled", true)'), isTrue);
    });

    test('dryRun で件数のみ返す（送信しない）', () {
      expect(enqueue.contains('payload.dryRun === true'), isTrue);
      expect(enqueue.contains('targetDeviceCount'), isTrue);
    });

    test('冪等（idempotency_key）とレート制限（5分/1日10回）', () {
      expect(enqueue.contains('idempotency_key'), isTrue);
      expect(enqueue.contains('RATE_WINDOW_MS'), isTrue);
      expect(enqueue.contains('DAILY_CAP'), isTrue);
      expect(enqueue.contains('429'), isTrue);
    });

    test('route は allowlist（/home /closet /settings / 空）', () {
      expect(enqueue.contains('ROUTE_ALLOWLIST'), isTrue);
      expect(
          enqueue.contains('data.type=admin_broadcast') ||
              enqueue.contains('admin_broadcast'),
          isTrue);
    });
  });

  group('send-notification-jobs（broadcast 対応）', () {
    test('admin_broadcast は announcement_enabled を尊重', () {
      expect(send.contains('announcement_enabled'), isTrue);
      expect(send.contains('"admin_broadcast"'), isTrue);
    });

    test('無効Token無効化・件数を broadcast へ加算', () {
      expect(send.contains('UNREGISTERED'), isTrue);
      expect(send.contains('increment_broadcast_counters'), isTrue);
      expect(send.contains('recordBroadcast'), isTrue);
    });
  });

  group('migration 0026', () {
    test('notification_broadcasts（冪等・件数・状態）と announcement_enabled', () {
      expect(sql.contains('notification_broadcasts'), isTrue);
      expect(sql.contains('idempotency_key text not null unique'), isTrue);
      expect(sql.contains('announcement_enabled boolean not null default true'),
          isTrue);
      expect(sql.contains('admin_broadcast'), isTrue);
    });

    test('RLS: 管理者本人のみ SELECT・INSERTポリシーなし', () {
      expect(sql.contains('enable row level security'), isTrue);
      expect(sql.contains('auth.uid() = created_by and public.is_admin()'),
          isTrue);
      expect(sql.contains('for insert'), isFalse);
    });

    test('increment_broadcast_counters は権限剥奪・security definer', () {
      expect(sql.contains('security definer'), isTrue);
      expect(
          sql.contains(
              'revoke all on function\n  public.increment_broadcast_counters'),
          isTrue);
    });
  });
}
