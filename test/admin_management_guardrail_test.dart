import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-8（管理者アクセス管理・MFA 復旧）のガードレール。
///
/// - **Browser から Supabase Auth Admin API を呼ばない**
/// - **service_role / Full Email / Invite Token / JWT / MFA Secret /
///   Factor ID を DB・Ops・Audit へ保存しない**
/// - **管理者権限の剥奪で Auth User を削除しない**
/// - **緊急無効化は DB を先に確定してから Auth Ban**
/// - **Auth Ban が失敗しても Active へ戻さない**
/// - **最後の Active Owner を無効化・降格できない**
/// - **Owner 昇格 / 降格 / 再有効化 / MFA 復旧は二者承認**
/// - **MFA Factor を auth.mfa_factors から直接 DELETE しない**
/// - **Permission Matrix は読み取り専用**
///
/// **実行しない**（Phase OPS-8 の指示によりテストは追加のみ）。
void main() {
  const migrationPath = 'supabase/migrations/0038_ops_admin_management.sql';

  const adminFunctionDirs = <String>[
    'supabase/functions/invite-ops-admin',
    'supabase/functions/resend-ops-admin-invite',
    'supabase/functions/cancel-ops-admin-invite',
    'supabase/functions/disable-ops-admin',
    'supabase/functions/reactivate-ops-admin',
    'supabase/functions/request-ops-admin-mfa-reset',
    'supabase/functions/execute-ops-admin-mfa-reset',
  ];

  final migration = readSourceSync(migrationPath);

  String edgeSource(String dir) => readSourceSync('$dir/index.ts');

  /// 行コメント・ブロックコメントを落として**実コード**だけを見る。
  /// 「呼ばない」と書いた注釈で検査が誤検知しないようにするため。
  String stripComments(String source) {
    final withoutBlocks = source.replaceAll(
      RegExp(r'/\*.*?\*/', dotAll: true),
      '',
    );
    return withoutBlocks
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
  }

  group('Migration: 構成', () {
    test('0038 が存在し、既存 migration を書き換えていない', () {
      expect(File(migrationPath).existsSync(), isTrue);
      // 0028 の RBAC 基盤は作り直さない。
      expect(
          migration.contains('create table if not exists public.admin_users'),
          isFalse);
      expect(
        migration.contains('create or replace function '
            'public.has_admin_permission'),
        isFalse,
      );
    });

    test('新規テーブルは 5 つで、いずれも RLS が有効', () {
      const tables = <String>[
        'admin_invitations',
        'admin_change_requests',
        'admin_security_events',
        'admin_access_reviews',
        'admin_access_review_items',
      ];
      for (final table in tables) {
        expect(
          migration.contains('create table if not exists public.$table'),
          isTrue,
          reason: '$table を作る',
        );
        expect(
          migration.contains('alter table public.$table enable row level '
              'security'),
          isTrue,
          reason: '$table の RLS を有効にする',
        );
      }
    });

    test('RLS ポリシーは SELECT だけ', () {
      final policies = 'create policy'.allMatches(migration).length;
      final selectPolicies = 'for select'.allMatches(migration).length;
      expect(policies, 5);
      expect(
        selectPolicies,
        policies,
        reason: '書き込みは security definer RPC と Edge Function だけ',
      );
      // ポリシー宣言に INSERT / DELETE を混ぜない。
      expect(migration.contains('for insert'), isFalse);
      expect(migration.contains('for delete'), isFalse);
    });

    test('security definer 関数は search_path を固定し anon へ渡さない', () {
      final definerCount = 'security definer'.allMatches(migration).length;
      final searchPathCount =
          'set search_path = public'.allMatches(migration).length;
      expect(searchPathCount, definerCount);
      expect(migration.contains('from public, anon'), isTrue);
      expect(migration.contains('grant execute on function'), isTrue);
    });
  });

  group('Migration: 秘密情報を保存しない', () {
    test('Full Email の列を作らず、Hash と Masked だけを持つ', () {
      expect(migration.contains('email_hash text not null'), isTrue);
      expect(migration.contains('email_masked text not null'), isTrue);
      // `email text` のような全文保存の列は作らない。
      expect(migration.contains('email text'), isFalse);
    });

    test('Invite Token / JWT / MFA Secret / Factor ID の列を作らない', () {
      // 語そのものは拒否キーの一覧や auth.jwt() で登場するため、
      // **列定義として存在しないこと**を見る。
      for (final ng in const [
        'invite_token',
        'invitation_token',
        'invite_url',
        'access_token',
        'refresh_token',
        'mfa_secret',
        'totp_secret',
        'service_role_key',
      ]) {
        expect(
          migration.contains(ng),
          isFalse,
          reason: '$ng を DB へ保存しない',
        );
      }
      for (final ng in const ['jwt', 'factor_id', 'password', 'token']) {
        expect(
          migration.contains('$ng text'),
          isFalse,
          reason: '$ng の列を作らない',
        );
        expect(
          migration.contains('$ng uuid'),
          isFalse,
          reason: '$ng の列を作らない',
        );
      }
    });

    test('IP / User Agent を保存しない', () {
      expect(migration.contains('ip_address'), isFalse);
      expect(migration.contains('user_agent text'), isFalse);
    });

    test('Security Event の metadata が機微なキーを拒否する', () {
      for (final key in const [
        "'email'",
        "'token'",
        "'jwt'",
        "'secret'",
        "'factorid'",
        "'factor_id'",
        "'password'",
        "'accesstoken'",
        "'refreshtoken'",
        "'ip'",
        "'useragent'",
      ]) {
        expect(
          migration.contains(key),
          isTrue,
          reason: '$key を拒否キーに含める',
        );
      }
    });

    test('自由入力は assert_no_sensitive_text を通す', () {
      expect(migration.contains('assert_no_sensitive_text'), isTrue);
    });
  });

  group('Migration: 招待', () {
    test('owner を直接招待できない', () {
      expect(
        migration.contains("check (requested_role in ('operations_admin', "
            "'support', 'billing',"),
        isTrue,
      );
      // Edge Function 側の allowlist にも owner を入れない。
      expect(
        migration.contains("check (requested_role in ('owner'"),
        isFalse,
      );
    });

    test('送信回数の上限と未完了の重複防止がある', () {
      expect(migration.contains('send_count between 0 and 5'), isTrue);
      expect(migration.contains('claim_ops_admin_invite_resend'), isTrue);
      expect(migration.contains("15 minutes"), isTrue);
    });

    test('Masked Email は `*` を含むことを CHECK している', () {
      expect(migration.contains(r"email_masked ~ '\*'"), isTrue);
    });
  });

  group('Migration: Role 変更と Owner 保護', () {
    test('通常 Role 変更の allowlist に owner が入っていない', () {
      expect(
        migration.contains("if p_next_role not in ('operations_admin', "
            "'support', 'billing',"),
        isTrue,
      );
    });

    test('自分自身の Role 変更・無効化を拒否する', () {
      expect(migration.contains('OPS_ADMIN_SELF_CHANGE_FORBIDDEN'), isTrue);
    });

    test('最後の Active Owner を保護する', () {
      expect(migration.contains('count_active_owners'), isTrue);
      expect(migration.contains('OPS_ADMIN_LAST_OWNER_PROTECTED'), isTrue);
    });
  });

  group('Migration: 二者承認と自己承認の禁止', () {
    test('CHECK で申請者と承認者が同一になれない', () {
      expect(
        migration.contains('check (reviewed_by is null '
            'or reviewed_by <> requested_by)'),
        isTrue,
      );
      expect(
        migration.contains('check (target_admin_user_id <> requested_by)'),
        isTrue,
      );
      expect(
        migration.contains('check (approved_by is null '
            'or approved_by <> created_by)'),
        isTrue,
      );
    });

    test('RPC でも自己承認を拒否する', () {
      expect(migration.contains('OPS_ADMIN_SELF_APPROVAL_FORBIDDEN'), isTrue);
    });

    test('再有効化と MFA 復旧は承認済み申請を要求する', () {
      expect(
        migration.contains('OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED'),
        isTrue,
      );
      expect(
        migration.contains('OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED'),
        isTrue,
      );
    });
  });

  group('Migration: 無効化と Auth Ban の分離', () {
    test('Auth Ban の記録関数が is_active を更新しない', () {
      final start = migration.indexOf('create or replace function '
          'public.record_ops_admin_auth_ban');
      expect(start, greaterThan(-1));
      final end = migration.indexOf('create or replace function', start + 10);
      final body = migration.substring(start, end == -1 ? null : end);
      // 代入が無いこと（コメントで言及するのは可）。
      expect(
        body.contains('is_active ='),
        isFalse,
        reason: 'Ban の成否で管理者権限を戻さない',
      );
      expect(body.contains('auth_ban_state'), isTrue);
    });

    test('無効化 RPC が is_active を false にして access_version を進める', () {
      final start = migration
          .indexOf('create or replace function public.disable_ops_admin');
      expect(start, greaterThan(-1));
      final end = migration.indexOf('create or replace function', start + 10);
      final body = migration.substring(start, end == -1 ? null : end);
      expect(body.contains('is_active = false'), isTrue);
      expect(body.contains('access_version = access_version + 1'), isTrue);
    });

    test('Auth User を削除する SQL が無い', () {
      expect(migration.contains('delete from auth.users'), isFalse);
      expect(migration.contains('auth.admin'), isFalse);
    });

    test('auth.mfa_factors / auth.sessions を直接触らない', () {
      expect(migration.contains('delete from auth.mfa_factors'), isFalse);
      expect(migration.contains('update auth.mfa_factors'), isFalse);
      expect(migration.contains('update auth.sessions'), isFalse);
      expect(migration.contains('delete from auth.sessions'), isFalse);
    });
  });

  group('Migration: MFA 復旧は件数だけを扱う', () {
    test('Factor ID を引数にも戻り値にも持たない', () {
      expect(migration.contains('p_factor_id'), isFalse);
      expect(migration.contains("'factorId'"), isFalse);
      expect(migration.contains('deletedFactorCount'), isTrue);
    });
  });

  group('Migration: Permission Matrix は読み取り専用', () {
    test('readOnly を返し、書き込み RPC が存在しない', () {
      expect(migration.contains("'readOnly', true"), isTrue);
      for (final ng in const [
        'set_ops_role_permission',
        'update_ops_role_permission',
        'grant_ops_permission',
        'revoke_ops_permission',
      ]) {
        expect(migration.contains(ng), isFalse, reason: '$ng を作らない');
      }
    });
  });

  group('Migration: 楽観ロックと AAL2', () {
    test('version 不一致は 40001 で弾く', () {
      expect(migration.contains('OPS_ADMIN_VERSION_CONFLICT'), isTrue);
      expect(migration.contains("errcode = '40001'"), isTrue);
    });

    test('権限判定は has_admin_permission 経由（AAL2 を含む）', () {
      expect(migration.contains('has_admin_permission'), isTrue);
      expect(migration.contains('OPS_ADMIN_FORBIDDEN'), isTrue);
    });
  });

  group('Edge Function: service_role の使い方', () {
    test('7 関数がすべて存在する', () {
      for (final dir in adminFunctionDirs) {
        expect(
          File('$dir/index.ts').existsSync(),
          isTrue,
          reason: '$dir を用意する',
        );
      }
    });

    test('Auth Admin API は Edge Function だけが呼ぶ', () {
      var hits = 0;
      for (final dir in adminFunctionDirs) {
        if (edgeSource(dir).contains('auth.admin.')) hits += 1;
      }
      expect(hits, greaterThan(0));
    });

    test('Auth User を削除しない', () {
      for (final dir in adminFunctionDirs) {
        expect(
          edgeSource(dir).contains('deleteUser'),
          isFalse,
          reason: '$dir で Auth User を削除しない',
        );
      }
    });

    test('MFA Factor は Auth Admin API 経由でのみ削除する', () {
      final source =
          edgeSource('supabase/functions/execute-ops-admin-mfa-reset');
      expect(source.contains('auth.admin.mfa.listFactors'), isTrue);
      expect(source.contains('auth.admin.mfa.deleteFactor'), isTrue);
      // auth schema への直接 SQL は無い（注釈での言及は可）。
      final code = stripComments(source);
      expect(code.contains('from("auth.mfa_factors")'), isFalse);
      expect(code.contains("from('auth.mfa_factors')"), isFalse);
      expect(code.contains('delete from auth.mfa_factors'), isFalse);
      // Factor ID は DB へ渡さない（件数だけ）。
      expect(source.contains('deletedFactorCount'), isTrue);
    });

    test('無効化は DB を先に確定してから Auth Ban を実行する', () {
      final source = edgeSource('supabase/functions/disable-ops-admin');
      final dbIndex = source.indexOf('disable_ops_admin');
      final banIndex = source.indexOf('updateUserById');
      expect(dbIndex, greaterThan(-1));
      expect(banIndex, greaterThan(-1));
      expect(
        dbIndex,
        lessThan(banIndex),
        reason: 'DB の is_active=false が先',
      );
      // Ban 失敗でも Active へ戻さない。
      expect(source.contains('OPS_ADMIN_AUTH_BAN_FAILED'), isTrue);
      expect(source.contains('reactivate'), isFalse);
    });

    test('再有効化は先に Unban し、失敗したら DB を戻さない', () {
      final source = edgeSource('supabase/functions/reactivate-ops-admin');
      final unbanIndex = source.indexOf('updateUserById');
      final dbIndex = source.indexOf('reactivate_ops_admin');
      expect(unbanIndex, greaterThan(-1));
      expect(dbIndex, greaterThan(-1));
      expect(unbanIndex, lessThan(dbIndex));
    });

    test('招待は owner を受け付けない', () {
      final source = edgeSource('supabase/functions/invite-ops-admin');
      expect(source.contains('INVITABLE_ROLES'), isTrue);
      expect(source.contains('OPS_ADMIN_INVALID_ROLE'), isTrue);
    });

    test('招待は Token / URL を応答へ含めない', () {
      final source = edgeSource('supabase/functions/invite-ops-admin');
      for (final ng in const [
        'action_link',
        'inviteUrl',
        'invite_url',
        'confirmation_token',
      ]) {
        expect(source.contains(ng), isFalse, reason: '$ng を返さない');
      }
      expect(source.contains('maskedEmail'), isTrue);
    });

    test('確認入力の文言が固定されている', () {
      expect(
        edgeSource('supabase/functions/disable-ops-admin')
            .contains('const CONFIRM_TEXT = "無効化"'),
        isTrue,
      );
      expect(
        edgeSource('supabase/functions/reactivate-ops-admin')
            .contains('const CONFIRM_TEXT = "再有効化"'),
        isTrue,
      );
      expect(
        edgeSource('supabase/functions/execute-ops-admin-mfa-reset')
            .contains('const CONFIRM_TEXT = "MFA復旧"'),
        isTrue,
      );
      expect(
        edgeSource('supabase/functions/cancel-ops-admin-invite')
            .contains('const CONFIRM_TEXT = "招待取消"'),
        isTrue,
      );
    });
  });

  group('Ops: Browser から Auth Admin API を呼ばない', () {
    test('ops/src に supabase.auth.admin の呼び出しが 1 件も無い', () {
      for (final file in sourcesIn('ops/src', const {'.ts', '.tsx'})) {
        expect(
          stripComments(file.source).contains('auth.admin'),
          isFalse,
          reason: '${file.path} から Auth Admin API を呼ばない',
        );
      }
    });

    test('ops/src に service_role が 1 件も無い', () {
      for (final file in sourcesIn('ops/src', const {'.ts', '.tsx'})) {
        for (final ng in const ['service_role', 'SERVICE_ROLE']) {
          expect(
            stripComments(file.source).contains(ng),
            isFalse,
            reason: '${file.path} に $ng を置かない',
          );
        }
      }
    });

    test('ops/src から auth schema を直接読まない', () {
      for (final file in sourcesIn('ops/src', const {'.ts', '.tsx'})) {
        for (final ng in const [
          'auth.users',
          'auth.sessions',
          'auth.mfa_factors',
        ]) {
          expect(
            stripComments(file.source).contains(ng),
            isFalse,
            reason: '${file.path} から $ng を参照しない',
          );
        }
      }
    });
  });

  group('Flutter 側への影響がない', () {
    test('アプリ側から管理者管理の RPC / Function を呼ばない', () {
      for (final file in dartSources('lib')) {
        for (final ng in const [
          'invite-ops-admin',
          'disable-ops-admin',
          'reactivate-ops-admin',
          'execute-ops-admin-mfa-reset',
          'admin_invitations',
          'admin_change_requests',
          'admin_security_events',
        ]) {
          expect(
            file.source.contains(ng),
            isFalse,
            reason: '${file.path} は管理者管理に触れない',
          );
        }
      }
    });

    test('アプリ側に service_role が無い', () {
      // 「service_role は使わない」という注釈で誤検知しないよう実コードだけ見る。
      for (final file in dartSources('lib')) {
        expect(
          stripComments(file.source).contains('service_role'),
          isFalse,
          reason: '${file.path} に service_role を置かない',
        );
      }
    });
  });

  group('Docs: 誤解を招かない記述', () {
    test('無効化と Auth User 削除が別だと明記している', () {
      final security = readSourceSync('docs/ops/OPS_ADMIN_SECURITY.md');
      expect(security.contains('管理者無効化 ≠ CLOSETTA アカウント削除'), isTrue);
      expect(security.contains('Access Token が残っていても'), isTrue);
      expect(security.contains('auth.mfa_factors'), isTrue);
    });

    test('本番未確認であることを明記している', () {
      final plan = readSourceSync('docs/ops/OPS_ADMIN_TEST_PLAN.md');
      expect(plan.contains('自動テストを実行していない'), isTrue);
      expect(plan.contains('BLOCKED'), isTrue);
    });
  });
}
