import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  AUTH_BAN_STATES,
  BAN_FAILURE_NOTICE,
  CHANGE_TYPES,
  CONFIRM_CANCEL_INVITE,
  CONFIRM_DISABLE,
  CONFIRM_MFA_RESET,
  CONFIRM_REACTIVATE,
  DISABLE_NOT_DELETE_NOTICE,
  DISABLE_REASONS,
  FIXED_ADMIN_ROLES,
  IMMEDIATE_BLOCK_NOTICE,
  INVITABLE_ROLES,
  INVITE_MAX_SEND_COUNT,
  INVITE_RESEND_INTERVAL_MINUTES,
  LAST_OWNER_NOTICE,
  LAST_SEEN_NOTICE,
  MFA_RECOVERY_FLOW_NOTICE,
  MFA_RESET_REASONS,
  NO_SECRET_NOTICE,
  PERMISSION_MATRIX_READONLY_NOTICE,
  REVIEW_DECISIONS,
  SERVER_ONLY_NOTICE,
  TWO_PERSON_APPROVAL_NOTICE,
  canCancelInvitation,
  canResendInvitation,
  isInvitableRole,
  isStaleAdmin,
  isValidDisplayName,
  isValidEmail,
  isValidReviewPeriod,
  metricText,
  requiresTwoPersonApproval,
  safeMaskedEmail,
  shortAdminId,
} from '../src/features/admins/adminTypes';
import {
  AdminError,
  adminErrorMessage,
  toAdminErrorCode,
} from '../src/features/admins/adminApi';
import {
  adminOverviewSchema,
  permissionMatrixSchema,
} from '../src/features/admins/adminSchemas';
import {
  EXTERNAL_SETUP_ITEMS,
  LATEST_MIGRATION_FILE,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
} from '../src/lib/appMeta';
import { PERMISSION_KEYS } from '../src/types/admin';

const here = dirname(fileURLToPath(import.meta.url));
const srcDir = join(here, '..', 'src');

function read(relative: string): string {
  return readFileSync(join(srcDir, relative), 'utf8');
}

/// 行コメントを落として **実コード**だけを見る。
/// 「呼ばない」と書いた注釈で誤検知しないようにするため。
function stripComments(source: string): string {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('//'))
    .filter((line) => !line.trimStart().startsWith('///'))
    .join('\n');
}

const overviewPage = read('features/admins/AdminOverviewPage.tsx');
const listPage = read('features/admins/AdminListPage.tsx');
const invitationsPage = read('features/admins/AdminInvitationsPage.tsx');
const detailPage = read('features/admins/AdminDetailPage.tsx');
const reviewListPage = read('features/admins/AccessReviewListPage.tsx');
const reviewDetailPage = read('features/admins/AccessReviewDetailPage.tsx');
const matrixPage = read('features/admins/PermissionMatrixPage.tsx');
const securityPage = read('features/admins/SecurityEventsPage.tsx');
const adminApi = read('features/admins/adminApi.ts');
const adminActivity = read('features/admins/adminActivity.ts');
const adminTypes = read('features/admins/adminTypes.ts');
const adminSchemas = read('features/admins/adminSchemas.ts');
const routes = read('routes/routes.tsx');
const appLayout = read('components/AppLayout.tsx');

const allAdminSources = [
  overviewPage,
  listPage,
  invitationsPage,
  detailPage,
  reviewListPage,
  reviewDetailPage,
  matrixPage,
  securityPage,
  adminApi,
  adminActivity,
  adminTypes,
  adminSchemas,
].join('\n');

