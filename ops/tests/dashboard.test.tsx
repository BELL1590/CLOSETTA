import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';

const fetchDashboardSummary = vi.fn();

vi.mock('../src/lib/adminApi', () => ({
  fetchDashboardSummary: () => fetchDashboardSummary(),
  fetchAuditLogs: vi.fn(),
  logAdminAudit: vi.fn(),
}));

const { DashboardPage } = await import('../src/features/dashboard/DashboardPage');
const { SystemPage } = await import('../src/features/system/SystemPage');
const { AppLayout } = await import('../src/components/AppLayout');
const { Harness, makeContext, makeSession } = await import('./testHarness');
const { LATEST_MIGRATION_NUMBER, OPS_FEATURES } =
  await import('../src/lib/appMeta');

/// <dt>ラベル</dt><dd>値</dd> の組から値だけを取り出す。
function valueOf(label: string): string {
  const dt = screen.getByText(label);
  return dt.parentElement?.querySelector('dd')?.textContent ?? '';
}

const summary = {
  adminCount: 3,
  activeAdminCount: 2,
  auditCount24h: 17,
  auditFailureCount24h: 1,
  broadcastCount24h: 0,
  pushBroadcastAvailable: true,
  generatedAt: '2026-08-04T00:00:00Z',
};

describe('DashboardPage', () => {
  it('実データの件数を表示する', async () => {
    fetchDashboardSummary.mockResolvedValue(summary);
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <DashboardPage />
      </Harness>,
    );

    await waitFor(() => expect(screen.getByText('17')).toBeTruthy());
    expect(valueOf('管理者数')).toBe('3');
    expect(valueOf('有効な管理者数')).toBe('2');
    expect(valueOf('うち失敗・拒否')).toBe('1');
    expect(screen.getByText('利用可能')).toBeTruthy();
  });

  it('取得に失敗したら数値を出さずエラー表示にする（モック数値を出さない）', async () => {
    fetchDashboardSummary.mockRejectedValue({ code: '42501' });
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <DashboardPage />
      </Harness>,
    );

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toContain('OPS_FORBIDDEN');
    expect(screen.queryByText('管理者数')).toBeNull();
  });

  it('リポジトリの実測値（Flutter version / migration）を表示する', async () => {
    fetchDashboardSummary.mockResolvedValue(summary);
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <DashboardPage />
      </Harness>,
    );
    expect(screen.getByText('1.0.0')).toBeTruthy();
    expect(screen.getByText(LATEST_MIGRATION_NUMBER)).toBeTruthy();
  });

  // OPS-8 ですべての Ops 画面が実装済みになったため、
  // 未実装バッジは **出ない**のが正しい状態。
  // 表示の仕組み自体は OPS_FEATURES の status で駆動している。
  it('未実装の Phase が残っていない', async () => {
    fetchDashboardSummary.mockResolvedValue(summary);
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <DashboardPage />
      </Harness>,
    );
    expect(OPS_FEATURES.filter((f) => f.status === 'not_implemented')).toEqual(
      [],
    );
    expect(screen.queryByText(/^未実装（/)).toBeNull();
  });

  it('外部設定を未確認として表示する', async () => {
    fetchDashboardSummary.mockResolvedValue(summary);
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <DashboardPage />
      </Harness>,
    );
    expect(screen.getAllByText('未確認').length).toBeGreaterThanOrEqual(4);
  });
});

describe('SystemPage', () => {
  it('Secret 値を表示せず状態だけを出す', () => {
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <SystemPage />
      </Harness>,
    );
    const body = document.body.textContent ?? '';
    expect(body).toContain('システム状態');
    expect(body).not.toContain('service_role');
    expect(body).not.toContain('eyJ');
    expect(body).not.toContain('supabase.co');
    expect(body).toContain('未確認');
  });

  it('Feature Flag が Ops から変更できないことを明示する', () => {
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <SystemPage />
      </Harness>,
    );
    expect(document.body.textContent).toContain('Ops からは変更できません');
  });
});

describe('AppLayout', () => {
  it('セッション情報（管理者 / Role / AAL / 開始 / 最終更新）を表示する', () => {
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <AppLayout />
      </Harness>,
    );
    const body = document.body.textContent ?? '';
    expect(body).toContain('オーナー');
    expect(body).toContain('AAL2（二要素認証済み）');
    expect(body).toContain('セッション開始');
    expect(body).toContain('最終更新');
  });

  it('内部IDを全文表示しない', () => {
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext() })}>
        <AppLayout />
      </Harness>,
    );
    const body = document.body.textContent ?? '';
    expect(body).toContain('11111111…');
    expect(body).not.toContain('11111111-2222-3333-4444-555555555555');
  });

  it('権限のないメニューを出さない', () => {
    render(
      <Harness
        session={makeSession({
          status: 'admin',
          context: makeContext({
            role: 'support',
            permissions: ['dashboard.read', 'system.read', 'ticket.read'],
          }),
        })}
      >
        <AppLayout />
      </Harness>,
    );
    expect(screen.queryByText('監査ログ')).toBeNull();
    expect(screen.queryByText('管理者設定')).toBeNull();
    expect(screen.getByText('ダッシュボード')).toBeTruthy();
  });

  // OPS-8 ですべてのメニューが実装済みになったため、
  // バッジは付かないのが正しい状態。
  it('未実装バッジの付くメニューが残っていない', () => {
    render(
      <Harness session={makeSession({ status: 'admin', context: makeContext({
        permissions: ['dashboard.read', 'faq.read'],
      }) })}>
        <AppLayout />
      </Harness>,
    );
    expect(screen.queryByText('未実装')).toBeNull();
  });

  it('ログアウトで全キャッシュ破棄を呼ぶ', async () => {
    const session = makeSession({ status: 'admin', context: makeContext() });
    render(
      <Harness session={session}>
        <AppLayout />
      </Harness>,
    );
    await userEvent.click(screen.getByRole('button', { name: 'ログアウト' }));
    expect(session.signOut).toHaveBeenCalled();
  });
});
