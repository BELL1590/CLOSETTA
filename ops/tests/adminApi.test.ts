import { describe, expect, it } from 'vitest';

import { parseAdminContext, summarizeUserAgent } from '../src/lib/adminApi';

const base = {
  userId: '11111111-2222-3333-4444-555555555555',
  displayName: 'Owner',
  role: 'owner',
  isActive: true,
  aal: 'aal2',
  mfaRequired: false,
  permissions: ['dashboard.read', 'audit.read'],
  serverTime: '2026-08-04T00:00:00Z',
};

describe('parseAdminContext', () => {
  it('正常な応答をそのまま受け入れる', () => {
    const context = parseAdminContext(base);
    expect(context?.role).toBe('owner');
    expect(context?.permissions).toEqual(['dashboard.read', 'audit.read']);
    expect(context?.mfaRequired).toBe(false);
  });

  it('AAL1 なら permissions を空にする（サーバーが返しても落とす）', () => {
    const context = parseAdminContext({
      ...base,
      aal: 'aal1',
      mfaRequired: true,
      permissions: ['dashboard.read', 'admin.manage'],
    });
    expect(context?.permissions).toEqual([]);
    expect(context?.mfaRequired).toBe(true);
  });

  it('mfaRequired が false でも aal2 でなければ MFA 必須にする', () => {
    const context = parseAdminContext({
      ...base,
      aal: 'aal1',
      mfaRequired: false,
      permissions: ['dashboard.read'],
    });
    expect(context?.mfaRequired).toBe(true);
    expect(context?.permissions).toEqual([]);
  });

  it('未知の permission は捨てる', () => {
    const context = parseAdminContext({
      ...base,
      permissions: ['dashboard.read', 'god.mode'],
    });
    expect(context?.permissions).toEqual(['dashboard.read']);
  });

  it('未知の aal は unknown に落として MFA 必須にする', () => {
    const context = parseAdminContext({ ...base, aal: 'aal3' });
    expect(context?.aal).toBe('unknown');
    expect(context?.mfaRequired).toBe(true);
  });

  it('未知の role は受け付けない', () => {
    expect(parseAdminContext({ ...base, role: 'superuser' })).toBeNull();
  });

  it('形が違う応答は null', () => {
    expect(parseAdminContext(null)).toBeNull();
    expect(parseAdminContext({})).toBeNull();
    expect(parseAdminContext({ ...base, userId: '' })).toBeNull();
  });

  it('displayName は null を許容する', () => {
    expect(parseAdminContext({ ...base, displayName: null })?.displayName).toBeNull();
  });
});

describe('summarizeUserAgent', () => {
  it('ブラウザ名とOSだけに縮める', () => {
    expect(
      summarizeUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ),
    ).toBe('Chrome/Windows');
  });

  it('生の UA 文字列を含まない', () => {
    const raw =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15';
    const summary = summarizeUserAgent(raw);
    expect(summary).toBe('Safari/macOS');
    expect(summary.includes('Mozilla')).toBe(false);
    expect(summary.length).toBeLessThan(30);
  });

  it('未知の UA でも安全な値になる', () => {
    expect(summarizeUserAgent('')).toBe('Other/Other');
  });
});