describe('管理者管理: Browser から Auth Admin API を呼ばない', () => {
  it('supabase.auth.admin の呼び出しが 1 件も無い', () => {
    expect(stripComments(allAdminSources)).not.toContain('auth.admin');
  });

  it('service_role を持ち込まない', () => {
    for (const ng of ['service_role', 'SERVICE_ROLE']) {
      expect(stripComments(allAdminSources)).not.toContain(ng);
    }
  });

  it('auth schema を直接参照しない', () => {
    const code = stripComments(allAdminSources);
    for (const ng of ['auth.users', 'auth.sessions', 'auth.mfa_factors']) {
      expect(code).not.toContain(ng);
    }
  });

  it('admin_users へ直接書き込まない', () => {
    const code = stripComments(adminApi);
    expect(code).not.toContain(".from('admin_users')");
    expect(code).not.toContain('.insert(');
    expect(code).not.toContain('.update(');
    expect(code).not.toContain('.delete(');
  });

  it('招待・無効化・再有効化・MFA 復旧は Edge Function 経由', () => {
    for (const fn of [
      'invite-ops-admin',
      'resend-ops-admin-invite',
      'cancel-ops-admin-invite',
      'disable-ops-admin',
      'reactivate-ops-admin',
      'request-ops-admin-mfa-reset',
      'execute-ops-admin-mfa-reset',
    ]) {
      expect(adminApi).toContain(`'${fn}'`);
      expect(adminApi).toContain('functions.invoke');
    }
  });

  it('サーバー専用であることを画面に明記する', () => {
    expect(SERVER_ONLY_NOTICE).toContain('サーバー側の専用処理');
    expect(SERVER_ONLY_NOTICE).toContain('直接呼ぶことはありません');
    expect(overviewPage).toContain('SERVER_ONLY_NOTICE');
    expect(invitationsPage).toContain('SERVER_ONLY_NOTICE');
    expect(detailPage).toContain('SERVER_ONLY_NOTICE');
  });
});

describe('管理者管理: Route Guard', () => {
  it('/settings が未実装ページのままになっていない', () => {
    const futureStart = routes.indexOf('const FUTURE_PAGES');
    const futureEnd = routes.indexOf('];', futureStart);
    const block = routes.slice(futureStart, futureEnd);
    expect(block).not.toContain("path: '/settings'");
  });

  it('8 つの Route を Lazy Load で用意する', () => {
    for (const page of [
      'AdminOverviewPage',
      'AdminListPage',
      'AdminInvitationsPage',
      'AdminDetailPage',
      'AccessReviewListPage',
      'AccessReviewDetailPage',
      'PermissionMatrixPage',
      'SecurityEventsPage',
    ]) {
      expect(routes).toContain(`const ${page} = lazy(() =>`);
    }
    for (const path of [
      '/settings',
      '/settings/admins',
      '/settings/admins/invitations',
      '/settings/admins/:adminId',
      '/settings/access-reviews',
      '/settings/access-reviews/:reviewId',
      '/settings/permissions',
      '/settings/security',
    ]) {
      expect(routes).toContain(`path="${path}"`);
    }
  });

  it('静的パスが動的パスより先にある', () => {
    expect(routes.indexOf('path="/settings/admins/invitations"')).toBeLessThan(
      routes.indexOf('path="/settings/admins/:adminId"'),
    );
  });

  it('閲覧と変更で必要な権限を分ける', () => {
    const settingsStart = routes.indexOf('path="/settings"');
    const block = routes.slice(settingsStart);
    // 招待とセキュリティ履歴は admin.manage。
    expect(block).toContain('path="/settings/admins/invitations"');
    const inviteIndex = block.indexOf('path="/settings/admins/invitations"');
    expect(block.slice(inviteIndex, inviteIndex + 300)).toContain(
      'permission="admin.manage"',
    );
    const securityIndex = block.indexOf('path="/settings/security"');
    expect(block.slice(securityIndex, securityIndex + 300)).toContain(
      'permission="admin.manage"',
    );
  });

  it('新しい Permission が定義されている', () => {
    expect([...PERMISSION_KEYS]).toContain('admin.read');
    expect([...PERMISSION_KEYS]).toContain('admin.access_review');
    expect([...PERMISSION_KEYS]).toContain('admin.manage');
  });

  it('サイドバーの管理者設定を実装済みにする', () => {
    expect(appLayout).toContain(
      "{ to: '/settings', label: '管理者設定', permission: 'admin.read', "
      + 'implemented: true },',
    );
  });
});

