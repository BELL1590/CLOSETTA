import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-3.1：問い合わせ未読・返信通知 Outbox のセキュリティを
/// ソース検査で担保する。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  final sql = readSourceSync(
      'supabase/migrations/0033_support_ticket_notifications.sql');
  final ticketSql =
      readSourceSync('supabase/migrations/0032_ops_support_tickets.sql');
  final rbacSql =
      readSourceSync('supabase/migrations/0028_ops_admin_rbac_audit.sql');
  final workerFn = readSourceSync(
      'supabase/functions/process-support-ticket-notifications/index.ts');
  final markReadFn =
      readSourceSync('supabase/functions/mark-support-ticket-read/index.ts');
  final unreadFn =
      readSourceSync('supabase/functions/get-support-unread-summary/index.ts');
  final senderFn =
      readSourceSync('supabase/functions/send-notification-jobs/index.ts');

  final validator =
      readSourceSync('lib/domain/services/push/push_route_validator.dart');
  final repository =
      readSourceSync('lib/data/repositories/support_ticket_repository.dart');
  final providers =
      readSourceSync('lib/features/support/providers/support_providers.dart');
  final detailScreen = readSourceSync(
      'lib/features/support/screens/support_ticket_detail_screen.dart');
  final listScreen = readSourceSync(
      'lib/features/support/screens/support_ticket_list_screen.dart');
  final settingsScreen =
      readSourceSync('lib/features/settings/screens/settings_screen.dart');
  final settingsSection = readSourceSync(
      'lib/features/settings/widgets/notification_settings_section.dart');

  final flat = sql.replaceAll(RegExp(r'\s+'), ' ');

  final newTables = <String>[
    'support_ticket_read_states',
    'support_ticket_notification_outbox',
  ];

  // ------------------------------------------------------------
  // RLS / 権限
  // ------------------------------------------------------------
  group('新しいテーブルをブラウザから読み書きできない', () {
    test('ポリシーを 1 つも作らない', () {
      // `before update on public.<table> for each row`（trigger）を
      // 拾わないよう、**create policy 宣言だけ**を見る。
      final policies = RegExp(r'create policy "[^"]+" on ([\w.]+)')
          .allMatches(flat)
          .map((m) => m.group(1)!)
          .toSet();
      for (final table in newTables) {
        expect(flat.contains('create policy "$table'), isFalse, reason: table);
        expect(policies.contains('public.$table'), isFalse, reason: table);
      }
    });

    test('RLS を有効化する', () {
      for (final table in newTables) {
        expect(
          flat.contains('alter table public.$table enable row level security'),
          isTrue,
          reason: table,
        );
      }
    });

    test('public / anon / authenticated から revoke する', () {
      for (final table in newTables) {
        expect(
          flat.contains(
              'revoke all on table public.$table from public, anon, authenticated'),
          isTrue,
          reason: table,
        );
      }
    });

    test('authenticated へ grant しない（service_role のみ）', () {
      for (final table in newTables) {
        expect(
          RegExp('grant [^;]*on table public\\.$table[^;]*to authenticated')
              .hasMatch(flat),
          isFalse,
          reason: table,
        );
        expect(
          RegExp('grant [^;]*on table public\\.$table[^;]*to service_role')
              .hasMatch(flat),
          isTrue,
          reason: table,
        );
      }
    });

    test('anon へ grant しない', () {
      expect(RegExp(r'grant [^;]*to anon').hasMatch(flat), isFalse);
    });
  });

  group('security definer の作法', () {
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

    test('アプリ向け RPC を authenticated へ grant しない', () {
      for (final name in [
        'mark_support_ticket_read',
        'get_user_support_unread_summary',
        'get_guest_ticket_unread_count',
        'support_ticket_assert_viewer',
        'support_ticket_apply_read_state',
        'enqueue_support_reply_notification',
        'claim_support_ticket_notification_outbox',
        'complete_support_ticket_notification',
        'enqueue_support_reply_push_job',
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

    test('Ops 向け RPC が Permission を内部で確認する', () {
      for (final name in [
        'get_ops_ticket_notification_detail',
        'mark_ops_ticket_read',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: name);
        expect(body!.contains("ticket_require('ticket.read')"), isTrue,
            reason: name);
      }
      // 集計 2 種は SQL 関数のため has_admin_permission を直接呼ぶ。
      expect(
        sql.contains("has_admin_permission('ticket.read')"),
        isTrue,
      );
    });

    test('billing のカテゴリ範囲が一覧集計にも効く', () {
      final body = RegExp(
              r'create or replace function public\.get_ops_ticket_notification_states\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains('ticket_category_allowed'), isTrue);
    });
  });

  // ------------------------------------------------------------
  // Outbox に秘密情報を保存しない
  // ------------------------------------------------------------
  group('Outbox に本文・Token・メールを保存しない', () {
    final table = RegExp(
            r'create table if not exists public\.support_ticket_notification_outbox'
            r'\s*\([\s\S]*?\n\);')
        .firstMatch(sql)
        ?.group(0);

    test('テーブル定義が見つかる', () {
      expect(table, isNotNull);
    });

    test('本文の列が無い', () {
      expect(table!.contains(' body '), isFalse);
      expect(table.contains('body text'), isFalse);
      expect(table.contains('subject'), isFalse);
    });

    test('Push Token の列が無い', () {
      expect(table!.contains('token'), isFalse);
      expect(table.contains('fcm'), isFalse);
    });

    test('メールの列が無い', () {
      expect(table!.contains('email') && !table.contains('email_pending'),
          isFalse);
      expect(table.contains('contact_email'), isFalse);
    });

    test('error_code が短い固定コードに限定される', () {
      expect(
        flat.contains(
            r"check (error_code is null or error_code ~ '^[A-Z][A-Z0-9_]{0,39}$')"),
        isTrue,
      );
    });

    test('dedupe_key が unique', () {
      expect(flat.contains('dedupe_key text unique not null'), isTrue);
    });

    test('dedupe_key が Ticket・Message・Channel から決まる', () {
      final fn = RegExp(
              r'create or replace function public\.support_notification_dedupe_key\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('p_ticket_id'), isTrue);
      expect(fn.contains('p_message_id'), isTrue);
      expect(fn.contains('p_channel'), isTrue);
    });

    test('recipient_kind / channel / status が allowlist 化されている', () {
      expect(
        flat.contains(
            "check (recipient_kind in ('authenticated_user', 'guest'))"),
        isTrue,
      );
      expect(
        flat.contains("check (channel in ('push', 'email_pending', 'none'))"),
        isTrue,
      );
      expect(flat.contains("check (notification_type in ('support_reply'))"),
          isTrue);
    });

    test('Guest に recipient_user_id を持たせない', () {
      expect(
        flat.contains(
            "check (recipient_kind <> 'guest' or recipient_user_id is null)"),
        isTrue,
      );
    });
  });

  // ------------------------------------------------------------
  // 返信と同一 Transaction
  // ------------------------------------------------------------
  group('返信と Outbox が同一 Transaction', () {
    final reply =
        RegExp(r'create or replace function public\.post_ops_ticket_reply\('
                r'[\s\S]*?\n\$\$;')
            .firstMatch(sql)
            ?.group(0);

    test('0033 が返信 RPC を差し替えている', () {
      expect(reply, isNotNull);
    });

    test('Message INSERT と Outbox INSERT が同じ関数の中にある', () {
      expect(reply!.contains('insert into public.support_ticket_messages'),
          isTrue);
      expect(reply.contains('enqueue_support_reply_notification'), isTrue);
    });

    test('返信 RPC の中で Push を直接送らない', () {
      expect(reply!.contains('fcm'), isFalse);
      expect(reply.contains('http'), isFalse);
      expect(reply.contains('net.http_post'), isFalse);
      expect(reply.contains('pg_net'), isFalse);
    });

    test('二重送信では Outbox を作らない', () {
      // 部分 UNIQUE index に合わせて述語つきで書いている。
      expect(
        flattenWhitespace(reply!).contains('on conflict '
            '(ticket_id, client_message_id) '
            'where client_message_id is not null do nothing'),
        isTrue,
      );
      final duplicateBranch = reply.substring(
        reply.indexOf('if v_message_id is null then'),
        reply.indexOf('v_first :='),
      );
      expect(duplicateBranch.contains('enqueue_support_reply_notification'),
          isFalse);
    });

    test('Outbox の作成が冪等（on conflict do nothing）', () {
      final fn = RegExp(
              r'create or replace function public\.enqueue_support_reply_notification\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('on conflict (dedupe_key) do nothing'), isTrue);
    });

    test('0032 の返信 RPC を書き換えていない（0033 で差し替える）', () {
      expect(ticketSql.contains('enqueue_support_reply_notification'), isFalse);
      expect(ticketSql.contains('support_ticket_notification_outbox'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // Worker
  // ------------------------------------------------------------
  group('Outbox Worker', () {
    test('Cron 専用 Secret を検証する', () {
      expect(workerFn.contains('SUPPORT_NOTIFICATION_CRON_TOKEN'), isTrue);
      expect(workerFn.contains('x-support-notification-token'), isTrue);
      expect(
          workerFn.contains('return json({ error: "認証が必要です" }, 401)'), isTrue);
    });

    test('claim が skip locked を使う', () {
      final fn = RegExp(
              r'create or replace function public\.claim_support_ticket_notification_outbox\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('for update skip locked'), isTrue);
      expect(fn.contains("status in ('pending', 'retry')"), isTrue);
      expect(fn.contains('next_attempt_at is null or next_attempt_at <= now()'),
          isTrue);
    });

    test('Guest を sent にしない（skipped + 固定コード）', () {
      expect(workerFn.contains('GUEST_NOTIFICATION_UNAVAILABLE'), isTrue);
      final start =
          workerFn.indexOf('if (row.recipient_kind !== "authenticated_user"');
      expect(start, greaterThan(-1));
      // helper 内にも同じ rpc 呼び出しがあるため、**分岐より後ろ**を探す。
      final end = workerFn.indexOf(
        'const { data, error } = await service.rpc(',
        start,
      );
      expect(end, greaterThan(start));
      final guestBranch = workerFn.substring(start, end);
      expect(guestBranch.contains('"sent"'), isFalse);
    });

    test('Worker が Push を直接送らない', () {
      expect(workerFn.contains('fcm.googleapis.com'), isFalse);
      expect(workerFn.contains('device_push_tokens'), isFalse);
      expect(workerFn.contains('messages:send'), isFalse);
    });

    test('Retry が 1 / 5 / 30 / 120 分', () {
      final fn = RegExp(
              r'create or replace function public\.support_notification_backoff_minutes\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      // 最後の段は `else 120`。`then` / `else` どちらでも良い。
      for (final minutes in ['1', '5', '30', '120']) {
        expect(RegExp('(then|else) $minutes\\b').hasMatch(fn), isTrue,
            reason: minutes);
      }
    });

    test('最大試行回数が固定されている', () {
      expect(sql.contains('v_max_attempts constant integer := 4'), isTrue);
    });

    test('エラー全文を保存しない（固定コードのみ）', () {
      final fn = RegExp(
              r'create or replace function public\.complete_support_ticket_notification\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains(r"p_error_code !~ '^[A-Z][A-Z0-9_]{0,39}$'"), isTrue);
    });

    test('ログに Token・本文・User ID を出さない', () {
      final logs = RegExp(r'console\.(log|info|warn|error)\([\s\S]*?\);')
          .allMatches(workerFn)
          .map((m) => m.group(0)!)
          .join('\n');
      expect(logs.toLowerCase().contains('token'), isFalse);
      expect(logs.toLowerCase().contains('body'), isFalse);
      expect(logs.contains('user_id'), isFalse);
      expect(logs.contains('ticket_id'), isFalse);
    });

    test('単一ファイル（../_shared を import しない）', () {
      for (final fn in [workerFn, markReadFn, unreadFn]) {
        expect(fn.contains('../_shared'), isFalse);
      }
    });

    test('service_role key をハードコードしない', () {
      for (final fn in [workerFn, markReadFn, unreadFn]) {
        expect(fn.contains('SUPABASE_SERVICE_ROLE_KEY'), isTrue);
        expect(RegExp(r'eyJ[A-Za-z0-9_-]{10,}').hasMatch(fn), isFalse);
      }
    });
  });

  // ------------------------------------------------------------
  // Push Job
  // ------------------------------------------------------------
  group('notification_jobs への投入', () {
    final fn = RegExp(
            r'create or replace function public\.enqueue_support_reply_push_job\('
            r'[\s\S]*?\n\$\$;')
        .firstMatch(sql)
        ?.group(0);

    test('support_reply を CHECK に追加している', () {
      expect(
        flat.contains("check (notification_type in ('daily_outfit_reminder', "
            "'wear_log_reminder', 'admin_broadcast', 'support_reply'))"),
        isTrue,
      );
    });

    test('route が固定の /support/tickets', () {
      expect(fn!.contains("'/support/tickets'"), isTrue);
    });

    test('route_params に Ticket ID を入れない', () {
      expect(fn!.contains("'{}'::jsonb"), isTrue);
      expect(fn.contains('ticket_public_id'), isFalse);
      expect(fn.contains('ticketId'), isFalse);
    });

    test('title / body に返信本文・受付番号を入れない', () {
      expect(fn!.contains('CLOSETTAサポートから返信があります'), isTrue);
      expect(fn.contains('お問い合わせへの返信をご確認ください'), isTrue);
      expect(fn.contains('v_row.body'), isFalse);
      expect(fn.contains('public_id'), isFalse);
    });

    test('Job の投入が冪等', () {
      expect(fn!.contains('on conflict (dedupe_key) do nothing'), isTrue);
    });

    test('Guest には Job を作らない', () {
      expect(fn!.contains("recipient_kind <> 'authenticated_user'"), isTrue);
      expect(fn.contains('NOT_PUSHABLE'), isTrue);
    });

    test('送信側が support_reply_enabled を確認する', () {
      expect(senderFn.contains('support_reply_enabled'), isTrue);
      expect(senderFn.contains('"support_reply"'), isTrue);
    });

    test('通知設定の既定が ON', () {
      expect(
        flat.contains(
            'add column if not exists support_reply_enabled boolean not null default true'),
        isTrue,
      );
    });
  });

  // ------------------------------------------------------------
  // 未読
  // ------------------------------------------------------------
  group('未読判定', () {
    test('内部メモを未読件数へ含めない', () {
      final fn = RegExp(
              r'create or replace function public\.support_ticket_unread_count\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('support_ticket_internal_notes'), isFalse);
      expect(fn.contains('support_ticket_messages'), isTrue);
      expect(fn.contains('is_visible_to_user'), isTrue);
    });

    test('viewer によって数える相手が入れ替わる', () {
      final fn = RegExp(
              r'create or replace function public\.support_ticket_unread_count\('
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains("when p_viewer_type = 'admin'"), isTrue);
      expect(fn.contains("then 'user' else 'admin' end"), isTrue);
    });

    test('read state が無ければ全件未読（epoch 基準）', () {
      expect(sql.contains("'epoch'::timestamptz"), isTrue);
    });

    test('既読位置を巻き戻さない', () {
      expect(sql.contains('greatest(last_read_at'), isTrue);
    });

    test('他 Ticket の message_id を拒否する', () {
      final fn = RegExp(
              r'create or replace function public\.support_ticket_apply_read_state\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('and m.ticket_id = p_ticket_id'), isTrue);
      expect(fn.contains('TICKET_BAD_REQUEST'), isTrue);
    });

    test('viewer_type ごとの必須列が CHECK されている', () {
      expect(
        flat.contains(
            "check (viewer_type <> 'user' or viewer_user_id is not null)"),
        isTrue,
      );
      expect(
        flat.contains("check (viewer_type <> 'guest' "
            'or viewer_installation_id is not null)'),
        isTrue,
      );
    });

    test('同一 Ticket・Viewer が 1 行に保たれる', () {
      expect(
          flat.contains('create unique index if not exists '
              'support_ticket_read_states_user_key'),
          isTrue);
      expect(
          flat.contains('create unique index if not exists '
              'support_ticket_read_states_guest_key'),
          isTrue);
    });
  });

  group('既読化 API', () {
    test('body の userId を受け取らない', () {
      for (final fn in [markReadFn, unreadFn]) {
        expect(fn.contains('payload.userId'), isFalse);
        expect(fn.contains('body.userId'), isFalse);
      }
    });

    test('JWT から user を解決する', () {
      for (final fn in [markReadFn, unreadFn]) {
        expect(fn.contains('auth.getUser'), isTrue);
      }
    });

    test('Guest Token をヘッダで受け取る（Query に入れない）', () {
      expect(markReadFn.contains('x-ticket-access-token'), isTrue);
      expect(markReadFn.contains('searchParams'), isFalse);
    });

    test('public_id だけでは既読化できない', () {
      expect(
        markReadFn.contains('if (userId === null && tokenHash === null)'),
        isTrue,
      );
      final fn = RegExp(
              r'create or replace function public\.mark_support_ticket_read\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('support_ticket_assert_viewer'), isTrue);
    });

    test('Guest の installation は Ticket 側の値を優先する', () {
      final fn = RegExp(
              r'create or replace function public\.mark_support_ticket_read\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(
        fn.contains('coalesce(v_ticket.installation_id, p_installation_id)'),
        isTrue,
      );
    });

    test('存在と権限を区別しない', () {
      expect(markReadFn.contains('TICKET_NOT_FOUND'), isTrue);
      expect(sql.contains("raise exception 'ticket access denied'"), isTrue);
    });
  });

  // ------------------------------------------------------------
  // Flutter
  // ------------------------------------------------------------
  group('Flutter Push allowlist', () {
    test('support_reply だけを type に追加している', () {
      expect(validator.contains("'support_reply',"), isTrue);
      final types = RegExp(r'kPushTypeAllowlist = \{([\s\S]*?)\};')
          .firstMatch(validator)!
          .group(1)!;
      final entries = RegExp(r"'([a-z_]+)'")
          .allMatches(types)
          .map((m) => m.group(1)!)
          .toSet();
      expect(entries, {
        'daily_outfit_reminder',
        'wear_log_reminder',
        'admin_test',
        'admin_broadcast',
        'support_reply',
      });
    });

    test('Route allowlist に固定の問い合わせ履歴だけを追加している', () {
      final routes = RegExp(r'kPushRouteAllowlist = \{([\s\S]*?)\};')
          .firstMatch(validator)!
          .group(1)!;
      expect(routes.contains('RouteNames.supportTickets'), isTrue);
      // Ticket ID 付き・作成画面は入れない。
      expect(routes.contains('supportTicketDetail'), isFalse);
      expect(routes.contains('supportTicketNew'), isFalse);
    });

    test('Route を動的に組み立てない', () {
      expect(validator.contains(r'$'), isFalse);
      expect(validator.contains('startsWith'), isFalse);
      expect(validator.contains('contains('), isTrue); // Set.contains のみ
    });
  });

  group('Flutter 未読 UI', () {
    test('既読化は Thread 表示成功後に行う', () {
      expect(detailScreen.contains('addPostFrameCallback'), isTrue);
      expect(detailScreen.contains('_markReadAfterDisplay'), isTrue);
      // error / loading の分岐からは呼ばない。
      final errorBranch = detailScreen.substring(
        detailScreen.indexOf('loading: () =>'),
        detailScreen.indexOf('data: (thread)'),
      );
      expect(errorBranch.contains('_markReadAfterDisplay'), isFalse);
    });

    test('未読 0 のときは既読 API を呼ばない', () {
      expect(
        detailScreen.contains('if (thread.unreadCount <= 0) return;'),
        isTrue,
      );
    });

    test('取得失敗時に 0 と断定しない', () {
      expect(repository.contains('SupportUnreadSummary.tryParse'), isTrue);
      expect(settingsScreen.contains('orElse: () => null'), isTrue);
    });

    test('Foreground 復帰の再取得間隔が 60 秒', () {
      expect(
        providers.contains(
            'const Duration supportUnreadRefreshInterval = Duration(seconds: 60)'),
        isTrue,
      );
      expect(settingsScreen.contains('shouldRefreshSupportUnread'), isTrue);
      expect(settingsScreen.contains('AppLifecycleState.resumed'), isTrue);
    });

    test('Badge は 0 件で出さない', () {
      expect(settingsScreen.contains('summary.totalUnread > 0'), isTrue);
    });

    test('一覧の未読を色だけで示さない', () {
      expect(listScreen.contains('新着'), isTrue);
      expect(listScreen.contains('ticket.unreadCount'), isTrue);
    });

    test('Guest Token を既読化 API へ本文で渡さない（ヘッダのみ）', () {
      final markRead = repository.substring(
        repository.indexOf('Future<bool> markRead('),
        repository.indexOf('Future<SupportUnreadSummary?> fetchUnreadSummary('),
      );
      expect(markRead.contains('_accessHeaders'), isTrue);
      expect(markRead.contains("'accessToken'"), isFalse);
    });

    test('通知設定に「サポートからの返信」がある', () {
      expect(settingsSection.contains('サポートからの返信'), isTrue);
      expect(settingsSection.contains('supportReplyEnabled'), isTrue);
    });

    test('画面が Ticket 管理テーブルを直接参照しない', () {
      for (final source in [detailScreen, listScreen, repository]) {
        for (final table in [
          'support_ticket_read_states',
          'support_ticket_notification_outbox',
          'notification_jobs',
        ]) {
          expect(source.contains(table), isFalse, reason: table);
        }
      }
    });
  });

  // ------------------------------------------------------------
  // 監査
  // ------------------------------------------------------------
  group('監査ログ', () {
    test('通知作成が監査に残る', () {
      expect(sql.contains("'ticket.notification_queued'"), isTrue);
    });

    test('監査ログへ本文・メール・Token を渡さない', () {
      final calls = RegExp(r'perform public\.log_admin_audit\([\s\S]*?\);')
          .allMatches(sql)
          .map((m) => m.group(0)!);
      expect(calls, isNotEmpty);
      for (final call in calls) {
        // `length(p_body)` のように長さだけを渡すのは許す。
        expect(passesRawArgument(call, 'p_body'), isFalse,
            reason: 'p_body を素で渡している: $call');
        expect(call.contains("'body'"), isFalse, reason: call);
        expect(call.contains('contact_email'), isFalse, reason: call);
        expect(call.contains('token'), isFalse, reason: call);
      }
    });

    test('利用者の既読化を監査ログへ入れない', () {
      final fn = RegExp(
              r'create or replace function public\.mark_support_ticket_read\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(fn.contains('log_admin_audit'), isFalse);
    });

    test('Ops の既読化も監査ログへ入れない', () {
      final fn =
          RegExp(r'create or replace function public\.mark_ops_ticket_read\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(fn.contains('log_admin_audit'), isFalse);
    });

    test('Worker の結果はイベントに残す（0028 を弱めない）', () {
      expect(sql.contains("'notification_sent'"), isTrue);
      expect(sql.contains("'notification_failed'"), isTrue);
      expect(sql.contains("'notification_skipped'"), isTrue);
      // admin_audit_logs の actor_user_id は not null のまま。
      expect(rbacSql.contains('actor_user_id uuid not null'), isTrue);
      expect(sql.contains('alter table public.admin_audit_logs'), isFalse);
    });

    test('イベント metadata に本文・メールを入れない', () {
      final inserts =
          RegExp(r'insert into public\.support_ticket_events[\s\S]*?;')
              .allMatches(sql)
              .map((m) => m.group(0)!);
      expect(inserts, isNotEmpty);
      for (final insert in inserts) {
        expect(insert.contains('p_body'), isFalse, reason: insert);
        expect(insert.contains('contact_email'), isFalse, reason: insert);
        expect(insert.contains('token'), isFalse, reason: insert);
      }
    });
  });

  // ------------------------------------------------------------
  // 既存を壊さない
  // ------------------------------------------------------------
  group('既存機能を壊さない', () {
    test('既存の通知種別を CHECK から外していない', () {
      for (final type in [
        'daily_outfit_reminder',
        'wear_log_reminder',
        'admin_broadcast',
      ]) {
        expect(flat.contains("'$type'"), isTrue, reason: type);
      }
    });

    test('既存の 0032 イベント種別を削っていない', () {
      for (final event in [
        'ticket_created',
        'user_replied',
        'admin_replied',
        'internal_note_added',
        'status_changed',
        'priority_changed',
        'assigned',
        'unassigned',
        'label_added',
        'label_removed',
        'marked_spam',
        'reopened',
        'resolved',
        'closed',
      ]) {
        expect(flat.contains("'$event'"), isTrue, reason: event);
      }
    });

    test('既存テーブルを drop していない', () {
      expect(sql.contains('drop table'), isFalse);
      expect(sql.contains('drop policy'), isFalse);
      expect(sql.contains('drop function'), isFalse);
    });

    test('既存の RLS を緩めていない', () {
      expect(sql.contains('disable row level security'), isFalse);
      expect(RegExp(r'grant [^;]*to authenticated').allMatches(flat).isNotEmpty,
          isTrue);
      // authenticated への grant は関数のみ（テーブルには与えない）。
      expect(
        RegExp(r'grant [^;]*on table [^;]*to authenticated').hasMatch(flat),
        isFalse,
      );
    });

    test('添付ファイルは引き続き未実装', () {
      expect(sql.contains('attachment'), isFalse);
      expect(workerFn.contains('attachment'), isFalse);
    });

    test('手動再通知の経路を作らない', () {
      expect(sql.contains('resend'), isFalse);
      expect(sql.contains('retry_now'), isFalse);
    });
  });
}
