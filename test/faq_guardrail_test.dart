import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-2：FAQ CMS のバックエンド・アプリ側セキュリティをソース検査で担保する。
///
/// ユーザー指示により **今回は実行していない**。実行は後続のテスト Phase。
void main() {
  final sql = readSourceSync('supabase/migrations/0031_ops_faq_cms.sql');
  final snapshotFn =
      readSourceSync('supabase/functions/get-public-faq-snapshot/index.ts');
  final feedbackFn =
      readSourceSync('supabase/functions/submit-faq-feedback/index.ts');
  final cronFn =
      readSourceSync('supabase/functions/publish-scheduled-faq/index.ts');
  final flat = sql.replaceAll(RegExp(r'\s+'), ' ');

  group('管理テーブルをブラウザから書けない', () {
    test('SELECT ポリシーだけを作る', () {
      final kinds =
          RegExp(r'create policy "[^"]+" on public\.faq_\w+\s+for (\w+)')
              .allMatches(sql)
              .map((m) => m.group(1))
              .toSet();
      expect(kinds, equals({'select'}));
    });

    test('SELECT は faq.read（AAL2 込み）を要求する', () {
      final policies =
          RegExp(r'create policy "[^"]+" on public\.faq_\w+[\s\S]*?;')
              .allMatches(sql)
              .map((m) => m.group(0)!)
              .toList();
      expect(policies, isNotEmpty);
      for (final policy in policies) {
        expect(policy.contains("has_admin_permission('faq.read')"), isTrue,
            reason: policy.substring(0, 60));
      }
    });

    test('authenticated へ insert/update/delete を grant しない', () {
      for (final table in [
        'faq_categories',
        'faq_articles',
        'faq_article_versions',
        'faq_publication_snapshots',
        'faq_feedback',
      ]) {
        // 行折り返しの有無で判定が変わらないよう空白を潰してから見る。
        expect(
            flattenWhitespace(sql).contains(
                'revoke all on table public.$table from public, anon, authenticated'),
            isTrue,
            reason: table);
        expect(
            RegExp('grant[^;]*(insert|update|delete)[^;]*$table[^;]*to authenticated')
                .hasMatch(sql),
            isFalse,
            reason: table);
      }
    });

    test('faq_feedback は SELECT ポリシーも grant も持たない（集計RPCのみ）', () {
      expect(RegExp(r'create policy[^;]*on public\.faq_feedback').hasMatch(sql),
          isFalse);
      expect(
          sql.contains(
              'grant select on table public.faq_feedback to authenticated'),
          isFalse);
    });
  });

  group('書き込み RPC が faq.write と AAL2 を要求する', () {
    test('すべての書き込み RPC が faq_require_write() を呼ぶ', () {
      for (final fn in [
        'save_ops_faq_category',
        'delete_ops_faq_category',
        'save_ops_faq_draft',
        'publish_ops_faq_article',
        'schedule_ops_faq_article',
        'archive_ops_faq_article',
        'rollback_ops_faq_article',
        'rebuild_faq_publication_snapshot',
      ]) {
        final body = RegExp(
                'create or replace function public\\.$fn\\([\\s\\S]*?\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: fn);
        expect(body!.contains('faq_require_write()'), isTrue, reason: fn);
      }
    });

    test('faq_require_write / faq_require_read が has_admin_permission を使う', () {
      expect(sql.contains("has_admin_permission('faq.write')"), isTrue);
      expect(sql.contains("has_admin_permission('faq.read')"), isTrue);
    });

    test('参照 RPC も faq.read を要求する', () {
      for (final fn in [
        'get_ops_faq_summary',
        'get_ops_faq_feedback_summary',
      ]) {
        final body = RegExp(
                'create or replace function public\\.$fn\\(\\)[\\s\\S]*?\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: fn);
        expect(body!.contains('faq_require_read()'), isTrue, reason: fn);
      }
    });
  });

  group('Optimistic Lock', () {
    test('保存・公開・予約・Archive・Rollback が version 一致を確認する', () {
      for (final fn in [
        'save_ops_faq_draft',
        'publish_ops_faq_article',
        'schedule_ops_faq_article',
        'archive_ops_faq_article',
        'rollback_ops_faq_article',
      ]) {
        final body = RegExp(
                'create or replace function public\\.$fn\\([\\s\\S]*?\\\$\\\$;')
            .firstMatch(sql)
            ?.group(0);
        expect(body, isNotNull, reason: fn);
        expect(body!.contains('FAQ_VERSION_CONFLICT'), isTrue, reason: fn);
        expect(body.contains('p_expected_version'), isTrue, reason: fn);
      }
    });

    test('Version 履歴は unique 制約で上書きされない', () {
      expect(flat.contains('unique (article_id, version)'), isTrue);
    });
  });

  group('公開 Snapshot に内部情報を含めない', () {
    test('published のみを対象にする', () {
      final body = RegExp(
              r'create or replace function public\.rebuild_faq_publication_snapshot\(\)'
              r'[\s\S]*?\$\$;')
          .firstMatch(sql)
          ?.group(0);
      expect(body, isNotNull);
      expect(body!.contains("a.status = 'published'"), isTrue);
    });

    test('payload に管理者ID・change_note を入れない', () {
      final bodies = RegExp(
              r"jsonb_build_object\(\s*'schemaVersion'[\s\S]*?'articles'[\s\S]*?\)\s*\);")
          .allMatches(sql)
          .map((m) => m.group(0)!)
          .toList();
      expect(bodies, isNotEmpty);
      for (final body in bodies) {
        expect(body.contains('created_by'), isFalse);
        expect(body.contains('updated_by'), isFalse);
        expect(body.contains('change_note'), isFalse);
      }
    });

    test('checksum を保存する', () {
      expect(sql.contains('md5(v_payload::text)'), isTrue);
    });
  });

  group('本文の禁止要素', () {
    test('CHECK 制約で HTML / 画像 / 外部リンクを拒否する', () {
      expect(sql.contains('faq_articles_body_no_html'), isTrue);
      expect(sql.contains('faq_articles_body_no_external_link'), isTrue);
      expect(sql.contains('faq_articles_body_no_image'), isTrue);
    });

    test('保存 RPC も faq_assert_safe_markdown を通す', () {
      final body =
          RegExp(r'create or replace function public\.save_ops_faq_draft\('
                  r'[\s\S]*?\$\$;')
              .firstMatch(sql)
              ?.group(0);
      expect(body!.contains('faq_assert_safe_markdown'), isTrue);
    });
  });

  group('Feedback', () {
    test('自由記述カラムを持たない', () {
      final table = RegExp(
              r'create table if not exists public\.faq_feedback \([\s\S]*?\);')
          .firstMatch(sql)
          ?.group(0);
      expect(table, isNotNull);
      expect(table!.contains('comment'), isFalse);
      expect(table.contains('free_text'), isFalse);
      expect(table.contains('email'), isFalse);
    });

    test('reason_code は allowlist のみ', () {
      expect(
          flat.contains("reason_code in ('not_solved', 'outdated', 'unclear', "
              "'wrong_platform', 'other')"),
          isTrue);
    });

    test('同一端末・同一記事・同一日で1件（unique index）', () {
      expect(sql.contains('faq_feedback_daily_unique_idx'), isTrue);
    });

    test('公開中の記事だけ評価できる', () {
      final body =
          RegExp(r'create or replace function public\.record_faq_feedback\('
                  r'[\s\S]*?\$\$;')
              .firstMatch(sql)
              ?.group(0);
      expect(body!.contains("status = 'published'"), isTrue);
    });
  });

  group('security definer の作法', () {
    test('すべての security definer が search_path を固定する', () {
      final definers =
          RegExp(r'create or replace function public\.\w+\([\s\S]*?\$\$;')
              .allMatches(sql)
              .map((m) => m.group(0)!)
              .where((fn) => fn.contains('security definer'))
              .toList();
      expect(definers.length, greaterThanOrEqualTo(10));
      for (final fn in definers) {
        expect(fn.contains('set search_path = public'), isTrue,
            reason: fn.substring(0, 70));
      }
    });

    test('anon へ grant しない', () {
      expect(
          RegExp(r'grant execute on function public\.\w+[^;]*to anon')
              .hasMatch(sql),
          isFalse);
    });

    test('公開 API 系 RPC は service_role だけに grant する', () {
      for (final fn in [
        'public.get_public_faq_snapshot(text)',
        'public.publish_scheduled_faq_articles()',
        'public.record_faq_feedback(\n  uuid, uuid, uuid, bigint, boolean, text, text, text)',
      ]) {
        expect(sql.contains('grant execute on function $fn to service_role'),
            isTrue,
            reason: fn);
      }
      expect(
          flat.contains(
              'revoke all on function public.get_public_faq_snapshot(text) '
              'from public, anon, authenticated'),
          isTrue);
    });
  });

  group('Edge Functions', () {
    test('公開 Snapshot 取得は draft を返さない（RPC 経由のみ）', () {
      // 冒頭の仕様コメントに draft の記述があるため実コードだけで見る。
      final code = stripComments(snapshotFn);
      expect(code.contains('get_public_faq_snapshot'), isTrue);
      expect(code.contains('faq_articles'), isFalse);
      expect(code.contains('draft'), isFalse);
    });

    test('ETag / Cache-Control / Rate Limit / locale allowlist がある', () {
      expect(snapshotFn.contains('ETag'), isTrue);
      expect(snapshotFn.contains('Cache-Control'), isTrue);
      expect(snapshotFn.contains('rateLimited'), isTrue);
      expect(snapshotFn.contains('ALLOWED_LOCALES'), isTrue);
      expect(snapshotFn.contains('MAX_PAYLOAD_BYTES'), isTrue);
    });

    test('Feedback はクライアントから user_id を受け取らない', () {
      expect(feedbackFn.contains('payload.userId'), isFalse);
      expect(feedbackFn.contains('body.user_id'), isFalse);
      expect(feedbackFn.contains('auth.getUser()'), isTrue);
      expect(feedbackFn.contains('REASON_CODES'), isTrue);
    });

    test('予約公開は Cron 専用 Secret で保護される', () {
      expect(cronFn.contains('FAQ_CRON_TOKEN'), isTrue);
      expect(cronFn.contains('x-faq-cron-token'), isTrue);
      expect(cronFn.contains('401'), isTrue);
      expect(cronFn.contains('publish_scheduled_faq_articles'), isTrue);
    });

    test('Edge Function が秘密情報をレスポンスへ出さない', () {
      for (final fn in [snapshotFn, feedbackFn, cronFn]) {
        expect(fn.contains('SUPABASE_SERVICE_ROLE_KEY'), isTrue); // 読むのは可
        expect(RegExp(r'json\(\{[^}]*serviceRole').hasMatch(fn), isFalse);
        expect(
            RegExp(r'console\.(log|info|warn|error)\([^)]*serviceKey')
                .hasMatch(fn),
            isFalse);
      }
    });
  });

  group('Flutter は管理テーブルへ触らない', () {
    test('lib/ から faq_articles などを参照しない', () {
      for (final entry in dartSources('lib')) {
        for (final table in [
          'faq_articles',
          'faq_article_versions',
          'faq_categories',
          'faq_publication_snapshots',
          'faq_feedback',
        ]) {
          expect(entry.source.contains("'$table'"), isFalse,
              reason: '${entry.path} が $table を参照している');
        }
      }
    });

    test('FAQ 本文レンダラが外部リンク・画像・WebView を作らない', () {
      // 禁止事項を列挙した注釈で誤検知しないよう実コードだけを見る。
      final body =
          readCodeSync('lib/features/faq/widgets/faq_markdown_body.dart');
      expect(body.contains('launchUrl'), isFalse);
      expect(body.contains('WebView'), isFalse);
      expect(body.contains('Image.network'), isFalse);
      expect(body.contains('GestureRecognizer'), isFalse);
      expect(body.contains('TapGestureRecognizer'), isFalse);
    });

    test('FAQ 画面から問い合わせへ遷移できる', () {
      final list =
          readSourceSync('lib/features/faq/screens/faq_list_screen.dart');
      final detail =
          readSourceSync('lib/features/faq/screens/faq_detail_screen.dart');
      expect(list.contains('RouteNames.contact'), isTrue);
      expect(detail.contains('RouteNames.contact'), isTrue);
    });

    test('既存の ContactScreen を削除していない', () {
      expect(
          readSourceSync('lib/features/legal/screens/contact_screen.dart')
              .isNotEmpty,
          isTrue);
    });

    test('設定からよくある質問へ遷移できる', () {
      final settings =
          readSourceSync('lib/features/settings/screens/settings_screen.dart');
      expect(settings.contains('RouteNames.faq'), isTrue);
      expect(settings.contains('よくある質問'), isTrue);
    });
  });
}