describe('管理者管理: 固定 Role と招待', () => {
  it('Role は 5 種類で固定', () => {
    expect([...FIXED_ADMIN_ROLES]).toEqual([
      'owner',
      'operations_admin',
      'support',
      'billing',
      'readonly',
    ]);
  });

  it('招待で owner を選べない', () => {
    expect([...INVITABLE_ROLES]).not.toContain('owner');
    expect(isInvitableRole('owner')).toBe(false);
    expect(isInvitableRole('readonly')).toBe(true);
    // 画面の選択肢も INVITABLE_ROLES から作る。
    expect(invitationsPage).toContain('INVITABLE_ROLES.map');
    expect(invitationsPage).not.toContain('value="owner"');
  });

  it('再送の上限と間隔を持つ', () => {
    expect(INVITE_MAX_SEND_COUNT).toBe(5);
    expect(INVITE_RESEND_INTERVAL_MINUTES).toBe(15);
  });

  it('accepted は再送も取消もできない', () => {
    expect(canResendInvitation('accepted')).toBe(false);
    expect(canCancelInvitation('accepted')).toBe(false);
    expect(canResendInvitation('invited')).toBe(true);
    expect(canCancelInvitation('invited')).toBe(true);
    expect(canCancelInvitation('cancelled')).toBe(false);
  });

  it('表示名にメールアドレスを入れさせない', () => {
    expect(isValidDisplayName('運用 太郎')).toBe(true);
    expect(isValidDisplayName('a@example.com')).toBe(false);
    expect(isValidDisplayName('')).toBe(false);
    expect(isValidDisplayName('あ'.repeat(41))).toBe(false);
    expect(isValidEmail('a@example.com')).toBe(true);
    expect(isValidEmail('not-an-email')).toBe(false);
  });

  it('取消の確認入力が固定されている', () => {
    expect(CONFIRM_CANCEL_INVITE).toBe('招待取消');
    expect(invitationsPage).toContain('CONFIRM_CANCEL_INVITE');
  });
});

describe('管理者管理: Masked Email 以外を出さない', () => {
  it('`*` を含まない値は表示しない', () => {
    expect(safeMaskedEmail('a***@e***.com')).toBe('a***@e***.com');
    expect(safeMaskedEmail('real@example.com')).toBe('-');
    expect(safeMaskedEmail(null)).toBe('-');
    expect(safeMaskedEmail('')).toBe('-');
  });

  it('一覧・詳細・招待で safeMaskedEmail を通す', () => {
    expect(listPage).toContain('safeMaskedEmail(');
    expect(detailPage).toContain('safeMaskedEmail(');
    expect(invitationsPage).toContain('safeMaskedEmail(');
  });

  it('Auth User ID 全文を出さない', () => {
    expect(shortAdminId('0123456789abcdef')).toBe('01234567');
    expect(detailPage).toContain('shortAdminId(');
  });

  it('Token / Factor ID / IP / User Agent を描画しない', () => {
    for (const ng of [
      'factorId',
      'factor_id',
      'accessToken',
      'refreshToken',
      'ipAddress',
      'userAgent',
      'mfaSecret',
      'inviteUrl',
      'inviteToken',
    ]) {
      expect(stripComments(allAdminSources)).not.toContain(ng);
    }
  });

  it('スキーマにも機微な項目を持たない', () => {
    const code = stripComments(adminSchemas);
    for (const ng of ['email:', 'token', 'factorId', 'jwt', 'password']) {
      expect(code).not.toContain(ng);
    }
  });

  it('非表示の方針を画面に明記する', () => {
    expect(NO_SECRET_NOTICE).toContain('メールアドレス全文');
    expect(NO_SECRET_NOTICE).toContain('Factor ID');
    expect(listPage).toContain('NO_SECRET_NOTICE');
    expect(securityPage).toContain('NO_SECRET_NOTICE');
  });
});

describe('管理者管理: 取得失敗時に 0 を出さない', () => {
  it('metricText は null を「-」にする', () => {
    expect(metricText(null)).toBe('-');
    expect(metricText(undefined)).toBe('-');
    expect(metricText(Number.NaN)).toBe('-');
    expect(metricText(0)).toBe('0');
    expect(metricText(1234)).toBe('1,234');
  });

  it('Overview のスキーマは件数を nullable にする', () => {
    const parsed = adminOverviewSchema.parse({
      activeAdminCount: null,
      disabledAdminCount: null,
      activeOwnerCount: null,
      roleCounts: {},
      mfaUnverifiedCount: null,
      staleAdminCount: null,
      pendingInvitationCount: null,
      authBanFailedCount: null,
      pendingChangeRequestCount: null,
      openAccessReview: null,
      generatedAt: '2026-08-06T00:00:00Z',
    });
    expect(parsed.pendingInvitationCount).toBeNull();
    expect(metricText(parsed.pendingInvitationCount)).toBe('-');
  });

  it('概要・一覧で metricText を使う', () => {
    expect(overviewPage).toContain('metricText(');
    expect(overviewPage).toContain('ADMIN_METRIC_UNAVAILABLE');
    expect(listPage).toContain('ADMIN_METRIC_UNAVAILABLE');
  });
});

