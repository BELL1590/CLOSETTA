import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-5：課金運用・Webhook 再処理・返金申請のセキュリティを
/// ソース検査で担保する。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  final sql =
      readSourceSync('supabase/migrations/0035_ops_billing_revenuecat.sql');
  final baseSql =
      readSourceSync('supabase/migrations/0022_revenuecat_subscription.sql');
  final webhookFn =
      readSourceSync('supabase/functions/revenuecat-webhook/index.ts');
  final reconcileFn = readSourceSync(
      'supabase/functions/ops-reconcile-revenuecat-subscription/index.ts');
  final syncFn = readSourceSync(
      'supabase/functions/sync-revenuecat-subscription/index.ts');

  final flat = sql.replaceAll(RegExp(r'\s+'), ' ');

  final billingTables = <String>[
    'billing_customer_refs',
    'billing_reconciliation_runs',
    'billing_refund_requests',
    'billing_refund_events',
  ];

  // ------------------------------------------------------------
  // §1 Webhook の再処理（最優先修正）
  // ------------------------------------------------------------
  group('失敗した Webhook が再処理できる', () {
    test('状態が 5 種類へ拡張されている', () {
      expect(
        flat.contains("check (status in ('received', 'processing', 'retry', "
            "'processed', 'failed_terminal'))"),
        isTrue,
      );
    });

    test('旧 failed を retry へ移行している', () {
      expect(
        flat.contains(
            "update public.revenuecat_webhook_events set status = 'retry' "
            "where status = 'failed'"),
        isTrue,
      );
    });

    test('claim 関数が存在する', () {
      expect(
        sql.contains(
            'create or replace function public.claim_revenuecat_webhook_event'),
        isTrue,
      );
    });

    test('processed は already_processed を返す（二重処理しない）', () {
      final body = RegExp(
              r'create or replace function public\.claim_revenuecat_webhook_event\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("v_row.status = 'processed'"), isTrue);
      expect(body.contains("'already_processed'"), isTrue);
    });

    test('retry は再 claim できる', () {
      final body = RegExp(
              r'create or replace function public\.claim_revenuecat_webhook_event\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("v_row.status = 'retry'"), isTrue);
      expect(body.contains("'retry_later'"), isTrue);
      expect(body.contains("'claimed'"), isTrue);
    });

    test('stale な processing を再 claim できる', () {
      final body = RegExp(
              r'create or replace function public\.claim_revenuecat_webhook_event\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('processing_started_at'), isTrue);
      expect(
          body.contains("v_stale interval := interval '10 minutes'"), isTrue);
      expect(body.contains("'in_progress'"), isTrue);
    });

    test('failed_terminal は terminal を返す', () {
      final body = RegExp(
              r'create or replace function public\.claim_revenuecat_webhook_event\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("v_row.status = 'failed_terminal'"), isTrue);
      expect(body.contains("'terminal'"), isTrue);
    });

    test('attempt_count を DB 側で加算する', () {
      expect(sql.contains('attempt_count = v_row.attempt_count + 1'), isTrue);
      expect(
        flat.contains(
            'add column if not exists attempt_count integer not null default 0'),
        isTrue,
      );
    });

    test('Retry 間隔が 1 / 5 / 30 / 120 分', () {
      final body = RegExp(
              r'create or replace function public\.revenuecat_webhook_backoff_minutes\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      // 最後の段は `else 120`。`then` / `else` どちらでも良い。
      for (final minutes in ['1', '5', '30', '120']) {
        expect(RegExp('(then|else) $minutes\\b').hasMatch(body), isTrue,
            reason: minutes);
      }
    });

    test('最大試行回数が固定されている', () {
      expect(sql.contains('v_max_attempts constant integer := 6'), isTrue);
    });

    test('Edge Function が claim / complete RPC を使う', () {
      expect(webhookFn.contains('claim_revenuecat_webhook_event'), isTrue);
      expect(webhookFn.contains('complete_revenuecat_webhook_event'), isTrue);
    });

    test('Edge Function が insert 結果で duplicate 判定しない（旧実装の撤去）', () {
      expect(webhookFn.contains('outcome: "duplicate"'), isFalse);
      expect(
        webhookFn.contains('.from("revenuecat_webhook_events")\n    .insert('),
        isFalse,
      );
      expect(webhookFn.contains('status: "failed"'), isFalse);
    });

    test('HTTP: already_processed / terminal が 200', () {
      expect(
        webhookFn.contains('return json({ received: true, duplicate: true })'),
        isTrue,
      );
      expect(
        webhookFn.contains('return json({ received: true, terminal: true })'),
        isTrue,
      );
    });

    test('HTTP: retry_later / in_progress が 503', () {
      expect(webhookFn.contains('return json({ error: "retry later" }, 503)'),
          isTrue);
    });

    test('HTTP: 認証失敗 401 / 入力不正 400 / Secret 未設定 500', () {
      expect(webhookFn.contains('return json({ error: "unauthorized" }, 401)'),
          isTrue);
      expect(webhookFn.contains('return json({ error: "invalid json" }, 400)'),
          isTrue);
      expect(
        webhookFn
            .contains('return json({ error: "webhook not configured" }, 500)'),
        isTrue,
      );
    });

    test('Provider 4xx を terminal、5xx を transient にする', () {
      expect(
          webhookFn.contains('const terminal = resp.status === 400'), isTrue);
      expect(webhookFn.contains('terminal ? "terminal" : "transient"'), isTrue);
    });

    test('エラーコードが短い固定形式に限定される', () {
      expect(
        flat.contains(
            r"check (last_error_code is null or last_error_code ~ '^[a-z][a-z0-9_]{0,39}$')"),
        isTrue,
      );
    });
  });

  group('Webhook が秘密情報を保存・出力しない', () {
    test('raw body / Receipt / 注文 ID の列を追加しない', () {
      final alter =
          RegExp(r'alter table public\.revenuecat_webhook_events[\s\S]*?;')
              .allMatches(sql)
              .map((m) => m.group(0)!)
              .join('\n');
      for (final banned in [
        'raw_body',
        'payload',
        'receipt',
        'order_id',
        'transaction_id',
        'signature',
      ]) {
        expect(alter.contains(banned), isFalse, reason: banned);
      }
    });

    test('claim RPC が raw body を受け取らない', () {
      final signature = RegExp(
              r'create or replace function public\.claim_revenuecat_webhook_event\('
              r'[\s\S]*?\)')
          .firstMatch(sql)!
          .group(0)!;
      expect(signature.contains('p_raw_body'), isFalse);
      expect(signature.contains('p_payload'), isFalse);
      expect(signature.contains('p_receipt'), isFalse);
    });

    test('ログに body / Secret / Authorization を出さない', () {
      final logs = RegExp(r'console\.(log|info|warn|error)\([\s\S]*?\);')
          .allMatches(webhookFn)
          .map((m) => m.group(0)!)
          .join('\n');
      for (final banned in [
        'rawBody',
        'payload',
        'Authorization',
        'secret',
        'signature',
        'app_user_id',
      ]) {
        expect(logs.contains(banned), isFalse, reason: banned);
      }
    });

    test('service_role key をハードコードしない', () {
      for (final fn in [webhookFn, reconcileFn]) {
        expect(fn.contains('SUPABASE_SERVICE_ROLE_KEY'), isTrue);
        expect(RegExp(r'eyJ[A-Za-z0-9_-]{10,}').hasMatch(fn), isFalse);
      }
    });
  });

  // ------------------------------------------------------------
  // plan の保護
  // ------------------------------------------------------------
  group('Ops から plan を直接変更できない', () {
    test('plan を引数に取る RPC を作らない', () {
      final signatures = RegExp(
              r'create or replace function public\.\w+\([\s\S]*?\)\s*returns')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      for (final signature in signatures) {
        expect(signature.contains('p_plan '), isFalse, reason: signature);
        expect(signature.contains('p_is_premium'), isFalse, reason: signature);
      }
    });

    test('users.plan を直接 UPDATE しない', () {
      expect(
          RegExp(r'update public\.users\s+set\s+plan').hasMatch(sql), isFalse);
      expect(sql.contains('is_premium ='), isFalse);
    });

    test('subscriptions を直接 UPDATE しない（既存 RPC 経由のみ）', () {
      expect(RegExp(r'update public\.subscriptions').hasMatch(sql), isFalse);
    });

    test('plan_source を尊重する既存 RPC を書き換えていない', () {
      expect(baseSql.contains("v_source = 'revenuecat'"), isTrue);
      expect(
        sql.contains(
            'create or replace function public.apply_revenuecat_subscription'),
        isFalse,
      );
    });

    test('再同期 Edge Function が plan を指定できない', () {
      expect(reconcileFn.contains('payload.plan'), isFalse);
      expect(reconcileFn.contains('body.plan'), isFalse);
      expect(reconcileFn.contains('p_plan: norm.plan'), isTrue);
    });

    test('再同期 Edge Function が body の user_id を受け取らない', () {
      expect(reconcileFn.contains('payload.userId'), isFalse);
      expect(reconcileFn.contains('payload.user_id'), isFalse);
      expect(reconcileFn.contains('billing_resolve_user'), isFalse);
      // customer_ref から RPC 側で解決した userId を使う。
      expect(reconcileFn.contains('started?.userId'), isTrue);
    });
  });

  // ------------------------------------------------------------
  // RLS / 権限
  // ------------------------------------------------------------
  group('管理テーブルをブラウザから書けない', () {
    test('SELECT ポリシーだけを作る', () {
      // `select ... for update skip locked`（行ロック）を拾わないよう、
      // **create policy 宣言の中だけ**を見る。
      final kinds = RegExp(r'create policy "[^"]+" on [\w.]+ for (\w+)')
          .allMatches(flat)
          .map((m) => m.group(1))
          .toSet();
      expect(kinds, isNotEmpty);
      expect(kinds.difference({'select'}), isEmpty,
          reason: 'SELECT 以外のポリシーがある: $kinds');
    });

    test('全テーブルで RLS を有効化する', () {
      for (final table in billingTables) {
        expect(
          flat.contains('alter table public.$table enable row level security'),
          isTrue,
          reason: table,
        );
      }
    });

    test('全テーブルを public / anon / authenticated から revoke する', () {
      for (final table in billingTables) {
        expect(
          flat.contains(
              'revoke all on table public.$table from public, anon, authenticated'),
          isTrue,
          reason: table,
        );
      }
    });

    test('authenticated へ insert / update / delete を grant しない', () {
      for (final table in billingTables) {
        for (final action in ['insert', 'update', 'delete']) {
          expect(
            RegExp('grant [^;]*$action[^;]*on table public\\.$table'
                    '[^;]*to authenticated')
                .hasMatch(flat),
            isFalse,
            reason: '$table / $action',
          );
        }
      }
    });

    test('anon へ grant しない', () {
      expect(RegExp(r'grant [^;]*to anon').hasMatch(flat), isFalse);
    });

    test('すべての関数が set search_path = public を持つ', () {
      final definers = RegExp(
              r'create or replace function public\.\w+\([\s\S]*?\n(as )?\$\$')
          .allMatches(sql)
          .map((m) => m.group(0)!)
          .where((body) => body.contains('security definer'));
      expect(definers, isNotEmpty);
      for (final body in definers) {
        expect(body.contains('set search_path = public'), isTrue,
            reason: body.split('\n').first);
      }
    });

    test('すべての関数を public, anon から revoke する', () {
      final names = RegExp(r'create or replace function public\.(\w+)\(')
          .allMatches(sql)
          .map((m) => m.group(1)!)
          .toSet();
      expect(names, isNotEmpty);
      for (final name in names) {
        expect(flat.contains('revoke all on function public.$name('), isTrue,
            reason: name);
      }
    });

    test('内部ヘルパーを authenticated へ grant しない', () {
      for (final name in [
        'claim_revenuecat_webhook_event',
        'complete_revenuecat_webhook_event',
        'billing_require',
        'billing_resolve_user',
        'billing_difference_codes',
        'billing_customer_snapshot',
        'generate_billing_customer_ref',
        'ensure_billing_customer_ref',
        'generate_refund_public_id',
        'refund_fetch_locked',
        'refund_apply_transition',
        'start_ops_reconciliation_run',
        'complete_ops_reconciliation_run',
      ]) {
        final grants =
            RegExp('grant execute on function public\\.$name\\([^;]*;')
                .allMatches(flat)
                .map((m) => m.group(0)!)
                .join('\n');
        expect(grants.contains('to authenticated'), isFalse, reason: name);
        expect(grants.contains('to service_role'), isTrue, reason: name);
      }
    });

    test('新しい Permission を 3 つ追加している', () {
      for (final key in [
        'billing.reconcile',
        'refund.request',
        'refund.complete',
      ]) {
        expect(sql.contains("'$key'"), isTrue, reason: key);
      }
    });

    test('書き込み RPC が Permission を確認する', () {
      for (final entry in <String, String>{
        'create_ops_refund_request': 'refund.request',
        'submit_ops_refund_request': 'refund.request',
        'approve_ops_refund_request': 'refund.approve',
        'reject_ops_refund_request': 'refund.approve',
        'mark_ops_refund_external_action': 'refund.complete',
        'complete_ops_refund_request': 'refund.complete',
        'cancel_ops_refund_request': 'refund.request',
        'start_ops_reconciliation_run': 'billing.reconcile',
      }.entries) {
        final body = RegExp('create or replace function public.${entry.key}\\('
                r'[\s\S]*?\n\$\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: entry.key);
        expect(body!.contains("billing_require('${entry.value}')"), isTrue,
            reason: entry.key);
      }
    });

    test('AAL2 は has_admin_permission に集約されている（0028）', () {
      final base =
          readSourceSync('supabase/migrations/0028_ops_admin_rbac_audit.sql');
      expect(base.contains("auth.jwt() ->> 'aal'"), isTrue);
      expect(base.contains("'aal2'"), isTrue);
    });
  });

  // ------------------------------------------------------------
  // 返金ワークフロー
  // ------------------------------------------------------------
  group('返金の自己承認を禁止する', () {
    test('CHECK 制約で申請者 ≠ 承認者を担保する', () {
      expect(
        flat.contains(
            'check (reviewed_by is null or reviewed_by <> requested_by)'),
        isTrue,
      );
    });

    test('承認 RPC が申請者本人を弾く', () {
      final body = RegExp(
              r'create or replace function public\.approve_ops_refund_request\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('v_row.requested_by = auth.uid()'), isTrue);
      expect(body.contains('OPS_REFUND_SELF_APPROVAL_FORBIDDEN'), isTrue);
    });

    test('却下 RPC も申請者本人を弾く', () {
      final body = RegExp(
              r'create or replace function public\.reject_ops_refund_request\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('OPS_REFUND_SELF_APPROVAL_FORBIDDEN'), isTrue);
    });
  });

  group('返金は自動実行しない', () {
    test('ストア返金 API を呼ばない', () {
      // `refund_followup`（理由コード）や `OPS_REFUND_UNEXPECTED`（エラーコード）は
      // 返金の実行ではない。**返金を実行する外部 API 呼び出しが無いこと**を見る。
      for (final fn in [reconcileFn, webhookFn]) {
        for (final ng in const [
          'refundPurchase',
          'refunds',
          '/refund',
          'androidpublisher',
          'refundSubscription',
          'issueRefund',
        ]) {
          expect(fn.contains(ng), isFalse, reason: ng);
        }
        // RevenueCat へは購読状態の参照だけ。
        final urls = RegExp(r'https://api\.revenuecat\.com[^`"\s]*')
            .allMatches(fn)
            .map((m) => m.group(0)!);
        for (final url in urls) {
          expect(url.contains('refund'), isFalse, reason: url);
        }
      }
      expect(sql.contains('api.storekit'), isFalse);
      expect(sql.contains('androidpublisher'), isFalse);
    });

    test('完了 RPC が plan を変更しない', () {
      final body = RegExp(
              r'create or replace function public\.complete_ops_refund_request\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('public.users'), isFalse);
      expect(body.contains('apply_revenuecat_subscription'), isFalse);
      expect(body.contains('plan'), isFalse);
    });

    test('状態遷移表が DB で固定されている', () {
      expect(
        sql.contains(
            'create or replace function public.refund_transition_allowed'),
        isTrue,
      );
      expect(
          flat.contains("when 'draft' then p_to in "
              "('pending_review', 'cancelled')"),
          isTrue);
    });

    test('却下・完了・取消が終端', () {
      final body = RegExp(
              r'create or replace function public\.refund_transition_allowed\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('else false'), isTrue);
    });

    test('Optimistic Lock が全書き込みに効く', () {
      expect(sql.contains('OPS_BILLING_VERSION_CONFLICT'), isTrue);
      expect(sql.contains("errcode = '40001'"), isTrue);
      for (final name in [
        'submit_ops_refund_request',
        'approve_ops_refund_request',
        'reject_ops_refund_request',
        'mark_ops_refund_external_action',
        'complete_ops_refund_request',
        'cancel_ops_refund_request',
      ]) {
        final body = RegExp('create or replace function public.$name\\('
                r'[\s\S]*?\n\$\$;')
            .firstMatch(sql)!
            .group(0)!;
        expect(body.contains('p_expected_version'), isTrue, reason: name);
      }
    });
  });

  group('返金テーブルに秘密情報を保存しない', () {
    final table =
        RegExp(r'create table if not exists public\.billing_refund_requests'
                r'\s*\([\s\S]*?\n\);')
            .firstMatch(sql)
            ?.group(0);

    test('テーブル定義が見つかる', () {
      expect(table, isNotNull);
    });

    test('金額・通貨の列が無い', () {
      for (final banned in ['amount', 'currency', 'price', 'total']) {
        expect(table!.contains(banned), isFalse, reason: banned);
      }
    });

    test('Receipt・注文 ID 全文の列が無い', () {
      for (final banned in ['receipt', 'order_id', 'transaction_id']) {
        expect(table!.contains(banned), isFalse, reason: banned);
      }
    });

    test('メールの列が無い', () {
      expect(table!.contains('email'), isFalse);
    });

    test('マスク済み参照の形式が固定されている', () {
      expect(
        flat.contains(r"check (external_reference_masked is null or "
            r"external_reference_masked ~ '^[A-Za-z0-9*\-]{1,24}$')"),
        isTrue,
      );
    });

    test('メモが 500 文字以内', () {
      expect(
        flat.contains(
            'check (reason_note is null or length(reason_note) <= 500)'),
        isTrue,
      );
    });

    test('Ticket は ID 参照のみ（本文をコピーしない）', () {
      final body = RegExp(
              r'create or replace function public\.create_ops_refund_request\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('support_tickets'), isTrue);
      expect(body.contains('t.subject'), isFalse);
      expect(body.contains('body'), isFalse);
      expect(body.contains('contact_email'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // Reconciliation
  // ------------------------------------------------------------
  group('再同期の安全性', () {
    test('Rate Limit が DB 側にある', () {
      final body = RegExp(
              r'create or replace function public\.start_ops_reconciliation_run\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("interval '5 minutes'"), isTrue);
      expect(body.contains("interval '1 hour'"), isTrue);
      expect(body.contains("interval '1 day'"), isTrue);
      expect(body.contains('OPS_BILLING_RECONCILE_RATE_LIMITED'), isTrue);
    });

    test('preview は Rate Limit の対象外', () {
      final body = RegExp(
              r'create or replace function public\.start_ops_reconciliation_run\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('coalesce(p_preview_only, false) = false'), isTrue);
    });

    test('idempotency_key で冪等', () {
      expect(
        flat.contains('create unique index if not exists '
            'billing_reconciliation_idempotency_idx'),
        isTrue,
      );
    });

    test('preview では apply しない', () {
      expect(reconcileFn.contains('if (!previewOnly && norm.hasSubscription)'),
          isTrue);
    });

    test('Provider 応答全文を返さない・保存しない', () {
      expect(reconcileFn.contains('data.subscriber,'), isTrue); // 正規化に使うのみ
      expect(reconcileFn.contains('JSON.stringify(data)'), isFalse);
      expect(reconcileFn.contains('rawResponse'), isFalse);
      expect(
        flat.contains(r"check (provider_result_code is null or "
            r"provider_result_code ~ '^[a-z][a-z0-9_]{0,39}$')"),
        isTrue,
      );
    });

    test('Receipt / Secret を返さない', () {
      expect(reconcileFn.contains('receipt'), isFalse);
      expect(reconcileFn.contains('secretKey,'), isFalse);
      expect(reconcileFn.contains('REVENUECAT_SECRET_API_KEY'), isTrue);
    });

    test('ログに User ID・応答全文を出さない', () {
      final logs = RegExp(r'console\.(log|info|warn|error)\([\s\S]*?\);')
          .allMatches(reconcileFn)
          .map((m) => m.group(0)!)
          .join('\n');
      expect(logs.contains('userId'), isFalse);
      expect(logs.contains('customerRef'), isFalse);
      expect(logs.contains('data'), isFalse);
    });
  });

  group('customer_ref の扱い', () {
    test('形式が CUS-[0-9A-Z]{10}', () {
      expect(
        flat.contains(r"check (customer_ref ~ '^CUS-[0-9A-Z]{10}$')"),
        isTrue,
      );
    });

    test('ランダム生成（メール・UUID 由来でない）', () {
      final body = RegExp(
              r'create or replace function public\.generate_billing_customer_ref\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('random()'), isTrue);
      expect(body.contains('email'), isFalse);
      expect(body.contains('user_id'), isFalse);
    });

    test('Webhook 一覧が raw app_user_id を返さない', () {
      final body = RegExp(
              r'create or replace function public\.get_ops_billing_webhook_events\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('"customerRef"'), isTrue);
      expect(body.contains('e.app_user_id as'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // 監査
  // ------------------------------------------------------------
  group('監査ログに秘密情報を保存しない', () {
    test('log_admin_audit へ本文・メール・Receipt を渡さない', () {
      final calls = RegExp(r'perform public\.log_admin_audit\([\s\S]*?\);')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      expect(calls, isNotEmpty);
      for (final call in calls) {
        // `coalesce(length(p_reason_note), 0)` のような長さだけは許す。
        expect(passesRawArgument(call, 'p_reason_note'), isFalse,
            reason: 'p_reason_note を素で渡している: $call');
        expect(call.contains('receipt'), isFalse, reason: call);
        expect(call.contains('email'), isFalse, reason: call);
        expect(call.contains('p_masked_reference'), isFalse, reason: call);
      }
    });

    test('メモは文字数だけを記録する', () {
      expect(sql.contains("'noteLength', coalesce(length(p_reason_note), 0)"),
          isTrue);
    });

    test('監査 Action が定義どおり', () {
      for (final action in [
        'billing.reconcile_previewed',
        'billing.reconcile_requested',
        'billing.reconcile_completed',
        'billing.reconcile_failed',
        'refund.request_created',
        'refund.request_submitted',
        'refund.approved',
        'refund.rejected',
        'refund.external_action_marked',
        'refund.completed',
        'refund.cancelled',
      ]) {
        expect(sql.contains("'$action'"), isTrue, reason: action);
      }
    });
  });

  // ------------------------------------------------------------
  // Flutter（維持の確認）
  // ------------------------------------------------------------
  group('Flutter の課金導線を壊していない', () {
    test('購入後に Supabase の plan を確認する経路が残っている', () {
      expect(syncFn.contains('apply_revenuecat_subscription'), isTrue);
      final repo = readSourceSync(
          'lib/data/repositories/subscription_sync_repository.dart');
      expect(repo.contains('sync-revenuecat-subscription'), isTrue);
    });

    test('サブスクリプション管理 URL が残っている', () {
      final settings =
          readSourceSync('lib/features/settings/screens/settings_screen.dart');
      expect(settings.contains('サブスクリプションを管理'), isTrue);
    });

    test('アプリから plan を変更する経路が無い', () {
      // 分析イベントの `properties: {'plan': id}` や
      // 新規行作成時の既定値 `'plan': 'free'`（0014 の trigger が
      // authenticated からの plan **変更**を拒否する）は対象外。
      // 見るのは「アプリから plan を書き換える経路」だけ。
      // プロフィール項目の更新（display_name など）は正当な機能なので、
      // `users` の update そのものは禁止しない。
      // 見るのは **plan / is_premium を書き換える経路**だけ。
      final updateCall = RegExp(r'\.(update|upsert)\(\{[\s\S]*?\}\)');
      final insertCall = RegExp(r'\.insert\(\{[\s\S]*?\}\)');
      for (final file in dartSources('lib')) {
        for (final call in updateCall.allMatches(file.source)) {
          expect(call.group(0)!.contains("'plan'"), isFalse,
              reason: '${file.path} が plan を更新している');
          expect(call.group(0)!.contains("'is_premium'"), isFalse,
              reason: '${file.path} が is_premium を更新している');
        }
        // 新規行の作成だけは既定値 `free` を明示してよい（昇格ではない）。
        for (final call in insertCall.allMatches(file.source)) {
          final body = call.group(0)!;
          if (!body.contains("'plan'")) continue;
          expect(body.contains("'plan': 'free'"), isTrue,
              reason: '${file.path} が free 以外の plan を作成している');
          expect(body.contains("'is_premium'"), isFalse, reason: file.path);
        }
        // premium へ引き上げる値をアプリ側に書かない。
        expect(file.source.contains("'plan': 'premium'"), isFalse,
            reason: file.path);
      }
      // 最終的な担保は DB トリガ（0014）。
      expect(baseSql.contains('prevent_user_billing_fields_update'), isFalse,
          reason: '0014 で定義しているため 0022 には無い');
      final hardening = readSourceSync(
          'supabase/migrations/0014_billing_security_hardening.sql');
      expect(hardening.contains('plan cannot be updated by client'), isTrue);
      expect(
          hardening.contains('is_premium cannot be updated by client'), isTrue);
    });

    test('Receipt / 注文 ID を表示しない', () {
      for (final file in dartSources('lib')) {
        for (final banned in ['orderId', 'transactionId', 'receiptData']) {
          expect(file.source.contains(banned), isFalse,
              reason: '${file.path} / $banned');
        }
      }
    });

    test('Flutter に課金管理画面を追加していない', () {
      final router = readSourceSync('lib/core/router/route_names.dart');
      expect(router.contains('billing'), isFalse);
      expect(router.contains('refund'), isFalse);
    });

    test('返金について断定しない', () {
      final faq = readSourceSync('assets/faq/faq_snapshot_ja.json');
      expect(faq.contains('必ず返金'), isFalse);
      expect(faq.contains('CLOSETTAが直接返金'), isFalse);
      expect(faq.contains('即時にPremiumが解除'), isFalse);
      // 「各ストアが判断する」旨は維持する。
      expect(faq.contains('返金可否をお約束できません'), isTrue);
    });
  });
}
