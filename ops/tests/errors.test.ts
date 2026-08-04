import { describe, expect, it } from 'vitest';

import { opsErrorMessage, toOpsErrorCode } from '../src/lib/errors';

describe('toOpsErrorCode', () => {
  it('42501（insufficient_privilege）は FORBIDDEN', () => {
    expect(toOpsErrorCode({ code: '42501', message: 'admin access denied' })).toBe(
      'OPS_FORBIDDEN',
    );
  });

  it('HTTP 403 は FORBIDDEN', () => {
    expect(toOpsErrorCode({ status: 403 })).toBe('OPS_FORBIDDEN');
  });

  it('HTTP 401 は FORBIDDEN', () => {
    expect(toOpsErrorCode({ status: 401 })).toBe('OPS_FORBIDDEN');
  });

  it('通信失敗は NETWORK', () => {
    expect(toOpsErrorCode(new TypeError('Failed to fetch'))).toBe('OPS_NETWORK');
  });

  it('未知の例外は UNEXPECTED', () => {
    expect(toOpsErrorCode(new Error('relation "users" does not exist'))).toBe(
      'OPS_UNEXPECTED',
    );
  });

  it('null / 文字列も安全に扱う', () => {
    expect(toOpsErrorCode(null)).toBe('OPS_UNEXPECTED');
    expect(toOpsErrorCode('boom')).toBe('OPS_UNEXPECTED');
  });
});

describe('opsErrorMessage', () => {
  const codes = [
    'OPS_AUTH_FAILED',
    'OPS_FORBIDDEN',
    'OPS_MFA_REQUIRED',
    'OPS_NOT_CONFIGURED',
    'OPS_NETWORK',
    'OPS_UNEXPECTED',
  ] as const;

  it('すべてのコードに日本語の固定文言がある', () => {
    for (const code of codes) {
      expect(opsErrorMessage(code).length).toBeGreaterThan(0);
    }
  });

  it('内部詳細（SQL・テーブル名・スタック・JWT）を含まない', () => {
    const banned = [
      'select',
      'insert',
      'relation',
      'admin_users',
      'auth.uid',
      'stack',
      'jwt',
      'service_role',
    ];
    for (const code of codes) {
      const message = opsErrorMessage(code).toLowerCase();
      for (const word of banned) {
        expect(message.includes(word)).toBe(false);
      }
    }
  });

  it('例外オブジェクトの本文をそのまま返さない', () => {
    const error = { code: '42501', message: 'permission denied for table users' };
    const message = opsErrorMessage(toOpsErrorCode(error));
    expect(message.includes('users')).toBe(false);
    expect(message.includes('permission denied')).toBe(false);
  });
});