describe('管理者管理: 二者承認と自己承認の禁止', () => {
  it('owner が絡む変更は二者承認', () => {
    expect(requiresTwoPersonApproval('readonly', 'owner')).toBe(true);
    expect(requiresTwoPersonApproval('owner', 'readonly')).toBe(true);
    expect(requiresTwoPersonApproval('support', 'billing')).toBe(false);
  });

  it('二者承認が必要な change_type を持つ', () => {
    for (const type of [
      'promote_to_owner',
      'demote_owner',
      'reactivate_admin',
      'mfa_factor_reset',
    ]) {
      expect([...CHANGE_TYPES]).toContain(type);
    }
  });

  it('自分の申請には承認ボタンを描画しない', () => {
    expect(detailPage).toContain('row.isOwnRequest || admin.isSelf');
    expect(detailPage).toContain('自分が申請したものは承認できません');
  });

  it('作成者はアクセスレビューを承認できない', () => {
    expect(reviewDetailPage).toContain('review.isOwnReview');
    expect(reviewDetailPage).toContain('自分が作成したレビューは承認できません');
  });

  it('二者承認の方針を画面に明記する', () => {
    expect(TWO_PERSON_APPROVAL_NOTICE).toContain('申請者とは別の管理者');
    expect(TWO_PERSON_APPROVAL_NOTICE).toContain('自分で承認することはできません');
    expect(detailPage).toContain('TWO_PERSON_APPROVAL_NOTICE');
  });

  it('自己承認のエラー文言を持つ', () => {
    expect(adminErrorMessage('OPS_ADMIN_SELF_APPROVAL_FORBIDDEN')).toContain(
      '自分が申請したものは承認できません',
    );
  });
});

describe('管理者管理: Owner 保護', () => {
  it('最終 Owner の注意書きを持つ', () => {
    expect(LAST_OWNER_NOTICE).toContain('有効なオーナーが 1 名');
    expect(LAST_OWNER_NOTICE).toContain('無効化・降格できません');
    expect(overviewPage).toContain('LAST_OWNER_NOTICE');
    expect(detailPage).toContain('LAST_OWNER_NOTICE');
  });

  it('最終 Owner の無効化ボタンを止める', () => {
    expect(detailPage).toContain('admin.isSelf || admin.isLastActiveOwner');
  });

  it('エラー文言が「先に別のオーナーを用意」と案内する', () => {
    expect(adminErrorMessage('OPS_ADMIN_LAST_OWNER_PROTECTED')).toContain(
      '先に別のオーナーを用意',
    );
  });
});

describe('管理者管理: 緊急無効化', () => {
  it('管理者無効化がアカウント削除でないと明記する', () => {
    expect(DISABLE_NOT_DELETE_NOTICE).toContain(
      'CLOSETTA アカウントの削除ではありません',
    );
    expect(DISABLE_NOT_DELETE_NOTICE).toContain('データは');
    expect(overviewPage).toContain('DISABLE_NOT_DELETE_NOTICE');
    expect(detailPage).toContain('DISABLE_NOT_DELETE_NOTICE');
  });

  it('DB 側で即時遮断されると明記する', () => {
    expect(IMMEDIATE_BLOCK_NOTICE).toContain('is_active');
    expect(IMMEDIATE_BLOCK_NOTICE).toContain('アクセストークンが残っていても');
    expect(IMMEDIATE_BLOCK_NOTICE).toContain('そのあとにログイン禁止');
    expect(detailPage).toContain('IMMEDIATE_BLOCK_NOTICE');
  });

  it('Ban 失敗でも Active へ戻さないと明記する', () => {
    expect(BAN_FAILURE_NOTICE).toContain('管理権限は無効のまま');
    expect(BAN_FAILURE_NOTICE).toContain('有効へ戻すことはありません');
    expect(detailPage).toContain('BAN_FAILURE_NOTICE');
    expect(adminErrorMessage('OPS_ADMIN_AUTH_BAN_FAILED')).toContain(
      '管理権限は無効のままです',
    );
  });

  it('確認入力と理由の allowlist を持つ', () => {
    expect(CONFIRM_DISABLE).toBe('無効化');
    expect(detailPage).toContain('CONFIRM_DISABLE');
    expect([...DISABLE_REASONS]).toHaveLength(8);
    expect([...DISABLE_REASONS]).toContain('security_incident');
  });

  it('Auth Ban の状態を文字で示す', () => {
    expect([...AUTH_BAN_STATES]).toEqual([
      'none',
      'banned',
      'ban_failed',
      'unban_failed',
    ]);
    expect(listPage).toContain('authBanStateLabel(');
  });
});

