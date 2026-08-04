import { describe, expect, it } from 'vitest';

import {
  decideAccess,
  hasAnyPermission,
  hasPermission,
  maskEmail,
  shortenId,
} from '../src/lib/permissions';
import type { AdminContext } from '../src/types/admin';

function context(overrides: Partial<AdminContext> = {}): AdminContext {
  return {
    userId: '11111111-2222-3333-4444-555555555555',
    displayName: 'Owner',
    role: 'owner',
    isActive: true,
    aal: 'aal2',
    mfaRequired: false,
    permissions: ['dashboard.read', 'audit.read', 'system.read'],
    serverTime: '2026-08-04T00:00:00Z',
    ...overrides,
  };
}

describe('hasPermission', () => {
  it('AAL2 の有効な管理者は付与された権限を持つ', () => {
    expect(hasPermission(context(), 'dashboard.read')).toBe(true);
  });

  it('付与されていない権限は false', () => {
    expect(hasPermission(context(), 'refund.approve')).toBe(false);
  });

  it('AAL1 ではすべて false（UI 側でも AAL2 を要求する）', () => {
    const aal1 = context({ aal: 'aal1', mfaRequired: true });
    expect(hasPermission(aal1, 'dashboard.read')).toBe(false);
    expect(hasPermission(aal1, 'audit.read')).toBe(false);
  });

  it('無効化された管理者はすべて false', () => {
    expect(hasPermission(context({ isActive: false }), 'dashboard.read')).toBe(
      false,
    );
  });

  it('コンテキストが無ければ false', () => {
    expect(hasPermission(null, 'dashboard.read')).toBe(false);
  });

  it('hasAnyPermission はいずれかを満たせば true', () => {
    expect(hasAnyPermission(context(), ['refund.approve', 'audit.read'])).toBe(
      true,
    );
    expect(
      hasAnyPermission(context(), ['refund.approve', 'ai.route.write']),
    ).toBe(false);
  });
});

describe('decideAccess', () => {
  it('未ログインは /login', () => {
    expect(decideAccess({ hasSession: false, context: null })).toEqual({
      allow: false,
      redirectTo: '/login',
    });
  });

  it('ログイン済みでも管理者でなければ /unauthorized', () => {
    expect(decideAccess({ hasSession: true, context: null })).toEqual({
      allow: false,
      redirectTo: '/unauthorized',
    });
  });

  it('無効化された管理者は /unauthorized', () => {
    expect(
      decideAccess({ hasSession: true, context: context({ isActive: false }) }),
    ).toEqual({ allow: false, redirectTo: '/unauthorized' });
  });

  it('AAL1 の管理者は /mfa', () => {
    expect(
      decideAccess({
        hasSession: true,
        context: context({ aal: 'aal1', mfaRequired: true, permissions: [] }),
      }),
    ).toEqual({ allow: false, redirectTo: '/mfa' });
  });

  it('AAL2 でも権限が無ければ /unauthorized', () => {
    expect(
      decideAccess({
        hasSession: true,
        context: context(),
        permission: 'refund.approve',
      }),
    ).toEqual({ allow: false, redirectTo: '/unauthorized' });
  });

  it('AAL2 かつ権限があれば許可', () => {
    expect(
      decideAccess({
        hasSession: true,
        context: context(),
        permission: 'dashboard.read',
      }),
    ).toEqual({ allow: true });
  });
});

describe('表示のマスク', () => {
  it('内部IDは先頭8文字だけ表示する', () => {
    expect(shortenId('11111111-2222-3333-4444-555555555555')).toBe('11111111…');
  });

  it('短いIDはそのまま', () => {
    expect(shortenId('abc')).toBe('abc');
  });

  it('メールはローカル部をマスクする', () => {
    expect(maskEmail('operator@example.com')).toBe('o***@example.com');
  });

  it('メール形式でなければ全マスク', () => {
    expect(maskEmail('not-an-email')).toBe('***');
  });
});
