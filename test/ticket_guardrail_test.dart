import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-3：問い合わせチケットのバックエンド・アプリ側セキュリティを
/// ソース検査で担保する。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  final sql =
      readSourceSync('supabase/migrations/0032_ops_support_tickets.sql');
  final createFn =
      readSourceSync('supabase/functions/create-support-ticket/index.ts');
  final listFn =
      readSourceSync('supabase/functions/list-my-support-tickets/index.ts');
  final threadFn =
      readSourceSync('supabase/functions/get-support-ticket-thread/index.ts');
  final postFn =
      readSourceSync('supabase/functions/post-support-ticket-message/index.ts');
  final closeFn =
      readSourceSync('supabase/functions/submit-ticket-close/index.ts');
  final edgeFunctions = <String, String>{
    'create-support-ticket': createFn,
    'list-my-support-tickets': listFn,
    'get-support-ticket-thread': threadFn,
    'post-support-ticket-message': postFn,
    'submit-ticket-close': closeFn,
  };

  final repository =
      readSourceSync('lib/data/repositories/support_ticket_repository.dart');
  final guestStore =
      readSourceSync('lib/data/datasources/support/guest_ticket_store.dart');
  final detailScreen = readSourceSync(
      'lib/features/support/screens/support_ticket_detail_screen.dart');
  final formScreen = readSourceSync(
      'lib/features/support/screens/support_ticket_form_screen.dart');
  final listScreen = readSourceSync(
      'lib/features/support/screens/support_ticket_list_screen.dart');

  final flat = sql.replaceAll(RegExp(r'\s+'), ' ');

  final ticketTables = <String>[
    'support_tickets',
    'support_ticket_messages',
    'support_ticket_internal_notes',
    'support_ticket_events',
    'support_ticket_labels',
    'support_ticket_label_links',
    'support_ticket_macros',
    'support_ticket_rate_limits',
  ];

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

    test('authenticated へ insert / update / delete を grant しない', () {
      for (final table in ticketTables) {
        expect(
          flat.contains('grant insert on table public.$table to authenticated'),
          isFalse,
          reason: table,
        );
        expect(
          flat.contains('grant update on table public.$table to authenticated'),
          isFalse,
          reason: table,
        );
        expect(
          flat.contains('grant delete on table public.$table to authenticated'),
          isFalse,
          reason: table,
        );
      }
    });

    test('全テーブルを public / anon / authenticated から revoke する', () {
      for (final table in ticketTables) {
        expect(
          flat.contains('revoke all on table public.$table from public, anon'),
          isTrue,
          reason: table,
        );
      }
    });

    test('全テーブルで RLS を有効化する', () {
      for (final table in ticketTables) {
        expect(
          flat.contains('alter table public.$table enable row level security'),
          isTrue,
          reason: table,
        );
      }
    });

    test('rate limit テーブルにはポリシーを作らない', () {
      expect(
          sql.contains('on public.support_ticket_rate_limits\n  for'), isFalse);
      expect(
          flat.contains('create policy "support_ticket_rate_limits'), isFalse);
    });
  });

  group('Permission と AAL2', () {
    test('SELECT ポリシーが ticket.read か ticket.reply を要求する', () {
      final policies =
          RegExp(r'create policy "[^"]+"[\s\S]*?;').allMatches(sql).map(
                (m) => m.group(0)!,
              );
      expect(policies, isNotEmpty);
      for (final policy in policies) {
        final ok = policy.contains("has_admin_permission('ticket.read')") ||
            policy.contains("has_admin_permission('ticket.reply')");
        expect(ok, isTrue, reason: policy.split('\n').first);
      }
    });

    test('内部メモの SELECT は ticket.reply を要求する（read だけでは読めない）', () {
      final policy =
          RegExp(r'create policy "support_ticket_internal_notes_select_ops"'
                  r'[\s\S]*?;')
              .firstMatch(sql)
              ?.group(0);
      expect(policy, isNotNull);
      expect(policy!.contains("has_admin_permission('ticket.reply')"), isTrue);
      expect(policy.contains("has_admin_permission('ticket.read')"), isFalse);
    });

    test('AAL2 は has_admin_permission に集約されている（0028）', () {
      final base =
          readSourceSync('supabase/migrations/0028_ops_admin_rbac_audit.sql');
      expect(base.contains("auth.jwt() ->> 'aal'"), isTrue);
      expect(base.contains("'aal2'"), isTrue);
    });

    test('書き込み RPC が ticket_require で Permission を確認する', () {
      for (final entry in <String, String>{
        'post_ops_ticket_reply': 'ticket.reply',
        'add_ops_ticket_internal_note': 'ticket.reply',
        'update_ops_ticket_status': 'ticket.reply',
        'update_ops_ticket_priority': 'ticket.manage',
        'assign_ops_ticket': 'ticket.assign',
        'set_ops_ticket_labels': 'ticket.reply',
        'save_ops_ticket_macro': 'ticket.macro.manage',
      }.entries) {
        final body = RegExp('create or replace function public.${entry.key}\\('
                r'[\s\S]*?\n\$\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: entry.key);
        expect(body!.contains("ticket_require('${entry.value}')"), isTrue,
            reason: entry.key);
      }
    });

    test('close / spam / reopen は ticket.manage を要求する', () {
      final body = RegExp(
              r'create or replace function public\.update_ops_ticket_status\('
              r'[\s\S]*?\n\$\$;')
          .firstMatch(sql)!
          .group(0)!;
      expect(body.contains("ticket_require('ticket.manage')"), isTrue);
    });

    test('新しい Permission を 4 つ追加している', () {
      for (final key in [
        'ticket.assign',
        'ticket.manage',
        'ticket.sensitive.read',
        'ticket.macro.manage',
      ]) {
        expect(sql.contains("'$key'"), isTrue, reason: key);
      }
    });

    test('ticket.sensitive.read を使う RPC が存在しない（定義だけ）', () {
      expect(sql.contains("ticket_require('ticket.sensitive.read')"), isFalse);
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

    test('アプリ向け RPC を authenticated へ grant しない（service_role のみ）', () {
      for (final name in [
        'create_support_ticket',
        'get_user_support_tickets',
        'get_support_ticket_thread',
        'post_user_ticket_message',
        'close_user_ticket',
        'check_ticket_rate_limit',
        'generate_ticket_public_id',
      ]) {
        final grants = RegExp('grant execute on function public\\.$name\\('
                r'[^;]*;')
            .allMatches(flat)
            .map((m) => m.group(0)!)
            .join('\n');
        expect(grants.contains('to authenticated'), isFalse, reason: name);
        expect(grants.contains('to service_role'), isTrue, reason: name);
      }
    });

    test('anon へ grant しない', () {
      expect(RegExp(r'grant [^;]*to anon').hasMatch(flat), isFalse);
    });
  });

  // ------------------------------------------------------------
  // Guest Token
  // ------------------------------------------------------------
  group('Guest Token', () {
    test('DB は hash 列だけを持つ（平文列を作らない）', () {
      expect(sql.contains('guest_access_token_hash'), isTrue);
      expect(RegExp(r'guest_access_token\s+text').hasMatch(sql), isFalse);
    });

    test('app_guest は Token hash を必須にする（public_id だけでは開けない）', () {
      expect(
        flat.contains(
            "check (source <> 'app_guest' or guest_access_token_hash is not null)"),
        isTrue,
      );
    });

    test('app_authenticated は user_id を必須にする', () {
      expect(
        flat.contains(
            "check (source <> 'app_authenticated' or user_id is not null)"),
        isTrue,
      );
    });

    test('Edge Function が 256bit の乱数を使う', () {
      expect(createFn.contains('crypto.getRandomValues'), isTrue);
      expect(createFn.contains('new Uint8Array(32)'), isTrue);
    });

    test('Edge Function が sha-256 hash を保存する', () {
      expect(createFn.contains('SHA-256'), isTrue);
      // 保存するのは hash だけ（平文の Token は RPC へ渡さない）。
      expect(createFn.contains('guestTokenHash'), isTrue);
      expect(createFn.contains('p_guest_token_hash: guestTokenHash'), isTrue);
      expect(createFn.contains('p_guest_access_token:'), isFalse);
    });

    test('Token を console へ出さない', () {
      for (final entry in edgeFunctions.entries) {
        final logs = RegExp(r'console\.(log|info|warn|error)\([^)]*\)')
            .allMatches(entry.value)
            .map((m) => m.group(0)!)
            .join('\n');
        expect(logs.toLowerCase().contains('token'), isFalse,
            reason: entry.key);
        expect(logs.toLowerCase().contains('email'), isFalse,
            reason: entry.key);
        expect(logs.toLowerCase().contains('body'), isFalse, reason: entry.key);
      }
    });

    test('Token を URL / Query に載せない（ヘッダのみ）', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('searchParams.get("token")'), isFalse,
            reason: entry.key);
        expect(entry.value.contains('accessToken='), isFalse,
            reason: entry.key);
      }
      expect(threadFn.contains('x-ticket-access-token'), isTrue);
      expect(postFn.contains('x-ticket-access-token'), isTrue);
      expect(closeFn.contains('x-ticket-access-token'), isTrue);
      expect(repository.contains("'x-ticket-access-token'"), isTrue);
    });

    test('Flutter は Token を SharedPreferences 経由でのみ扱う', () {
      expect(guestStore.contains('SharedPreferences'), isTrue);
      for (final source in [detailScreen, formScreen, listScreen]) {
        expect(source.contains('SharedPreferences'), isFalse);
        expect(source.contains('accessToken'), isFalse);
      }
    });

    test('Flutter が Token を画面へ出さない', () {
      for (final source in [detailScreen, formScreen, listScreen]) {
        expect(source.contains('guestAccessToken'), isFalse);
      }
    });

    test('保存失敗時のログに Token を含めない（型名だけ）', () {
      expect(guestStore.contains(r'${e.runtimeType}'), isTrue);
      expect(RegExp(r'debugPrint\([^)]*accessToken').hasMatch(guestStore),
          isFalse);
    });
  });

  // ------------------------------------------------------------
  // user_id / なりすまし
  // ------------------------------------------------------------
  group('user_id をクライアント入力から受け取らない', () {
    test('Edge Function が body の userId を読まない', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('body.userId'), isFalse, reason: entry.key);
        expect(entry.value.contains('body["userId"]'), isFalse,
            reason: entry.key);
        expect(entry.value.contains("body['userId']"), isFalse,
            reason: entry.key);
      }
    });

    test('Edge Function が JWT から user を解決する', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('auth.getUser'), isTrue, reason: entry.key);
      }
    });

    test('Flutter が userId を送らない', () {
      // 「user_id は送らない」という注釈で誤検知しないよう実コードだけ見る。
      final code = stripComments(repository);
      expect(code.contains("'userId'"), isFalse);
      expect(code.contains('user_id'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // 内部メモ / メール
  // ------------------------------------------------------------
  group('内部メモを利用者へ返さない', () {
    test('利用者向け RPC が internal_notes を参照しない', () {
      for (final name in [
        'get_support_ticket_thread',
        'get_user_support_tickets',
        'post_user_ticket_message',
        'close_user_ticket',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: name);
        expect(body!.contains('support_ticket_internal_notes'), isFalse,
            reason: name);
      }
    });

    test('利用者向け Edge Function が internal note を扱わない', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('internal_note'), isFalse,
            reason: entry.key);
        expect(entry.value.contains('internalNote'), isFalse,
            reason: entry.key);
      }
    });

    test('Flutter に内部メモを描画するコードが無い', () {
      for (final source in [detailScreen, formScreen, listScreen, repository]) {
        expect(source.contains('internalNote'), isFalse);
        expect(source.contains('internal_note'), isFalse);
      }
    });

    test('Flutter に担当者・優先度を表示するコードが無い', () {
      for (final source in [detailScreen, listScreen]) {
        expect(source.contains('assignedAdmin'), isFalse);
        expect(source.contains('priority'), isFalse);
      }
    });
  });

  group('メールをマスクする', () {
    test('mask_contact_email が存在する', () {
      expect(
          sql.contains('create or replace function public.mask_contact_email'),
          isTrue);
    });

    test('Ops 詳細 RPC がマスク済みメールだけを返す', () {
      final body =
          RegExp(r'create or replace function public\.get_ops_ticket_detail\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(body.contains('mask_contact_email'), isTrue);
      expect(RegExp(r"'contactEmail',\s*\w*\.contact_email\b").hasMatch(body),
          isFalse);
    });

    test('メール全文を返す RPC が無い', () {
      expect(RegExp(r"'contactEmail'\s*,").hasMatch(sql), isFalse);
    });
  });

  // ------------------------------------------------------------
  // 状態遷移 / 冪等 / Optimistic Lock / Rate Limit
  // ------------------------------------------------------------
  group('状態遷移と優先度', () {
    test('遷移表を関数で固定している', () {
      expect(
        sql.contains(
            'create or replace function public.ticket_status_transition_allowed'),
        isTrue,
      );
    });

    test('status / priority / category / source が CHECK で allowlist 化されている',
        () {
      expect(flat.contains('support_tickets_status_check'), isTrue);
      expect(flat.contains('support_tickets_priority_check'), isTrue);
      expect(flat.contains('support_tickets_category_check'), isTrue);
      expect(flat.contains('support_tickets_source_check'), isTrue);
      expect(
        flat.contains(
            "check (priority in ('low', 'normal', 'high', 'urgent'))"),
        isTrue,
      );
    });

    test('本文は plain_text だけ', () {
      expect(flat.contains("check (body_format in ('plain_text'))"), isTrue);
    });

    test('SLA が優先度別に定義されている', () {
      expect(sql.contains('create or replace function public.ticket_sla_due'),
          isTrue);
      for (final priority in ['urgent', 'high', 'normal', 'low']) {
        expect(sql.contains("'$priority'"), isTrue, reason: priority);
      }
    });
  });

  group('冪等と Optimistic Lock', () {
    test('client_message_id の unique 制約がある', () {
      expect(
        flat.contains('unique (ticket_id, client_message_id)') ||
            RegExp(r'unique index[^;]*client_message_id').hasMatch(flat),
        isTrue,
      );
    });

    test('Ops の書き込みが expected_updated_at を受け取る', () {
      for (final name in [
        'post_ops_ticket_reply',
        'update_ops_ticket_status',
        'update_ops_ticket_priority',
        'assign_ops_ticket',
        'set_ops_ticket_labels',
      ]) {
        final body = RegExp(
                'create or replace function public.$name\\([\\s\\S]*?\n\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: name);
        expect(body!.contains('p_expected_updated_at'), isTrue, reason: name);
      }
    });

    test('不一致は 40001 を投げる', () {
      final body =
          RegExp(r'create or replace function public\.ticket_assert_version\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(body.contains('40001'), isTrue);
    });
  });

  group('Rate Limit と Spam', () {
    test('check_ticket_rate_limit が存在する', () {
      expect(
        sql.contains(
            'create or replace function public.check_ticket_rate_limit'),
        isTrue,
      );
    });

    test('作成 RPC が Rate Limit を通す', () {
      final body =
          RegExp(r'create or replace function public\.create_support_ticket\('
                  r'[\s\S]*?\n\$\$;')
              .firstMatch(sql)!
              .group(0)!;
      expect(body.contains('check_ticket_rate_limit'), isTrue);
    });

    test('spam_score は保存するだけで自動ブロックしない', () {
      expect(createFn.contains('spamScore'), isTrue);
      expect(createFn.contains('return json({ error: "SPAM"'), isFalse);
    });
  });

  // ------------------------------------------------------------
  // 監査ログ
  // ------------------------------------------------------------
  group('監査ログに本文・メール・Token を保存しない', () {
    test('log_admin_audit へ本文をそのまま渡さない', () {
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
        expect(call.contains('guest_access_token'), isFalse, reason: call);
      }
    });

    test('本文は文字数だけを記録する', () {
      expect(sql.contains("'bodyLength', length(p_body)"), isTrue);
    });

    test('イベント metadata に本文全文を入れない', () {
      final inserts =
          RegExp(r'insert into public\.support_ticket_events[\s\S]*?;')
              .allMatches(sql)
              .map((m) => m.group(0)!);
      expect(inserts, isNotEmpty);
      for (final insert in inserts) {
        expect(insert.contains("'body', p_body"), isFalse, reason: insert);
        expect(insert.contains('contact_email'), isFalse, reason: insert);
      }
    });
  });

  // ------------------------------------------------------------
  // Edge Function の作法
  // ------------------------------------------------------------
  group('Edge Function の作法', () {
    test('Dashboard デプロイ用に単一ファイル（../_shared を import しない）', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('../_shared'), isFalse, reason: entry.key);
      }
    });

    test('service_role key をハードコードしない', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('SUPABASE_SERVICE_ROLE_KEY'), isTrue,
            reason: entry.key);
        expect(RegExp(r'eyJ[A-Za-z0-9_-]{10,}').hasMatch(entry.value), isFalse,
            reason: entry.key);
      }
    });

    test('件名 120 / 本文 5000 の上限を持つ', () {
      expect(createFn.contains('MAX_SUBJECT = 120'), isTrue);
      expect(createFn.contains('MAX_BODY = 5000'), isTrue);
    });

    test('category を allowlist で検証する', () {
      expect(createFn.contains('CATEGORIES'), isTrue);
      expect(createFn.contains('premium_billing'), isTrue);
    });

    test('利用者から priority を受け取らない', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('priority'), isFalse, reason: entry.key);
      }
    });

    test('Guest 一覧の照会回数に上限がある', () {
      expect(listFn.contains('MAX_GUEST_LOOKUPS'), isTrue);
    });
  });

  // ------------------------------------------------------------
  // Flutter 側
  // ------------------------------------------------------------
  group('Flutter は Edge Function 経由でのみ扱う', () {
    test('チケット管理テーブルを直接参照しない', () {
      final sources = <String>[
        repository,
        guestStore,
        detailScreen,
        formScreen,
        listScreen,
      ];
      for (final source in sources) {
        for (final table in ticketTables) {
          expect(source.contains(".from('$table')"), isFalse, reason: table);
        }
        expect(source.contains('.rpc('), isFalse);
      }
    });

    test('lib 配下から Ticket 管理テーブルへ触っていない', () {
      for (final file in dartSources('lib')) {
        for (final table in ticketTables) {
          expect(file.source.contains(".from('$table')"), isFalse,
              reason: '${file.path} / $table');
        }
      }
    });

    test('Edge Function 名を定数で持つ', () {
      for (final name in [
        'create-support-ticket',
        'list-my-support-tickets',
        'get-support-ticket-thread',
        'post-support-ticket-message',
        'submit-ticket-close',
      ]) {
        expect(repository.contains(name), isTrue, reason: name);
      }
    });

    test('Push Token / JWT / 画像 / 位置情報を送らない', () {
      for (final banned in [
        'fcmToken',
        'pushToken',
        'latitude',
        'longitude',
        'imageUrl',
        'items',
      ]) {
        expect(repository.contains(banned), isFalse, reason: banned);
      }
      // Supabase の JWT を body へ入れない（Authorization ヘッダのみ）。
      expect(repository.contains('currentSession?.accessToken'), isFalse);
      expect(repository.contains("'jwt'"), isFalse);
      // Guest の Token は仕様どおり専用ヘッダでのみ送る。
      expect(repository.contains("'x-ticket-access-token'"), isTrue);
    });

    test('本文を Text で描画する（HTML を解釈しない）', () {
      expect(
          detailScreen.contains('Text(\n                    msg.body'), isTrue);
      expect(detailScreen.contains('Html('), isFalse);
      expect(detailScreen.contains('WebView'), isFalse);
      expect(detailScreen.contains('GestureRecognizer'), isFalse);
    });

    test('作成画面が送信情報の説明を出す', () {
      expect(formScreen.contains('一緒に送られる情報'), isTrue);
      expect(formScreen.contains('位置情報は送信しません'), isTrue);
    });

    test('取得失敗でも問い合わせ導線を残す', () {
      expect(listScreen.contains('RouteNames.contact'), isTrue);
      expect(detailScreen.contains('RouteNames.contact'), isTrue);
    });
  });

  group('既存のメール問い合わせ導線を壊さない', () {
    final contact =
        readSourceSync('lib/features/legal/screens/contact_screen.dart');

    test('ContactScreen が残っている', () {
      expect(contact.contains('class ContactScreen'), isTrue);
    });

    test('mailSubject / mailBody を保持している', () {
      expect(contact.contains('static String mailBody('), isTrue);
      expect(contact.contains('static const String mailSubject'), isTrue);
    });

    test('メール・コピーの fallback が残っている', () {
      // `Uri(scheme: 'mailto', ...)` で組み立てている。
      expect(contact.contains("scheme: 'mailto'"), isTrue);
      expect(contact.contains('Clipboard'), isTrue);
    });

    test('アプリ内問い合わせ・履歴への導線がある', () {
      expect(contact.contains('RouteNames.supportTicketNew'), isTrue);
      expect(contact.contains('RouteNames.supportTickets'), isTrue);
    });

    test('WebView / EC リンクを作らない', () {
      // 「WebView は使わない」という注釈で誤検知しないよう実コードだけ見る。
      for (final source in [contact, detailScreen, formScreen, listScreen]
          .map(stripComments)) {
        expect(source.contains('WebView'), isFalse);
        expect(source.contains('amazon.'), isFalse);
        expect(source.contains('rakuten.'), isFalse);
      }
    });
  });

  group('添付ファイルは実装しない（OPS-3.1）', () {
    test('添付用のテーブル・列を作らない', () {
      expect(sql.contains('attachment'), isFalse);
      expect(sql.contains('storage.objects'), isFalse);
    });

    test('Edge Function / 画面に添付処理が無い', () {
      for (final entry in edgeFunctions.entries) {
        expect(entry.value.contains('attachment'), isFalse, reason: entry.key);
      }
      for (final source in [repository, detailScreen, formScreen]) {
        expect(source.contains('image_picker'), isFalse);
        expect(source.contains('attachment'), isFalse);
      }
    });
  });
}