describe('管理者管理: 再有効化と MFA 復旧', () => {
  it('再有効化の確認入力を持つ', () => {
    expect(CONFIRM_REACTIVATE).toBe('再有効化');
    expect(detailPage).toContain('CONFIRM_REACTIVATE');
  });

  it('承認済み申請が無いと再有効化を実行できない', () => {
    expect(detailPage).toContain("changeType === 'reactivate_admin'");
    expect(detailPage).toContain("row.status === 'approved'");
    expect(adminErrorMessage('OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED'))
      .toContain('別の管理者による承認');
  });

  it('MFA 復旧の確認入力と理由を持つ', () => {
    expect(CONFIRM_MFA_RESET).toBe('MFA復旧');
    expect(detailPage).toContain('CONFIRM_MFA_RESET');
    expect([...MFA_RESET_REASONS]).toContain('mfa_lost');
    expect([...MFA_RESET_REASONS]).not.toContain('employment_ended');
  });

  it('MFA 復旧の順序を画面に明記する', () => {
    expect(MFA_RECOVERY_FLOW_NOTICE).toContain('対象を無効化');
    expect(MFA_RECOVERY_FLOW_NOTICE).toContain('再登録');
    expect(MFA_RECOVERY_FLOW_NOTICE).toContain(
      '削除しただけでは管理機能を使えるようになりません',
    );
    expect(detailPage).toContain('MFA_RECOVERY_FLOW_NOTICE');
  });

  it('Factor ID を扱わず件数だけを出す', () => {
    expect(detailPage).toContain('deletedFactorCount');
    expect(stripComments(detailPage)).not.toContain('factorId');
  });
});

describe('管理者管理: Permission Matrix は読み取り専用', () => {
  it('readOnly を既定 true で受け取る', () => {
    const parsed = permissionMatrixSchema.parse({
      permissions: [],
      roles: {},
      readOnly: true,
    });
    expect(parsed.readOnly).toBe(true);
  });

  it('編集用の入力要素を置かない', () => {
    for (const ng of ['<input', '<select', '<textarea', 'checkbox', 'onChange']) {
      expect(matrixPage).not.toContain(ng);
    }
  });

  it('書き込み API を用意しない', () => {
    for (const ng of [
      'set_ops_role_permission',
      'update_ops_role_permission',
      'grant_ops_permission',
      'revoke_ops_permission',
    ]) {
      expect(adminApi).not.toContain(ng);
    }
  });

  it('読み取り専用であることを明記する', () => {
    expect(PERMISSION_MATRIX_READONLY_NOTICE).toContain('読み取り専用');
    expect(PERMISSION_MATRIX_READONLY_NOTICE).toContain('migration');
    expect(matrixPage).toContain('PERMISSION_MATRIX_READONLY_NOTICE');
  });
});

describe('管理者管理: アクセスレビュー', () => {
  it('判断の選択肢が 4 つ', () => {
    expect([...REVIEW_DECISIONS]).toEqual([
      'retain',
      'change_role',
      'disable',
      'needs_followup',
    ]);
  });

  it('対象期間の形式を検証する', () => {
    expect(isValidReviewPeriod('2026-Q3')).toBe(true);
    expect(isValidReviewPeriod('2026-Q5')).toBe(false);
    expect(isValidReviewPeriod('2026-03')).toBe(false);
  });

  it('未判断があると提出できない', () => {
    expect(reviewDetailPage).toContain('undecided > 0');
    expect(adminErrorMessage('OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE')).toContain(
      'すべての項目に判断を記録',
    );
  });

  it('レビューでは Role を変更しないと明記する', () => {
    expect(reviewDetailPage).toContain('この画面では実行しません');
    expect(reviewListPage).toContain('Role の変更や無効化は');
  });

  it('90 日以上未使用を目安として示す', () => {
    expect(isStaleAdmin(null)).toBe(true);
    expect(isStaleAdmin(new Date().toISOString())).toBe(false);
    expect(listPage).toContain('isStaleAdmin(');
    expect(reviewDetailPage).toContain('isStaleAdmin(');
  });
});

