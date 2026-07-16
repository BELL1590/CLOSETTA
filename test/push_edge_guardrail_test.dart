import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-4：Push Edge Functions / migration のセキュリティ・冪等性を
/// ソース検査で担保する（deno 実行環境が無いためソースレベルの回帰防止）。
void main() {
  final register = File('supabase/functions/register-push-token/index.ts')
      .readAsStringSync();
  final unregister = File('supabase/functions/unregister-push-token/index.ts')
      .readAsStringSync();
  final enqueue =
      File('supabase/functions/enqueue-notification-jobs/index.ts')
          .readAsStringSync();
  final send = File('supabase/functions/send-notification-jobs/index.ts')
      .readAsStringSync();
  final sql = File('supabase/migrations/0024_push_notifications.sql')
      .readAsStringSync();

  group('register-push-token（§12）', () {
    test('JWT から本人特定・body の user_id を信用しない', () {
      expect(register.contains('authClient.auth.getUser()'), isTrue);
      expect(register.contains('body.user_id'), isFalse);
    });

    test('token / platform / timezone / installation_id を検証する', () {
      expect(register.contains('isValidToken'), isTrue);
      expect(register.contains('PLATFORM_ALLOWLIST'), isTrue);
      expect(register.contains('isValidTimezone'), isTrue);
      expect(register.contains('UUID_RE'), isTrue);
    });

    test('installation 単位 upsert・rate limit・account switch 対応', () {
      expect(register.contains('onConflict: "user_id,installation_id"'),
          isTrue);
      expect(register.contains('MAX_INSTALLATIONS_PER_USER'), isTrue);
      // 同一 token が他ユーザーに残っていれば付け替え（旧関連付け無効化）
      expect(register.contains('.neq("user_id", user.id)'), isTrue);
    });

    test('Token をレスポンス・ログへ出さない（監査は hash のみ）', () {
      expect(register.contains('sha256Hex'), isTrue);
      expect(register.contains('console.log(token'), isFalse);
      expect(register.contains('console.info(token'), isFalse);
      // 成功レスポンスは ok のみ（token / token_hash を echo しない）
      expect(register.contains('return json({ ok: true });'), isTrue);
      expect(register.contains('token: token') && register.contains('json({ token'),
          isFalse);
    });
  });

  group('unregister-push-token（§12/§23）', () {
    test('JWT 本人 + installation_id のみ無効化（他人の Token 不可）', () {
      expect(unregister.contains('authClient.auth.getUser()'), isTrue);
      expect(unregister.contains('.eq("user_id", user.id)'), isTrue);
      expect(unregister.contains('.eq("installation_id", installationId)'),
          isTrue);
      expect(unregister.contains('invalidated_at'), isTrue);
      expect(unregister.contains('body.user_id'), isFalse);
    });
  });

  group('enqueue-notification-jobs（§15）', () {
    test('Cron 専用 Secret 検証（未設定は 500・不一致は 401）', () {
      expect(enqueue.contains('NOTIFICATION_CRON_TOKEN'), isTrue);
      expect(enqueue.contains('x-notification-cron-token'), isTrue);
      expect(enqueue.contains('secret_not_configured'), isTrue);
      expect(enqueue.contains('401'), isTrue);
    });

    test('timezone 別のローカル時刻判定・おやすみ時間は日付跨ぎ対応', () {
      expect(enqueue.contains('Intl.DateTimeFormat'), isTrue);
      expect(enqueue.contains('inQuietHours'), isTrue);
      // 22:00〜07:00 のような跨ぎ（start > end）
      expect(enqueue.contains('minutes >= start || minutes < end'), isTrue);
    });

    test('dedupe_key = type:user:localDate で同一日重複なし', () {
      expect(enqueue.contains(r'`${type}:${s.user_id}:${local.date}`'),
          isTrue);
      expect(
          enqueue.contains(
              'onConflict: "dedupe_key", ignoreDuplicates: true'),
          isTrue);
    });

    test('固定文言・allowlist route のみ（AI生成・任意URLなし）', () {
      expect(enqueue.contains('今日のコーデを考えてみましょう'), isTrue);
      expect(enqueue.contains('今日着た服を記録しませんか？'), isTrue);
      expect(enqueue.contains('route: "/home"'), isTrue);
      expect(enqueue.contains('route: "/wear-log"'), isTrue);
      // 通知テンプレートに任意URL・Storage URL を載せない
      final templates = RegExp(r'NOTIFICATION_TEMPLATES = \{[\s\S]*?\} as const')
              .firstMatch(enqueue)?[0] ??
          '';
      expect(templates, isNotEmpty);
      expect(templates.contains('http'), isFalse);
      expect(templates.contains('storage'), isFalse);
    });
  });

  group('send-notification-jobs（§16/§22）', () {
    test('FCM HTTP v1 のみ（Legacy API 不使用）・OAuth は Service Account',
        () {
      expect(
          send.contains(
              'https://fcm.googleapis.com/v1/projects/\${projectId}/messages:send'),
          isTrue);
      expect(send.contains('fcm/send'), isFalse); // legacy endpoint
      expect(send.contains('https://oauth2.googleapis.com/token'), isTrue);
      expect(send.contains('firebase.messaging'), isTrue);
      expect(send.contains('RSASSA-PKCS1-v1_5'), isTrue);
    });

    test('Cron Secret・sending ロック（claim RPC）・設定の送信直前再確認', () {
      expect(send.contains('NOTIFICATION_CRON_TOKEN'), isTrue);
      expect(send.contains('x-notification-cron-token'), isTrue);
      expect(send.contains('claim_notification_jobs'), isTrue);
      expect(send.contains('master_enabled'), isTrue);
    });

    test('UNREGISTERED / INVALID_ARGUMENT は Token 無効化・一時エラーは backoff',
        () {
      expect(send.contains('UNREGISTERED'), isTrue);
      expect(send.contains('INVALID_ARGUMENT'), isTrue);
      expect(send.contains('invalidated_at'), isTrue);
      expect(send.contains('RETRY_BACKOFF_MINUTES = [1, 5, 15, 60]'), isTrue);
      expect(send.contains('MAX_ATTEMPTS'), isTrue);
      // 2時間超の遅延ジョブは skip（翌日にまとめて送らない）
      expect(send.contains('STALE_MS'), isTrue);
    });

    test('payload は最小限（user_id・メール・任意URLを載せない）', () {
      expect(send.contains('notificationId: job.id'), isTrue);
      expect(send.contains('user_id: job.user_id') &&
              send.contains('data: {'),
          isFalse);
      // data 部に user_id を入れていない
      final dataBlock = RegExp(r'data: \{[\s\S]*?\}').firstMatch(send)?[0] ?? '';
      expect(dataBlock.contains('user_id'), isFalse);
      expect(dataBlock.contains('email'), isFalse);
    });

    test('鍵・OAuth Token・FCM Token をログへ出さない', () {
      expect(send.contains('console.log(accessToken'), isFalse);
      expect(send.contains('console.log(privateKey'), isFalse);
      expect(send.contains('console.log(t.token'), isFalse);
      expect(send.contains('console.info(t.token'), isFalse);
    });
  });

  group('migration 0024（§10/§11）', () {
    test('device_push_tokens：unique 制約・cascade・RLSで一般アクセス不可', () {
      expect(sql.contains('device_push_tokens'), isTrue);
      expect(sql.contains('device_push_tokens_token_hash_key'), isTrue);
      expect(sql.contains('device_push_tokens_user_installation_key'),
          isTrue);
      expect(sql.contains('on delete cascade'), isTrue);
      expect(sql.contains('enable row level security'), isTrue);
    });

    test('notification_settings：本人のみ・既定すべて OFF・IANA timezone', () {
      expect(sql.contains('master_enabled boolean not null default false'),
          isTrue);
      expect(
          sql.contains('daily_outfit_enabled boolean not null default false'),
          isTrue);
      expect(sql.contains('wear_log_enabled boolean not null default false'),
          isTrue);
      expect(sql.contains("timezone text not null default 'Asia/Tokyo'"),
          isTrue);
      expect(sql.contains('auth.uid() = user_id'), isTrue);
    });

    test('tokens / jobs には authenticated 向けポリシーを作らない', () {
      // ポリシーがあるのは notification_settings の3つのみ
      final policies =
          RegExp('create policy').allMatches(sql).length;
      expect(policies, 3);
      expect(sql.contains('to authenticated'), isFalse);
    });

    test('jobs：dedupe_key unique・claim は FOR UPDATE SKIP LOCKED・権限剥奪',
        () {
      expect(sql.contains('notification_jobs_dedupe_key'), isTrue);
      expect(sql.contains('for update skip locked'), isTrue);
      expect(sql.contains('claim_notification_jobs'), isTrue);
      expect(
          sql.contains('revoke all on function public.claim_notification_jobs'),
          isTrue);
      expect(sql.contains('security definer'), isTrue);
    });
  });
}
