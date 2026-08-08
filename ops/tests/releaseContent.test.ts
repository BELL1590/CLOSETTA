import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  ALLOWED_RELEASE_TRANSITIONS,
  CHECKLIST_CATEGORIES,
  CHECKLIST_STATUSES,
  CONFIRM_CANCEL_POLICY,
  CONFIRM_REQUIRED_UPDATE,
  CONFIRM_STORE_AVAILABILITY,
  CONTENT_VIOLATION_LABELS,
  MANUAL_RECORD_STATUSES,
  NO_AUTOMATION_NOTICE,
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_METRIC_UNAVAILABLE,
  RELEASE_STATUSES,
  REQUIRED_UPDATE_REQUIREMENTS,
  STORE_CONFIRMATION_NOTICE,
  UPDATE_POLICY_MODES,
  ZERO_GRACE_REASONS,
  channelsFor,
  checklistCategoryLabel,
  findContentViolations,
  isChannelAllowed,
  isChecklistReady,
  isValidBuildNumber,
  isValidCommitSha,
  isValidVersionName,
  isManualRecordStatus,
  metricText,
  nextStatusesFor,
  policyIssueLabel,
  policyStatusLabel,
  releaseStatusLabel,
} from '../src/features/releases/releaseTypes';
import {
  ReleaseError,
  releaseErrorMessage,
  toReleaseErrorCode,
} from '../src/features/releases/releaseApi';
import {
  releaseDetailSchema,
  releaseSummarySchema,
  updatePolicyDetailSchema,
} from '../src/features/releases/releaseSchemas';
import {
  EXTERNAL_SETUP_ITEMS,
  LATEST_MIGRATION_FILE,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
} from '../src/lib/appMeta';
import { PERMISSION_KEYS } from '../src/types/admin';

const here = dirname(fileURLToPath(import.meta.url));
const srcDir = join(here, '..', 'src');
const repoRoot = join(here, '..', '..');

function read(relative: string): string {
  return readFileSync(join(srcDir, relative), 'utf8');
}

const listPage = read('features/releases/ReleaseListPage.tsx');
const editorPage = read('features/releases/ReleaseEditorPage.tsx');
const detailPage = read('features/releases/ReleaseDetailPage.tsx');
const checklistPage = read('features/releases/ReleaseChecklistPage.tsx');
const policyListPage = read('features/releases/UpdatePolicyListPage.tsx');
const policyEditorPage = read('features/releases/UpdatePolicyEditorPage.tsx');
const policyDetailPage = read('features/releases/UpdatePolicyDetailPage.tsx');
const releaseApi = read('features/releases/releaseApi.ts');
const releaseTypes = read('features/releases/releaseTypes.ts');
const routes = read('routes/routes.tsx');

const allReleaseSources = [
  listPage,
  editorPage,
  detailPage,
  checklistPage,
  policyListPage,
  policyEditorPage,
  policyDetailPage,
  releaseApi,
  releaseTypes,
  read('features/releases/releaseSchemas.ts'),
].join('\n');

describe('リリース管理: Ops の状態はストアの状態ではない', () => {
  it('固定文言を用意している', () => {
    expect(OPS_NOT_STORE_DISCLAIMER).toContain('実際の App Store');
    expect(OPS_NOT_STORE_DISCLAIMER).toContain('状態そのものではありません');
    expect(NO_AUTOMATION_NOTICE).toContain('連携していません');
    expect(NO_AUTOMATION_NOTICE).toContain('自動提出');
  });

  it('一覧・作成・詳細に常時表示する', () => {
    expect(listPage).toContain('OPS_NOT_STORE_DISCLAIMER');
    expect(editorPage).toContain('OPS_NOT_STORE_DISCLAIMER');
    expect(detailPage).toContain('OPS_NOT_STORE_DISCLAIMER');
    expect(policyListPage).toContain('OPS_NOT_STORE_DISCLAIMER');
  });

  it('submitted 以降は手動記録であると示す', () => {
    for (const status of MANUAL_RECORD_STATUSES) {
      expect(isManualRecordStatus(status)).toBe(true);
    }
    expect(isManualRecordStatus('draft')).toBe(false);
    expect(detailPage).toContain('isManualRecordStatus');
    expect(detailPage).toContain('手動で記録した値');
  });
});

