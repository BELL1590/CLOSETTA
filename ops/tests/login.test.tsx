import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { Route, Routes } from 'react-router';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const signInWithPassword = vi.fn();
const signOut = vi.fn();

vi.mock('../src/lib/supabase', () => ({
  getSupabase: () => ({
    auth: { signInWithPassword, signOut },
  }),
  resetSupabaseForTest: () => undefined,
}));

vi.mock('../src/lib/env', async (importOriginal) => {
  const original = await importOriginal<typeof import('../src/lib/env')>();
  return { ...original, isSupabaseConfigured: () => true };
});

const { LoginPage } = await import('../src/features/auth/LoginPage');
const { UnauthorizedPage } = await import('../src/features/auth/UnauthorizedPage');
const { Harness, makeContext, makeSession } = await import('./testHarness');
type AdminSessionState = import('../src/features/auth/adminSession').AdminSessionState;

function renderLogin(state: AdminSessionState, refresh = vi.fn(async () => undefined)) {
  return render(
    <Harness session={makeSession(state, { refresh })} initialEntries={['/login']}>
      <Routes>
        <Route path="/login" element={<LoginPage />} />
        <Route path="/dashboard" element={<p>ダッシュボード画面</p>} />
        <Route path="/unauthorized" element={<UnauthorizedPage />} />
      </Routes>
    </Harness>,
  );
}

beforeEach(() => {
  signInWithPassword.mockReset();
  signOut.mockReset();
});

describe('LoginPage', () => {
  it('メールとパスワードの入力欄を出す', () => {
    renderLogin({ status: 'signed_out' });
    expect(screen.getByLabelText('メールアドレス')).toBeTruthy();
    expect(screen.getByLabelText('パスワード')).toBeTruthy();
  });

  it('ログイン成功後にコンテキストを取り直す', async () => {
    const refresh = vi.fn(async () => undefined);
    signInWithPassword.mockResolvedValue({ data: {}, error: null });
    renderLogin({ status: 'signed_out' }, refresh);

    await userEvent.type(screen.getByLabelText('メールアドレス'), 'ops@example.com');
    await userEvent.type(screen.getByLabelText('パスワード'), 'password123');
    await userEvent.click(screen.getByRole('button', { name: 'ログイン' }));

    await waitFor(() => expect(refresh).toHaveBeenCalled());
    expect(signInWithPassword).toHaveBeenCalledWith({
      email: 'ops@example.com',
      password: 'password123',
    });
  });

  it('失敗理由を区別せず固定文言で返す', async () => {
    signInWithPassword.mockResolvedValue({
      data: null,
      error: { message: 'Invalid login credentials', status: 400 },
    });
    renderLogin({ status: 'signed_out' });

    await userEvent.type(screen.getByLabelText('メールアドレス'), 'ops@example.com');
    await userEvent.type(screen.getByLabelText('パスワード'), 'wrong');
    await userEvent.click(screen.getByRole('button', { name: 'ログイン' }));

    const alert = await screen.findByRole('alert');
    expect(alert.textContent).toContain('OPS_AUTH_FAILED');
    // Supabase の原文・メール・入力値を画面へ出さない。
    expect(alert.textContent).not.toContain('Invalid login credentials');
    expect(alert.textContent).not.toContain('ops@example.com');
    expect(alert.textContent).not.toContain('存在しません');
  });

  it('管理者ならダッシュボードへ遷移する', () => {
    renderLogin({ status: 'admin', context: makeContext() });
    expect(screen.getByText('ダッシュボード画面')).toBeTruthy();
  });

  it('非管理者は Unauthorized へ遷移する', () => {
    renderLogin({ status: 'forbidden' });
    expect(screen.getByText('アクセスできません')).toBeTruthy();
    expect(screen.queryByText('ダッシュボード画面')).toBeNull();
  });
});

describe('UnauthorizedPage', () => {
  it('不足している権限名を出さない', () => {
    render(
      <Harness session={makeSession({ status: 'forbidden' })}>
        <UnauthorizedPage />
      </Harness>,
    );
    const body = document.body.textContent ?? '';
    expect(body).toContain('OPS_FORBIDDEN');
    expect(body).not.toContain('admin_users');
    expect(body).not.toContain('dashboard.read');
    expect(body).not.toContain('is_admin');
  });

  it('ログアウトできる', async () => {
    const session = makeSession({ status: 'forbidden' });
    render(
      <Harness session={session}>
        <UnauthorizedPage />
      </Harness>,
    );
    await userEvent.click(screen.getByRole('button', { name: 'ログアウト' }));
    expect(session.signOut).toHaveBeenCalled();
  });
});
