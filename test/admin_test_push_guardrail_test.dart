import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 管理者テストPush（send-admin-test-notification）と監査ログのセキュリティを
/// ソース検査で担保する（deno 実行環境が無いためソースレベルの回帰防止）。
void main() {
  final fn = File('supabase/functions/send-admin-test-notification/index.ts')
      .readAsStringSync();
  final sql =
      File('supabase/migrations/0025_admin_test_notification_logs.sql')
          .readAsStringSync();

  group('Edge Function', () {
    test('JWT 本人特定 + サーバー側 admin 再確認 / 非adminは403', () {
      expect(fn.contains('authClient.auth.getUser()'), isTrue);
      expect(fn.contains('.from("admin_users")'), isTrue);
      expect(fn.contains('403'), isTrue);
      // クライアントの表示制御だけに依存しない（DB で再確認）
      expect(fn.contains('body.user_id') || fn.contains('payload.user_id'),
          isFalse);
    });

    test('送信対象は本人の有効トークンのみ（任意user_id/token指定不可）', () {
      expect(fn.contains('.eq("user_id", user.id)'), isTrue);
      expect(fn.contains('.is("invalidated_at", null)'), isTrue);
      // レスポンスは件数のみ（token を返さない）
      expect(fn.contains('success: sentCount > 0'), isTrue);
      expect(RegExp(r'json\(\{[^}]*token').hasMatch(fn), isFalse);
    });

    test('FCM HTTP v1 のみ（Legacy 不使用）・deep link は allowlist route', () {
      expect(
          fn.contains(
              'https://fcm.googleapis.com/v1/projects/\${projectId}/messages:send'),
          isTrue);
      expect(fn.contains('fcm/send'), isFalse);
      expect(fn.contains('DEEP_LINK_ROUTES'), isTrue);
      // 任意URLを通さない（プリセット→route マップ経由のみ）
      expect(fn.contains('data: { type: "admin_test", route }'), isTrue);
    });

    test('レート制限（10秒・1時間30回）', () {
      expect(fn.contains('RATE_WINDOW_MS'), isTrue);
      expect(fn.contains('HOURLY_CAP'), isTrue);
      expect(fn.contains('429'), isTrue);
    });

    test('鍵・OAuth Token・FCM Token をログに出さない', () {
      expect(fn.contains('console.log(accessToken'), isFalse);
      expect(fn.contains('console.log(privateKey'), isFalse);
      expect(fn.contains('console.log(t.token'), isFalse);
    });
  });

  group('migration 0025', () {
    test('本文・token を保存しない（件数と deep link のみ）', () {
      expect(sql.contains('admin_test_notification_logs'), isTrue);
      expect(sql.contains('target_count'), isTrue);
      expect(sql.contains('sent_count'), isTrue);
      expect(sql.contains('failed_count'), isTrue);
      // 本文・token の「列」を作らない（コメントの語は無視して列定義で判定）
      expect(sql.contains('title text'), isFalse);
      expect(sql.contains('body text'), isFalse);
      expect(sql.contains('token text'), isFalse);
      expect(RegExp(r'^\s*token ', multiLine: true).hasMatch(sql), isFalse);
    });

    test('RLS: 管理者本人のみ SELECT・INSERT ポリシーは作らない', () {
      expect(sql.contains('enable row level security'), isTrue);
      expect(sql.contains('auth.uid() = admin_user_id and public.is_admin()'),
          isTrue);
      expect(sql.contains('for insert'), isFalse);
    });
  });
}