describe('リリース管理: ストア API を呼ばない', () => {
  it('外部ストア API の呼び出しが無い', () => {
    for (const ng of [
      'appstoreconnect',
      'api.appstoreconnect.apple.com',
      'androidpublisher',
      'googleapis.com/androidpublisher',
      'api.codemagic.io',
      'codemagic.io',
    ]) {
      expect(allReleaseSources.toLowerCase()).not.toContain(ng.toLowerCase());
    }
  });

  it('fetch で外部 API を叩いていない', () => {
    expect(allReleaseSources).not.toContain('fetch(');
    expect(allReleaseSources).not.toContain('functions.invoke');
  });
});

describe('リリース管理: Secret / 証明書 / 任意 URL を扱わない', () => {
  it('入力欄も型も無い', () => {
    for (const ng of [
      'privateKey',
      'private_key',
      'certificate',
      'provisioningProfile',
      'provisioning_profile',
      'mobileprovision',
      'storeCredential',
      'apiToken',
      'apiKey',
      'service_role',
      'storeUrl',
      'store_url',
    ]) {
      expect(allReleaseSources).not.toContain(ng);
    }
  });

  it('Evidence の注意書きがある', () => {
    expect(releaseTypes).toContain('Secret の値・証明書・Private Key');
    expect(checklistPage).toContain('EVIDENCE_DISCLAIMER');
    expect(editorPage).toContain('EVIDENCE_DISCLAIMER');
  });

  it('Commit SHA は hex のみ', () => {
    expect(isValidCommitSha('0a3c2e0')).toBe(true);
    expect(isValidCommitSha('0a3c2e0a78a8894d489ee41c761cad64765a5255')).toBe(
      true,
    );
    expect(isValidCommitSha('https://github.com/x/y')).toBe(false);
    expect(isValidCommitSha('ZZZZZZZ')).toBe(false);
  });
});

describe('リリース管理: Platform と Channel', () => {
  it('Android では TestFlight を選べない', () => {
    expect(channelsFor('android')).not.toContain('testflight');
    expect(isChannelAllowed('android', 'testflight')).toBe(false);
  });

  it('iOS ではクローズドテストを選べない', () => {
    expect(channelsFor('ios')).not.toContain('closed_test');
    expect(isChannelAllowed('ios', 'closed_test')).toBe(false);
  });

  it('本番はどちらでも選べる', () => {
    expect(isChannelAllowed('android', 'production')).toBe(true);
    expect(isChannelAllowed('ios', 'production')).toBe(true);
  });
});

describe('リリース管理: Version と Build', () => {
  it('SemVer を検証する', () => {
    expect(isValidVersionName('1.0.0')).toBe(true);
    expect(isValidVersionName('1.10.0')).toBe(true);
    expect(isValidVersionName('1.0.0-beta.1')).toBe(true);
    expect(isValidVersionName('1.0')).toBe(false);
    expect(isValidVersionName('v1.0.0')).toBe(false);
  });

  it('Build Number は 1 以上の整数だけ', () => {
    expect(isValidBuildNumber(1)).toBe(true);
    expect(isValidBuildNumber(1234)).toBe(true);
    expect(isValidBuildNumber(0)).toBe(false);
    expect(isValidBuildNumber(-1)).toBe(false);
    expect(isValidBuildNumber(1.5)).toBe(false);
  });

  it('更新判定が Build Number であると画面で示す', () => {
    expect(editorPage).toContain('バージョン文字列では比較しません');
    expect(policyEditorPage).toContain('辞書順比較はしません');
  });
});

describe('リリース管理: 状態遷移', () => {
  it('13 状態を持つ', () => {
    expect(RELEASE_STATUSES).toHaveLength(13);
  });

  it('遷移表が DB と同じ形をしている', () => {
    expect(ALLOWED_RELEASE_TRANSITIONS.draft).toEqual(['qa', 'cancelled']);
    expect(ALLOWED_RELEASE_TRANSITIONS.in_review).toEqual([
      'store_approved',
      'rejected',
    ]);
    expect(ALLOWED_RELEASE_TRANSITIONS.live).toEqual(['halted', 'superseded']);
    expect(ALLOWED_RELEASE_TRANSITIONS.cancelled).toEqual([]);
  });

  it('未知の状態からは進めない', () => {
    expect(nextStatusesFor('unknown')).toEqual([]);
  });

  it('ラベルが日本語になる', () => {
    expect(releaseStatusLabel('ready_for_approval')).toBe('承認待ち');
    expect(releaseStatusLabel('live')).toContain('公開中');
  });
});

