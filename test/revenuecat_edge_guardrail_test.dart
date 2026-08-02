import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-2：RevenueCat Edge Function のセキュリティ・冪等性をソース検査で担保する
/// （deno 実行環境が無いためソースレベルの回帰防止）。
void main() {
  final webhook =
      File('supabase/functions/revenuecat-webhook/index.ts').readAsStringSync();
  final sync = File('supabase/functions/sync-revenuecat-subscription/index.ts')
      .readAsStringSync();

  group('revenuecat-webhook', () {
    test('HMAC（raw body）と Authorization の両方式を検証する', () {
      expect(webhook.contains('REVENUECAT_WEBHOOK_HMAC_SECRET'), isTrue);
      expect(webhook.contains('REVENUECAT_WEBHOOK_AUTHORIZATION'), isTrue);
      expect(webhook.contains('X-RevenueCat-Webhook-Signature'), isTrue);
      // raw body で検証（JSON parse 前）
      expect(
          webhook.indexOf('req.text()') <
              webhook.indexOf('JSON.parse(rawBody)'),
          isTrue);
      // 署名不一致は 401
      expect(webhook.contains('401'), isTrue);
    });

    test('冪等性：event_id を unique 記録し、再送は二重処理しない', () {
      expect(webhook.contains('revenuecat_webhook_events'), isTrue);
      expect(webhook.contains('event.id'), isTrue);
      expect(webhook.contains('duplicate'), isTrue);
    });

    test('event type で直接判定せず Server API で現在状態を取得', () {
      expect(webhook.contains('api.revenuecat.com/v1/subscribers/'), isTrue);
      expect(webhook.contains('apply_revenuecat_subscription'), isTrue);
    });

    test('body / Secret / Authorization をログに出さない', () {
      expect(webhook.contains('console.log(rawBody'), isFalse);
      expect(webhook.contains('console.info("rawBody'), isFalse);
      expect(webhook.contains('console.log(payload'), isFalse);
    });
  });

  group('sync-revenuecat-subscription', () {
    test('JWT から本人特定・body の user_id を信用しない', () {
      expect(sync.contains('authClient.auth.getUser()'), isTrue);
      expect(sync.contains('body.user_id'), isFalse);
      expect(sync.contains('params.get("user_id")'), isFalse);
    });

    test('Server API で同じ App User ID を取得し RPC で反映', () {
      expect(sync.contains('api.revenuecat.com/v1/subscribers/'), isTrue);
      expect(sync.contains('apply_revenuecat_subscription'), isTrue);
      expect(sync.contains('REVENUECAT_SECRET_API_KEY'), isTrue);
    });

    test('Secret / Authorization をログに出さない', () {
      expect(sync.contains('console.log(secretKey'), isFalse);
      expect(sync.contains('console.info("secretKey'), isFalse);
      expect(sync.contains('Bearer \${secretKey}'), isTrue); // 使用はする
    });
  });

  group('migration 0022', () {
    final sql = File('supabase/migrations/0022_revenuecat_subscription.sql')
        .readAsStringSync();

    test('本人 read 可・write 不可（RLS）', () {
      expect(sql.contains('enable row level security'), isTrue);
      expect(sql.contains('users can read own subscription'), isTrue);
      // authenticated 向けの insert/update ポリシーを作らない
      expect(sql.contains('for insert'), isFalse);
    });

    test('plan_source で admin/promo を RevenueCat inactive から守る', () {
      expect(sql.contains('plan_source'), isTrue);
      expect(sql.contains("v_source = 'revenuecat'"), isTrue);
    });

    test('webhook events 冪等テーブル（event_id primary key）', () {
      expect(sql.contains('revenuecat_webhook_events'), isTrue);
      expect(sql.contains('event_id text primary key'), isTrue);
    });
  });
}
