import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const testsDir = dirname(fileURLToPath(import.meta.url));
const migrationsDir = join(testsDir, '..', '..', 'supabase', 'migrations');

function readSql(name: string): string {
  return readFileSync(join(migrationsDir, name), 'utf8')
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n');
}

const ops = readSql('0028_ops_admin_rbac_audit.sql');
/// 空白の揺れを無視して部分一致を見るための正規化。
const opsFlat = ops.replace(/\s+/g, ' ');

describe('0028: 既存実装の互換', () => {
  it('既存 admin_users を drop / rename していない', () => {
    expect(/drop\s+table[^;]*admin_users/i.test(ops)).toBe(false);
    expect(/alter\s+table[^;]*admin_users[^;]*rename/i.test(ops)).toBe(false);
  });

  it('既存の SELECT ポリシー（本人のみ）を削除していない', () => {
    expect(ops.includes('drop policy if exists "admin_users_select_self"')).toBe(
      false,
    );
  });

  it('admin_users へ insert / update / delete ポリシーを作っていない', () => {
    const policies = ops.match(/create\s+policy\s+"[^"]+"\s+on\s+public\.admin_users[\s\S]*?;/gi);
    expect(policies).toBeNull();
  });

  it('既存 role 値（owner / support / readonly）を許可し続ける', () => {
    const match = /admin_users_role_check\s+check \(role in \(([^)]*)\)\)/.exec(
      opsFlat,
    );
    expect(match).not.toBeNull();
    const allowed = match?.[1] ?? '';
    for (const role of ['owner', 'support', 'readonly']) {
      expect(allowed).toContain(`'${role}'`);
    }
  });

  it('初期 Role 5 種をすべて許可する', () => {
    const match = /admin_users_role_check\s+check \(role in \(([^)]*)\)\)/.exec(
      opsFlat,
    );
    const allowed = match?.[1] ?? '';
    for (const role of [
      'owner',
      'operations_admin',
      'support',
      'billing',
      'readonly',
    ]) {
      expect(allowed).toContain(`'${role}'`);
    }
  });

  it('is_admin() の grant を狭めも広げもしていない', () => {
    expect(ops).toContain('grant execute on function public.is_admin() to authenticated');
    expect(ops).toContain('grant execute on function public.is_admin() to service_role');
    expect(ops).toContain('revoke all on function public.is_admin() from anon');
  });

  it('is_admin() は is_active を見る（無効化した管理者を締め出す）', () => {
    const body = /create or replace function public\.is_admin\(\)[\s\S]*?\$\$;/.exec(ops)?.[0] ?? '';
    expect(body).toContain('auth.uid()');
    expect(body).toContain('is_active');
    expect(body).toContain('security definer');
    expect(body).toContain('set search_path = public');
  });
});