describe('管理者管理: Activity', () => {
  it('粗い Route カテゴリだけを送る', () => {
    expect(adminActivity).toContain('record_ops_admin_activity');
    expect(adminActivity).toContain('routeCategory');
    const code = stripComments(adminActivity);
    for (const ng of ['location.search', 'navigator.userAgent', 'referrer']) {
      expect(code).not.toContain(ng);
    }
  });

  it('AppLayout から Route カテゴリを渡す', () => {
    expect(appLayout).toContain('routeCategoryOf(');
    expect(appLayout).toContain('recordAdminActivity(');
  });

  it('オンライン中と断定しない', () => {
    expect(LAST_SEEN_NOTICE).toContain('目安');
    expect(LAST_SEEN_NOTICE).toContain('現在オンラインであることを示すもので');
    expect(listPage).toContain('LAST_SEEN_NOTICE');
  });
});

describe('管理者管理: エラーコード', () => {
  it('16 種のコードを文言に持つ', () => {
    for (const code of [
      'OPS_ADMIN_FORBIDDEN',
      'OPS_ADMIN_NOT_FOUND',
      'OPS_ADMIN_INVITE_DUPLICATE',
      'OPS_ADMIN_INVITE_RATE_LIMITED',
      'OPS_ADMIN_INVITE_FAILED',
      'OPS_ADMIN_INVALID_ROLE',
      'OPS_ADMIN_SELF_CHANGE_FORBIDDEN',
      'OPS_ADMIN_LAST_OWNER_PROTECTED',
      'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN',
      'OPS_ADMIN_VERSION_CONFLICT',
      'OPS_ADMIN_AUTH_BAN_FAILED',
      'OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED',
      'OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED',
      'OPS_ADMIN_MFA_FACTOR_NOT_FOUND',
      'OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE',
      'OPS_ADMIN_UNEXPECTED',
    ] as const) {
      expect(adminErrorMessage(code).length).toBeGreaterThan(0);
    }
  });

  it('楽観ロックの衝突を専用コードにする', () => {
    expect(toAdminErrorCode({ code: '40001' })).toBe(
      'OPS_ADMIN_VERSION_CONFLICT',
    );
    expect(toAdminErrorCode(new AdminError('OPS_ADMIN_FORBIDDEN'))).toBe(
      'OPS_ADMIN_FORBIDDEN',
    );
    expect(toAdminErrorCode({ status: 403 })).toBe('OPS_ADMIN_FORBIDDEN');
    expect(toAdminErrorCode('壊れた値')).toBe('OPS_ADMIN_UNEXPECTED');
  });

  it('Provider 応答全文を UI へ渡さない', () => {
    expect(adminApi).toContain('edgeErrorCode');
    expect(adminApi).toContain('z.object({ code: z.string() })');
  });
});

describe('管理者管理: appMeta', () => {
  it('最新 migration を 0039 にする', () => {
    // OPS-HARDEN-2 で 0039（public table 権限の Correction）を追加した。
    expect(LATEST_MIGRATION_NUMBER).toBe('0039');
    expect(LATEST_MIGRATION_FILE).toBe('0039_harden_public_table_privileges.sql');
  });

  it('管理者設定を実装済みにする', () => {
    const settings = OPS_FEATURES.find((f) => f.key === 'settings');
    expect(settings?.status).toBe('available');
    expect(settings?.phase).toBe('OPS-8');
  });

  it('外部設定の未確認項目に管理者系を加える', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('0028〜0038');
    expect(joined).toContain('管理者系7関数');
    expect(joined).toContain('SMTP');
    expect(joined).toContain('招待メール');
    expect(joined).toContain('Auth Ban');
    expect(joined).toContain('MFA Factor 削除');
  });
});