describe('リリース管理: チェックリスト', () => {
  it('16 カテゴリを持つ', () => {
    expect(CHECKLIST_CATEGORIES).toHaveLength(16);
    expect([...CHECKLIST_CATEGORIES]).toContain('ai');
    expect(checklistCategoryLabel('ai')).toContain('OPS-6');
  });

  it('5 状態を持つ', () => {
    expect([...CHECKLIST_STATUSES]).toEqual([
      'pending',
      'passed',
      'failed',
      'not_applicable',
      'waived',
    ]);
  });

  it('実行していない確認を passed にしない注意書きがある', () => {
    expect(releaseTypes).toContain('実際に確認していない項目');
    expect(checklistPage).toContain('CHECKLIST_DISCLAIMER');
    expect(checklistPage).toContain('オーナーのみ');
  });

  it('必須の未完了・failed があると承認を依頼できない', () => {
    expect(
      isChecklistReady({ requiredPending: 0, requiredFailed: 0, failed: 0 }),
    ).toBe(true);
    expect(
      isChecklistReady({ requiredPending: 1, requiredFailed: 0, failed: 0 }),
    ).toBe(false);
    expect(
      isChecklistReady({ requiredPending: 0, requiredFailed: 0, failed: 1 }),
    ).toBe(false);
    expect(isChecklistReady(null)).toBe(false);
  });

  it('AI の順序（Health 先行 Deploy）を画面で案内する', () => {
    expect(checklistPage).toContain('ai-provider-health を先に Deploy');
    expect(checklistPage).toContain('未検証 Model を新しい Route へ');
  });
});