describe('0028: AAL2 の強制', () => {
  it('has_admin_permission が aal2 を必須にする', () => {
    const body =
      /create or replace function public\.has_admin_permission\([\s\S]*?\$\$;/.exec(
        ops,
      )?.[0] ?? '';
    expect(body).toContain("auth.jwt() ->> 'aal'");
    expect(body).toContain("= 'aal2'");
    expect(body).toContain('is_active');
    expect(body).toContain('auth.uid()');
    // クライアントから user_id を受け取らない。
    expect(/p_user_id/.test(body)).toBe(false);
  });

  it('get_current_admin_context は AAL2 でなければ permissions を空で返す', () => {
    const body =
      /create or replace function public\.get_current_admin_context\(\)[\s\S]*?\$\$;/.exec(
        ops,
      )?.[0] ?? '';
    expect(body).toContain("v_aal = 'aal2'");
    expect(body).toContain("'[]'::jsonb");
    expect(body).toContain("errcode = '42501'");
  });

  it('ダッシュボード集計も dashboard.read（＝AAL2）を要求する', () => {
    const body =
      /create or replace function public\.get_ops_dashboard_summary\(\)[\s\S]*?\$\$;/.exec(
        ops,
      )?.[0] ?? '';
    expect(body).toContain("has_admin_permission('dashboard.read')");
    expect(body).toContain("errcode = '42501'");
  });
});

describe('0028: 監査ログの改ざん防止', () => {
  it('SELECT ポリシーだけを作る', () => {
    const policies =
      ops.match(/create policy "[^"]+" on public\.admin_audit_logs\s+for (\w+)/g) ??
      [];
    expect(policies.length).toBe(1);
    expect(policies[0]).toContain('for select');
  });

  it('SELECT は audit.read を要求する', () => {
    expect(opsFlat).toContain(
      "create policy \"admin_audit_logs_select\" on public.admin_audit_logs for select to authenticated using (public.has_admin_permission('audit.read'))",
    );
  });

  it('authenticated へ insert / update / delete を grant していない', () => {
    expect(ops).toContain(
      'revoke all on table public.admin_audit_logs from public, anon, authenticated',
    );
    expect(ops).toContain('grant select on table public.admin_audit_logs to authenticated');
    expect(
      /grant[^;]*(insert|update|delete)[^;]*admin_audit_logs[^;]*to authenticated/i.test(
        ops,
      ),
    ).toBe(false);
  });

  it('service_role にも delete / update を grant していない', () => {
    expect(ops).toContain(
      'grant select, insert on table public.admin_audit_logs to service_role',
    );
    expect(/grant[^;]*delete[^;]*admin_audit_logs/i.test(ops)).toBe(false);
  });

  it('RLS を有効化している', () => {
    expect(ops).toContain('alter table public.admin_audit_logs enable row level security');
  });
});

describe('0028: 監査ログの内容制限', () => {
  it('actor をクライアントから受け取らない', () => {
    const body =
      /create or replace function public\.log_admin_audit\([\s\S]*?\$\$;/.exec(ops)?.[0] ??
      '';
    expect(body).toContain('auth.uid()');
    expect(/p_actor_user_id|p_actor_role|p_aal\b/.test(body)).toBe(false);
  });

  it('ip_hash を引数に取らない（詐称できるため）', () => {
    const signature =
      /create or replace function public\.log_admin_audit\(([\s\S]*?)\) returns uuid/.exec(
        ops,
      )?.[1] ?? '';
    expect(signature.length).toBeGreaterThan(0);
    expect(signature.includes('p_ip_hash')).toBe(false);
  });

  it('Token・メールの混入を SQL 側で拒否する', () => {
    expect(ops).toContain('create or replace function public.assert_no_sensitive_text');
    expect(ops).toContain("must not contain an email address");
    expect(ops).toContain('must not contain a token');
    expect(ops).toContain('must not contain a credential');
    for (const field of [
      "'reason'",
      "'target_id'",
      "'user_agent_summary'",
      "'before_summary'",
      "'after_summary'",
    ]) {
      expect(ops).toContain(`assert_no_sensitive_text(${field}`);
    }
  });

  it('失敗操作も記録できる（result に failure / denied がある）', () => {
    expect(opsFlat).toContain("check (result in ('success', 'failure', 'denied'))");
  });

  it('絞り込み用の index がある', () => {
    for (const index of [
      'admin_audit_logs_created_idx',
      'admin_audit_logs_actor_idx',
      'admin_audit_logs_action_idx',
      'admin_audit_logs_result_idx',
    ]) {
      expect(ops).toContain(index);
    }
  });
});

describe('0028: Permission カタログの保護', () => {
  it('RLS 有効かつポリシーなし（definer 経由でのみ読める）', () => {
    expect(ops).toContain('alter table public.admin_permissions enable row level security');
    expect(ops).toContain(
      'alter table public.admin_role_permissions enable row level security',
    );
    expect(/create policy[^;]*on public\.admin_permissions/i.test(ops)).toBe(false);
    expect(/create policy[^;]*on public\.admin_role_permissions/i.test(ops)).toBe(false);
  });

  it('authenticated から全権限を revoke している', () => {
    expect(ops).toContain(
      'revoke all on table public.admin_permissions from public, anon, authenticated',
    );
    expect(ops).toContain(
      'revoke all on table public.admin_role_permissions from public, anon, authenticated',
    );
  });

  it('初期 Permission 20 種をすべて登録する', () => {
    for (const key of [
      'dashboard.read',
      'audit.read',
      'system.read',
      'faq.read',
      'faq.write',
      'ticket.read',
      'ticket.reply',
      'notification.read',
      'notification.preview',
      'notification.send',
      'incident.read',
      'incident.write',
      'billing.read',
      'refund.approve',
      'ai.read',
      'ai.route.write',
      'release.read',
      'release.write',
      'user.sensitive.read',
      'admin.manage',
    ]) {
      expect(ops).toContain(`('${key}',`);
    }
  });

  it('後続 Phase 用の高権限を owner 以外へ配っていない', () => {
    const mapping =
      /insert into public\.admin_role_permissions \(role, permission_key\) values([\s\S]*?)on conflict/.exec(
        ops,
      )?.[1] ?? '';
    expect(mapping.length).toBeGreaterThan(0);
    for (const permission of [
      'admin.manage',
      'user.sensitive.read',
      'ai.route.write',
    ]) {
      const rows = mapping.match(new RegExp(`\\('(\\w+)', '${permission.replace('.', '\\.')}'\\)`, 'g')) ?? [];
      expect(rows).toEqual([`('owner', '${permission}')`]);
    }
  });

  it('readonly に書き込み権限を与えていない', () => {
    const mapping =
      /insert into public\.admin_role_permissions \(role, permission_key\) values([\s\S]*?)on conflict/.exec(
        ops,
      )?.[1] ?? '';
    for (const permission of [
      'faq.write',
      'ticket.reply',
      'notification.send',
      'incident.write',
      'refund.approve',
      'release.write',
    ]) {
      expect(mapping.includes(`('readonly', '${permission}')`)).toBe(false);
    }
  });

  it('support に監査ログ・返金・配信実行を与えていない', () => {
    const mapping =
      /insert into public\.admin_role_permissions \(role, permission_key\) values([\s\S]*?)on conflict/.exec(
        ops,
      )?.[1] ?? '';
    for (const permission of ['audit.read', 'refund.approve', 'notification.send']) {
      expect(mapping.includes(`('support', '${permission}')`)).toBe(false);
    }
  });
});

describe('0028: security definer の作法', () => {
  it('すべての security definer 関数が search_path を固定する', () => {
    const definers =
      ops.match(/create or replace function public\.\w+\([\s\S]*?\$\$;/g) ?? [];
    expect(definers.length).toBeGreaterThanOrEqual(5);
    for (const fn of definers) {
      if (!fn.includes('security definer')) continue;
      expect(fn, fn.slice(0, 80)).toContain('set search_path = public');
    }
  });

  it('anon へ管理系 RPC を grant していない', () => {
    expect(/grant execute on function public\.\w+[^;]*to anon/i.test(ops)).toBe(false);
  });

  it('各 RPC が public / anon から revoke されている', () => {
    for (const fn of [
      'public.current_admin_aal()',
      'public.has_admin_permission(text)',
      'public.get_current_admin_context()',
      'public.get_ops_dashboard_summary()',
    ]) {
      expect(ops).toContain(`revoke all on function ${fn} from public, anon`);
    }
  });

  it('assert_no_sensitive_text は authenticated から revoke されている', () => {
    expect(opsFlat).toContain(
      'revoke all on function public.assert_no_sensitive_text(text, text) from public, anon, authenticated',
    );
  });
});

describe('既存 migration を書き換えていない', () => {
  it('0016 の admin_users / is_admin() 定義がそのまま残っている', () => {
    const legacy = readSql('0016_admin_dashboard.sql');
    expect(legacy).toContain('create table if not exists public.admin_users');
    expect(legacy).toContain('create policy "admin_users_select_self"');
    expect(legacy).toContain('create or replace function public.is_admin()');
  });

  it('0026 の一斉Push RLS と revoke がそのまま残っている', () => {
    const broadcasts = readSql('0026_notification_broadcasts.sql');
    expect(broadcasts).toContain(
      'using (auth.uid() = created_by and public.is_admin())',
    );
    expect(broadcasts).toContain('idempotency_key text not null unique');
    expect(broadcasts).toContain('revoke all on function');
  });

  it('0028 が既存の通知・課金テーブルへ触っていない', () => {
    for (const table of [
      'notification_jobs',
      'notification_settings',
      'device_push_tokens',
      'subscriptions',
      'revenuecat_webhook_events',
      'user_credit_balances',
    ]) {
      expect(
        new RegExp(`(alter|drop)\\s+table[^;]*${table}`, 'i').test(ops),
        `0028 が ${table} を変更している`,
      ).toBe(false);
    }
  });

  it('0028 は notification_broadcasts を参照するだけで変更しない', () => {
    expect(ops).toContain('from public.notification_broadcasts');
    expect(/(alter|drop)\s+table[^;]*notification_broadcasts/i.test(ops)).toBe(false);
    expect(/create policy[^;]*notification_broadcasts/i.test(ops)).toBe(false);
  });

  it('0028 は新しい migration 番号を使っている（既存を上書きしない）', () => {
    const files = readdirSync(migrationsDir).filter((name) =>
      /^\d{4}_.*\.sql$/.test(name),
    );
    const numbers = files.map((name) => name.slice(0, 4));
    expect(numbers.filter((n) => n === '0028')).toHaveLength(1);
  });
});
