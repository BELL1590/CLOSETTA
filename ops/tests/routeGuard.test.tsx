import { render, screen } from '@testing-library/react';
import { Route, Routes } from 'react-router';
import { describe, expect, it } from 'vitest';

import { RouteGuard } from '../src/components/RouteGuard';
import { PermissionGate } from '../src/components/PermissionGate';
import { Harness, makeContext, makeSession } from './testHarness';
import type { AdminSessionState } from '../src/features/auth/adminSession';

function renderGuarded(state: AdminSessionState, permission?: 'audit.read') {
  return render(
    <Harness session={makeSession(state)} initialEntries={['/protected']}>
      <Routes>
        <Route
          path="/protected"
          element={
            <RouteGuard {...(permission ? { permission } : {})}>
              <p>保護された画面</p>
            </RouteGuard>
          }
        />
        <Route path="/login" element={<p>ログイン画面</p>} />
        <Route path="/mfa" element={<p>MFA画面</p>} />
        <Route path="/unauthorized" element={<p>権限なし画面</p>} />
      </Routes>
    </Harness>,
  );
}

describe('RouteGuard', () => {
  it('判定中は保護画面を出さない', () => {
    renderGuarded({ status: 'loading' });
    expect(screen.queryByText('保護された画面')).toBeNull();
    expect(screen.getByText('読み込み中…')).toBeTruthy();
  });

  it('未ログインは /login へ', () => {
    renderGuarded({ status: 'signed_out' });
    expect(screen.getByText('ログイン画面')).toBeTruthy();
    expect(screen.queryByText('保護された画面')).toBeNull();
  });

  it('管理者でないユーザーは /unauthorized へ', () => {
    renderGuarded({ status: 'forbidden' });
    expect(screen.getByText('権限なし画面')).toBeTruthy();
    expect(screen.queryByText('保護された画面')).toBeNull();
  });

  it('AAL1 の管理者は /mfa へ（Dashboard を見せない）', () => {
    renderGuarded({
      status: 'admin',
      context: makeContext({ aal: 'aal1', mfaRequired: true, permissions: [] }),
    });
    expect(screen.getByText('MFA画面')).toBeTruthy();
    expect(screen.queryByText('保護された画面')).toBeNull();
  });

  it('無効化された管理者は /unauthorized へ', () => {
    renderGuarded({
      status: 'admin',
      context: makeContext({ isActive: false }),
    });
    expect(screen.getByText('権限なし画面')).toBeTruthy();
  });

  it('AAL2 の管理者は保護画面へ入れる', () => {
    renderGuarded({ status: 'admin', context: makeContext() });
    expect(screen.getByText('保護された画面')).toBeTruthy();
  });

  it('権限が無ければ AAL2 でも /unauthorized へ', () => {
    renderGuarded(
      {
        status: 'admin',
        context: makeContext({ role: 'support', permissions: ['dashboard.read'] }),
      },
      'audit.read',
    );
    expect(screen.getByText('権限なし画面')).toBeTruthy();
    expect(screen.queryByText('保護された画面')).toBeNull();
  });

  it('権限があれば入れる', () => {
    renderGuarded({ status: 'admin', context: makeContext() }, 'audit.read');
    expect(screen.getByText('保護された画面')).toBeTruthy();
  });

  it('接続エラーでも内部詳細を出さない', () => {
    renderGuarded({ status: 'error', code: 'OPS_UNEXPECTED' });
    const alert = screen.getByRole('alert');
    expect(alert.textContent).toContain('OPS_UNEXPECTED');
    expect(alert.textContent).not.toContain('select');
    expect(alert.textContent).not.toContain('admin_users');
  });
});

describe('PermissionGate', () => {
  function renderGate(state: AdminSessionState) {
    return render(
      <Harness session={makeSession(state)}>
        <PermissionGate permission="refund.approve" fallback={<p>非表示</p>}>
          <p>返金ボタン</p>
        </PermissionGate>
      </Harness>,
    );
  }

  it('権限が無ければ表示しない', () => {
    renderGate({ status: 'admin', context: makeContext() });
    expect(screen.queryByText('返金ボタン')).toBeNull();
    expect(screen.getByText('非表示')).toBeTruthy();
  });

  it('権限があれば表示する', () => {
    renderGate({
      status: 'admin',
      context: makeContext({ role: 'billing', permissions: ['refund.approve'] }),
    });
    expect(screen.getByText('返金ボタン')).toBeTruthy();
  });

  it('AAL1 では権限があっても表示しない', () => {
    renderGate({
      status: 'admin',
      context: makeContext({
        role: 'billing',
        aal: 'aal1',
        mfaRequired: true,
        permissions: ['refund.approve'],
      }),
    });
    expect(screen.queryByText('返金ボタン')).toBeNull();
  });
});