describe('リリース管理: 承認と自己承認の禁止', () => {
  it('自己承認のエラーコードを持つ', () => {
    expect(toReleaseErrorCode({ message: 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN' }))
      .toBe('OPS_RELEASE_SELF_APPROVAL_FORBIDDEN');
    expect(
      toReleaseErrorCode({
        message: 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN',
      }),
    ).toBe('OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN');
  });

  it('作成者本人には承認ボタンを出さない', () => {
    expect(detailPage).toContain('detail.isOwnRelease');
    expect(detailPage).toContain('自分が作成したリリースは承認できません');
    expect(policyDetailPage).toContain('detail.isOwnPolicy');
    expect(policyDetailPage).toContain('自分が作成した更新ポリシーは承認できません');
  });

  it('承認はストア審査の承認ではないと示す', () => {
    expect(detailPage).toContain('ストア審査の承認ではありません');
  });
});

describe('リリース管理: ストア公開確認', () => {
  it('固定文言が指示書どおり', () => {
    expect(STORE_CONFIRMATION_NOTICE).toBe(
      'この操作はストアへ公開しません。'
      + '実際のストアで対象Version／Buildを取得可能であることを確認した記録です。',
    );
  });

  it('確認入力が「ストア確認」', () => {
    expect(CONFIRM_STORE_AVAILABILITY).toBe('ストア確認');
    expect(detailPage).toContain('CONFIRM_STORE_AVAILABILITY');
    expect(policyDetailPage).toContain('CONFIRM_STORE_AVAILABILITY');
  });

  it('platform / version / build を表示する', () => {
    const start = detailPage.indexOf('function StoreConfirmPanel');
    const block = detailPage.slice(start);
    expect(block).toContain('RELEASE_PLATFORM_LABELS[detail.platform]');
    expect(block).toContain('detail.versionName');
    expect(block).toContain('detail.buildNumber');
  });

  it('公開・配信にはストア確認が必要だと示す', () => {
    expect(detailPage).toContain('先にストア公開確認を記録してください');
    expect(releaseErrorMessage('OPS_RELEASE_STORE_CONFIRMATION_REQUIRED'))
      .toContain('ストア公開確認');
  });
});

describe('リリース管理: 必須更新の要件', () => {
  it('要件の固定文言がある', () => {
    expect(REQUIRED_UPDATE_REQUIREMENTS).toContain('ストア公開確認');
    expect(REQUIRED_UPDATE_REQUIREMENTS).toContain('別管理者');
    expect(REQUIRED_UPDATE_REQUIREMENTS).toContain('Build Number');
    expect(REQUIRED_UPDATE_REQUIREMENTS).toContain('Grace');
    expect(REQUIRED_UPDATE_REQUIREMENTS).toContain('作成者本人は承認できません');
  });

  it('確認入力が「必須更新」と「解除」', () => {
    expect(CONFIRM_REQUIRED_UPDATE).toBe('必須更新');
    expect(CONFIRM_CANCEL_POLICY).toBe('解除');
    expect(policyDetailPage).toContain('CONFIRM_REQUIRED_UPDATE');
    expect(policyDetailPage).toContain('CONFIRM_CANCEL_POLICY');
  });

  it('3 つの mode を持つ', () => {
    expect([...UPDATE_POLICY_MODES]).toEqual([
      'none',
      'recommended',
      'required',
    ]);
  });

  it('Grace 0 の固定理由が 4 種類', () => {
    expect([...ZERO_GRACE_REASONS]).toEqual([
      'critical_security',
      'data_corruption',
      'authentication_failure',
      'store_policy',
    ]);
  });

  it('問題コードが日本語になる', () => {
    expect(policyIssueLabel('store_not_confirmed')).toContain('ストア公開確認');
    expect(policyIssueLabel('grace_required')).toContain('猶予');
    expect(policyIssueLabel('grace_too_short')).toContain('24 時間');
    expect(policyIssueLabel('minimum_exceeds_target')).toContain('超えています');
  });

  it('ポリシー状態のラベルがある', () => {
    expect(policyStatusLabel('pending_approval')).toBe('承認待ち');
    expect(policyStatusLabel('active')).toBe('有効');
  });
});

describe('リリース管理: 取得失敗時に 0 を出さない', () => {
  it('null は 0 ではなく "-"', () => {
    expect(metricText(null)).toBe('-');
    expect(metricText(undefined)).toBe('-');
    expect(metricText(0)).toBe('0');
  });

  it('取得失敗の文言を使う', () => {
    expect(RELEASE_METRIC_UNAVAILABLE).toBe('取得できませんでした');
    expect(listPage).toContain('RELEASE_METRIC_UNAVAILABLE');
    expect(policyListPage).toContain('RELEASE_METRIC_UNAVAILABLE');
  });

  it('権限が無いとき（null 応答）はエラーにする', () => {
    expect(releaseApi).toContain(
      "if (data === null) throw new ReleaseError('OPS_RELEASE_FORBIDDEN')",
    );
  });
});

describe('リリース管理: 公開文面の検証', () => {
  it('HTML / URL / 画像を弾く', () => {
    expect(findContentViolations('<b>更新</b>')).toContain('html');
    expect(findContentViolations('https://example.com')).toContain('url');
    expect(findContentViolations('![img](x)')).toContain('image');
    expect(findContentViolations('普通の文章です。')).toEqual([]);
  });

  it('違反ラベルがある', () => {
    expect(CONTENT_VIOLATION_LABELS.html).toContain('HTML');
    expect(CONTENT_VIOLATION_LABELS.url).toContain('URL');
  });
});

describe('リリース管理: エラー変換', () => {
  it('40001 は Version 競合', () => {
    expect(toReleaseErrorCode({ code: '40001' })).toBe(
      'OPS_RELEASE_VERSION_CONFLICT',
    );
  });

  it('23505 は Build 重複', () => {
    expect(toReleaseErrorCode({ code: '23505' })).toBe(
      'OPS_RELEASE_DUPLICATE_BUILD',
    );
  });

  it('42501 / 403 は権限エラー', () => {
    expect(toReleaseErrorCode({ code: '42501' })).toBe('OPS_RELEASE_FORBIDDEN');
    expect(toReleaseErrorCode({ status: 403 })).toBe('OPS_RELEASE_FORBIDDEN');
  });

  it('ReleaseError はそのまま通す', () => {
    expect(toReleaseErrorCode(new ReleaseError('OPS_RELEASE_NOT_FOUND'))).toBe(
      'OPS_RELEASE_NOT_FOUND',
    );
  });
});

describe('リリース管理: スキーマ', () => {
  it('Summary は 0 件でも壊れない', () => {
    const parsed = releaseSummarySchema.parse({
      draftCount: 0,
      qaCount: 0,
      awaitingApprovalCount: 0,
      inReviewCount: 0,
      rollingOutCount: 0,
      liveCount: 0,
      haltedCount: 0,
      checklistIncompleteCount: 0,
      storeUnconfirmedCount: 0,
      activePolicyCount: 0,
      requiredPolicyCount: 0,
      latestAndroid: null,
      latestIos: null,
      generatedAt: '2026-08-06T00:00:00Z',
    });
    expect(parsed.latestAndroid).toBeNull();
  });

  it('Detail は自己承認判定を持つ', () => {
    const parsed = releaseDetailSchema.parse({
      id: 'r1',
      publicId: 'REL-20260806-AAAAAA',
      platform: 'android',
      versionName: '1.0.0',
      buildNumber: 1,
      channel: 'production',
      status: 'draft',
      releaseTitle: 'v1.0.0',
      internalSummary: null,
      publicReleaseNotes: null,
      sourceCommitSha: null,
      sourceBranch: null,
      buildProvider: null,
      buildReference: null,
      storeSubmissionReferenceMasked: null,
      plannedAt: null,
      submittedAt: null,
      approvedAt: null,
      storeAvailableAt: null,
      rolloutStartedAt: null,
      rolloutCompletedAt: null,
      haltedAt: null,
      supersededAt: null,
      version: 1,
      isOwnRelease: true,
      storeConfirmed: false,
      checklist: null,
      approvals: [],
      versions: [],
    });
    expect(parsed.isOwnRelease).toBe(true);
    expect(parsed.storeConfirmed).toBe(false);
    expect('storeUrl' in parsed).toBe(false);
  });

  it('Policy Detail は issues を持つ', () => {
    const parsed = updatePolicyDetailSchema.parse({
      id: 'p1',
      publicId: 'UPD-20260806-AAAAAA',
      platform: 'android',
      mode: 'required',
      status: 'draft',
      title: '更新のお願い',
      message: '最新版へ更新してください。',
      minimumVersionName: null,
      minimumBuildNumber: 10,
      recommendedVersionName: null,
      recommendedBuildNumber: null,
      targetReleaseId: null,
      targetRelease: null,
      storeAvailabilityConfirmed: false,
      zeroGraceReasonCode: null,
      effectiveAt: null,
      expiresAt: null,
      graceUntil: null,
      version: 1,
      isOwnPolicy: true,
      issues: ['store_not_confirmed'],
      approvals: [],
      versions: [],
    });
    expect(parsed.issues).toContain('store_not_confirmed');
  });
});

describe('リリース管理: 障害・通知は自動実行しない', () => {
  it('固定リンクだけを置く', () => {
    expect(detailPage).toContain('to="/notifications/new"');
    expect(detailPage).toContain('to="/incidents/new"');
    expect(policyDetailPage).toContain('to="/notifications/new"');
    expect(policyDetailPage).toContain('to="/incidents/new"');
  });

  it('通知 API を直接呼ばない', () => {
    for (const ng of [
      'enqueue-admin-broadcast',
      'send-admin-test-notification',
      'notificationApi',
      'create_ops_incident',
    ]) {
      expect(allReleaseSources).not.toContain(ng);
    }
  });
});

describe('リリース管理: Route と権限', () => {
  it('7 つの Route が Lazy Load で登録されている', () => {
    for (const path of [
      'path="/releases"',
      'path="/releases/new"',
      'path="/releases/policies"',
      'path="/releases/policies/new"',
      'path="/releases/policies/:policyId"',
      'path="/releases/:releaseId"',
      'path="/releases/:releaseId/checklist"',
    ]) {
      expect(routes).toContain(path);
    }
    for (const page of [
      'ReleaseListPage',
      'ReleaseEditorPage',
      'ReleaseDetailPage',
      'ReleaseChecklistPage',
      'UpdatePolicyListPage',
      'UpdatePolicyEditorPage',
      'UpdatePolicyDetailPage',
    ]) {
      expect(routes).toContain(`const ${page} = lazy(() =>`);
    }
  });

  it('/releases が未実装ページのままになっていない', () => {
    const futureStart = routes.indexOf('const FUTURE_PAGES');
    const futureEnd = routes.indexOf('];', futureStart);
    const block = routes.slice(futureStart, futureEnd);
    expect(block).not.toContain("path: '/releases'");
  });

  it('静的パスが動的パスより先にある', () => {
    expect(routes.indexOf('path="/releases/new"')).toBeLessThan(
      routes.indexOf('path="/releases/:releaseId"'),
    );
    expect(routes.indexOf('path="/releases/policies"')).toBeLessThan(
      routes.indexOf('path="/releases/:releaseId"'),
    );
  });

  it('新しい Permission が定義されている', () => {
    expect([...PERMISSION_KEYS]).toContain('release.approve');
    expect([...PERMISSION_KEYS]).toContain('release.policy.write');
    expect([...PERMISSION_KEYS]).toContain('release.store.confirm');
  });

  it('操作ごとに Permission Gate がある', () => {
    expect(detailPage).toContain('permission="release.write"');
    expect(detailPage).toContain('permission="release.approve"');
    expect(detailPage).toContain('permission="release.store.confirm"');
    expect(policyDetailPage).toContain('permission="release.policy.write"');
  });
});

describe('リリース管理: appMeta', () => {
  // LATEST_MIGRATION_* は Phase ごとに進むため、
  // ここでは **OPS-7 の migration が存在し、それ以降であること**だけを見る
  // （最大連番との一致は appMeta.test.ts が検証する）。
  it('OPS-7 の migration が存在し、最新がそれ以降になっている', () => {
    const migrations = readdirSync(join(repoRoot, 'supabase', 'migrations'));
    expect(migrations).toContain('0037_ops_release_management.sql');
    expect(Number(LATEST_MIGRATION_NUMBER)).toBeGreaterThanOrEqual(37);
    expect(LATEST_MIGRATION_FILE).toMatch(/^\d{4}_.*\.sql$/);
  });

  it('releases 機能が実装済みになっている', () => {
    const releases = OPS_FEATURES.find((f) => f.key === 'releases');
    expect(releases?.status).toBe('available');
    expect(releases?.phase).toBe('OPS-7');
  });

  it('外部設定の未完了項目にストア関連がある', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('App Store Connect');
    expect(joined).toContain('Google Play Console');
    expect(joined).toContain('実端末での必須更新');
  });
});

describe('リリース管理: migration 0037 の内容', () => {
  const sql = readFileSync(
    join(repoRoot, 'supabase', 'migrations', '0037_ops_release_management.sql'),
    'utf8',
  );

  it('自己承認を CHECK で禁止している', () => {
    expect(sql).toContain(
      'check (reviewed_by is null or reviewed_by <> requested_by)',
    );
  });

  it('required の必須条件が CHECK にある', () => {
    expect(sql).toContain('app_update_policies_required_requirements');
    expect(sql).toContain('minimum_build_number is not null');
    expect(sql).toContain('grace_until is not null');
  });

  it('Checklist に OPS-6 の Health 先行 Deploy がある', () => {
    expect(sql).toContain('ai_health_function_first');
    expect(sql).toContain('ai-provider-health だけを先行 Deploy した');
    expect(sql.indexOf('ai_health_function_first')).toBeLessThan(
      sql.indexOf('ai_model_promoted'),
    );
    expect(sql.indexOf('ai_model_promoted')).toBeLessThan(
      sql.indexOf('ai_execution_functions_deployed'),
    );
  });

  it('Secret / 証明書 / Store URL の列を作らない', () => {
    for (const ng of [
      'private_key',
      'certificate',
      'provisioning_profile',
      'store_credential',
      'store_url',
    ]) {
      expect(sql).not.toContain(ng);
    }
  });
});
