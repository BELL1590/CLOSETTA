import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  AI_CONFIRM_DISABLE,
  AI_CONFIRM_DISABLE_ALL,
  AI_CONFIRM_ENABLE,
  AI_CONFIRM_PUBLISH,
  AI_CONFIRM_ROLLBACK,
  AI_COST_LABEL,
  AI_COST_UNAVAILABLE,
  AI_FEATURE_KEYS,
  AI_METRIC_UNAVAILABLE,
  AI_MODES,
  AI_REQUIRED_CAPABILITIES,
  aiFeatureLabel,
  capabilityLabel,
  estimatedCostText,
  healthStatusLabel,
  isAiFeatureKey,
  latencyText,
  lifecycleLabel,
  metricText,
  rateText,
  reasonLabel,
  routeIssueLabel,
  versionReasonLabel,
} from '../src/features/ai/aiTypes';
import {
  AiError,
  aiErrorMessage,
  toAiErrorCode,
} from '../src/features/ai/aiApi';
import {
  aiFeatureDetailSchema,
  aiModelSchema,
  aiOverviewSchema,
  aiRoutePreviewSchema,
} from '../src/features/ai/aiSchemas';
import {
  EXTERNAL_SETUP_ITEMS,
  LATEST_MIGRATION_FILE,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
} from '../src/lib/appMeta';
import { PERMISSION_KEYS } from '../src/types/admin';
import { stripComments } from './sourceUtils';

const here = dirname(fileURLToPath(import.meta.url));
const srcDir = join(here, '..', 'src');

function read(relative: string): string {
  return readFileSync(join(srcDir, relative), 'utf8');
}

const overviewPage = read('features/ai/AiOverviewPage.tsx');
const featurePage = read('features/ai/AiFeaturePage.tsx');
const modelsPage = read('features/ai/AiModelsPage.tsx');
const healthPage = read('features/ai/AiHealthPage.tsx');
const historyPage = read('features/ai/AiHistoryPage.tsx');
const aiApi = read('features/ai/aiApi.ts');
const aiTypes = read('features/ai/aiTypes.ts');
const routes = read('routes/routes.tsx');

const allAiSources = [
  overviewPage,
  featurePage,
  modelsPage,
  healthPage,
  historyPage,
  aiApi,
  aiTypes,
  read('features/ai/aiSchemas.ts'),
].join('\n');

describe('AI Gateway: 機能キー', () => {
  it('3 機能だけを扱う', () => {
    expect([...AI_FEATURE_KEYS]).toEqual([
      'ai_outfit',
      'image_tagging',
      'trend_dictionary_update',
    ]);
  });

  it('未知のキーは弾く', () => {
    expect(isAiFeatureKey('ai_outfit')).toBe(true);
    expect(isAiFeatureKey('ai_diagnosis')).toBe(false);
    expect(aiFeatureLabel('ai_outfit')).toBe('AIコーデ提案');
  });

  it('必要 Capability が機能ごとに決まっている', () => {
    expect(AI_REQUIRED_CAPABILITIES.image_tagging).toContain('image_input');
    expect(AI_REQUIRED_CAPABILITIES.trend_dictionary_update)
      .toContain('grounding');
  });

  it('Mode は 3 種類だけ', () => {
    expect([...AI_MODES]).toEqual(['enabled', 'mock', 'disabled']);
  });
});

describe('AI Gateway: 取得失敗時に 0 を出さない', () => {
  it('null のメトリクスは 0 ではなく "-"', () => {
    expect(metricText(null)).toBe('-');
    expect(metricText(undefined)).toBe('-');
    expect(metricText(0)).toBe('0');
    expect(metricText(1234)).toBe('1,234');
  });

  it('母数 0 のときの比率は 0% ではなく "-"', () => {
    expect(rateText(0, 0)).toBe('-');
    expect(rateText(null, 100)).toBe('-');
    expect(rateText(5, null)).toBe('-');
    expect(rateText(50, 100)).toBe('50.0%');
  });

  it('Latency も null なら "-"', () => {
    expect(latencyText(null)).toBe('-');
    expect(latencyText(120)).toBe('120ms');
  });

  it('取得失敗の文言が用意されている', () => {
    expect(AI_METRIC_UNAVAILABLE).toBe('取得できませんでした');
    expect(overviewPage).toContain('AI_METRIC_UNAVAILABLE');
    expect(healthPage).toContain('AI_METRIC_UNAVAILABLE');
    expect(historyPage).toContain('AI_METRIC_UNAVAILABLE');
  });

  it('権限が無いとき（null 応答）はエラーにする', () => {
    expect(aiApi).toContain("if (data === null) throw new AiError('OPS_AI_FORBIDDEN')");
  });
});

describe('AI Gateway: 推定コストの表記', () => {
  it('単価未設定なら計算できないと出す', () => {
    expect(estimatedCostText(null)).toBe(AI_COST_UNAVAILABLE);
    expect(estimatedCostText(undefined)).toBe('推定コストを計算できません');
  });

  it('値があるときは「推定コスト」と表記する', () => {
    const text = estimatedCostText(1_500_000, 'USD');
    expect(text.startsWith(AI_COST_LABEL)).toBe(true);
    expect(text).toContain('USD');
  });

  it('「実請求額」「確定請求」と表示しない', () => {
    // 「そう書かない」と書いた注釈で誤検知しないよう実コードだけを見る。
    const code = stripComments(allAiSources);
    for (const ng of ['確定請求', '売上']) {
      expect(code).not.toContain(ng);
    }
    // 「実請求額ではありません」という **否定の説明**だけを許す。
    for (const match of code.matchAll(/実請求額/g)) {
      const after = code.slice(match.index, (match.index ?? 0) + 24);
      expect(after).toContain('ではありません');
    }
  });
});

describe('AI Gateway: 確認入力', () => {
  it('指示どおりの文字列', () => {
    expect(AI_CONFIRM_DISABLE).toBe('停止');
    expect(AI_CONFIRM_ENABLE).toBe('再開');
    expect(AI_CONFIRM_DISABLE_ALL).toBe('AI停止');
    expect(AI_CONFIRM_PUBLISH).toBe('切替');
    expect(AI_CONFIRM_ROLLBACK).toBe('復元');
  });

  it('Kill Switch は確認入力が一致しないと押せない', () => {
    expect(featurePage).toContain('confirmText.trim() === requiredWord');
    expect(featurePage).toContain('disabled={!confirmed || pending}');
  });

  it('Publish と Rollback も確認入力が必要', () => {
    expect(featurePage).toContain(
      'confirmText.trim() === AI_CONFIRM_PUBLISH',
    );
    expect(featurePage).toContain(
      'confirmText.trim() === AI_CONFIRM_ROLLBACK',
    );
  });
});

describe('AI Gateway: Secret / Prompt / 画像 / User ID を扱わない', () => {
  it('Secret・Endpoint の入力欄が無い', () => {
    const code = stripComments(allAiSources);
    for (const ng of [
      'API Key を入力',
      'endpoint',
      'Endpoint を入力',
      'GEMINI_API_KEY',
      'service_role',
    ]) {
      expect(code).not.toContain(ng);
    }
    // `apiKeyConfigured`（設定済みかどうかの boolean）と
    // `api_key_not_configured`（Health の失敗コード）だけを許す。
    // **キーそのもの**を受け取る／表示する経路は無い。
    for (const match of code.matchAll(/api[_]?[kK]ey\w*/g)) {
      expect(['apiKeyConfigured', 'api_key_not_configured']).toContain(
        match[0],
      );
    }
  });

  it('Prompt / 画像 / AI 出力 / User ID を表示しない', () => {
    for (const ng of [
      'prompt',
      'Prompt を表示',
      'imageBase64',
      'base64',
      'aiOutput',
      'userId',
      'itemId',
    ]) {
      expect(allAiSources).not.toContain(ng);
    }
  });

  it('Health へ送るのは featureKey と checkType だけ', () => {
    expect(aiApi).toContain(
      '{ body: { featureKey: params.featureKey, checkType: params.checkType } }',
    );
    // Route 設定 RPC の `p_primary_model:` を拾わないよう、
    // **Health 関数の本体だけ**を見る。
    const healthStart = aiApi.indexOf('export async function runAiHealthCheck');
    expect(healthStart).toBeGreaterThan(-1);
    const healthBody = aiApi.slice(healthStart, healthStart + 900);
    expect(healthBody).not.toContain('model:');
    expect(healthBody).not.toContain('prompt');
  });

  it('価格の実値ではなく設定済みかどうかを持つ', () => {
    const parsed = aiModelSchema.parse({
      id: 'm1',
      providerKey: 'gemini',
      modelKey: 'gemini-2.0-flash',
      displayName: null,
      capabilities: ['text'],
      lifecycleStatus: 'unverified',
      isSelectable: false,
      maxInputTokens: null,
      maxOutputTokens: null,
      pricingConfigured: false,
      pricingCurrency: null,
      pricingEffectiveAt: null,
      verifiedAt: null,
      lastHealthStatus: null,
      lastHealthAt: null,
    });
    expect(parsed.pricingConfigured).toBe(false);
    expect('inputCostMicrosPerMillion' in parsed).toBe(false);
  });
});

describe('AI Gateway: ラベル変換（内部コードを直接出さない）', () => {
  it('Route の問題コードが日本語になる', () => {
    expect(routeIssueLabel('primary_not_publishable')).toContain('未検証');
    expect(routeIssueLabel('fallback_missing_image_input')).toContain('画像入力');
    expect(routeIssueLabel('attempts_out_of_range')).toContain('1〜2');
  });

  it('Health の理由コードが日本語になる', () => {
    expect(reasonLabel('provider_401')).toContain('認証');
    expect(reasonLabel('provider_429')).toContain('レート制限');
    expect(reasonLabel('feature_disabled')).toContain('Kill Switch');
    expect(reasonLabel(null)).toBe('-');
  });

  it('Lifecycle / Capability / Health 状態が日本語になる', () => {
    expect(lifecycleLabel('unverified')).toBe('未検証');
    expect(lifecycleLabel('active')).toBe('稼働可');
    expect(capabilityLabel('image_input')).toBe('画像入力');
    expect(healthStatusLabel('ok')).toBe('成功');
    expect(healthStatusLabel(null)).toBe('未実施');
  });

  it('Version の理由が日本語になる', () => {
    expect(versionReasonLabel('manual_disable')).toBe('手動停止');
    expect(versionReasonLabel('rollback')).toBe('ロールバック');
  });
});

describe('AI Gateway: エラー変換', () => {
  it('40001 は Version 競合', () => {
    expect(toAiErrorCode({ code: '40001' })).toBe('OPS_AI_VERSION_CONFLICT');
  });

  it('未検証 Model は専用コード', () => {
    expect(toAiErrorCode({ message: 'OPS_AI_MODEL_NOT_VERIFIED' }))
      .toBe('OPS_AI_MODEL_NOT_VERIFIED');
    expect(aiErrorMessage('OPS_AI_MODEL_NOT_VERIFIED')).toContain('Health');
  });

  it('42501 / 403 は権限エラー', () => {
    expect(toAiErrorCode({ code: '42501' })).toBe('OPS_AI_FORBIDDEN');
    expect(toAiErrorCode({ status: 403 })).toBe('OPS_AI_FORBIDDEN');
  });

  it('429 は Smoke Test の Rate Limit', () => {
    expect(toAiErrorCode({ status: 429 })).toBe('OPS_AI_SMOKE_RATE_LIMITED');
  });

  it('AiError はそのまま通す', () => {
    expect(toAiErrorCode(new AiError('OPS_AI_ROUTE_INVALID')))
      .toBe('OPS_AI_ROUTE_INVALID');
  });

  it('メッセージに Provider の生文言を混ぜない', () => {
    for (const code of [
      'OPS_AI_FORBIDDEN',
      'OPS_AI_PROVIDER_UNAVAILABLE',
      'OPS_AI_ROUTE_INVALID',
    ] as const) {
      const message = aiErrorMessage(code);
      expect(message).not.toContain('gemini');
      expect(message).not.toContain('HTTP');
    }
  });
});

describe('AI Gateway: スキーマ', () => {
  it('Overview は 0 件でも壊れない', () => {
    const parsed = aiOverviewSchema.parse({
      features: [],
      disabledFeatureCount: 0,
      latestHealth: [],
      generatedAt: '2026-08-06T00:00:00Z',
    });
    expect(parsed.features).toHaveLength(0);
  });

  it('Feature 詳細は Credit 仕様を持つ', () => {
    const parsed = aiFeatureDetailSchema.parse({
      featureKey: 'ai_outfit',
      mode: 'enabled',
      primaryProvider: 'gemini',
      primaryModel: 'gemini-2.0-flash',
      fallbackEnabled: false,
      fallbackProvider: null,
      fallbackModel: null,
      timeoutMs: 15000,
      maxProviderAttempts: 2,
      version: 1,
      supportsMock: true,
      consumesCredit: true,
      updatedAt: null,
      versions: [],
      health: [],
    });
    expect(parsed.consumesCredit).toBe(true);
  });

  it('Preview は問題コードと公開可否を返す', () => {
    const parsed = aiRoutePreviewSchema.parse({
      featureKey: 'image_tagging',
      currentVersion: 1,
      before: {
        mode: 'enabled',
        primaryProvider: 'gemini',
        primaryModel: 'a',
        fallbackEnabled: false,
        fallbackProvider: null,
        fallbackModel: null,
        timeoutMs: 15000,
        maxProviderAttempts: 2,
      },
      after: {
        mode: 'enabled',
        primaryProvider: 'gemini',
        primaryModel: 'b',
        fallbackEnabled: false,
        fallbackProvider: null,
        fallbackModel: null,
        timeoutMs: 15000,
        maxProviderAttempts: 2,
      },
      issues: ['primary_missing_image_input'],
      canPublish: false,
    });
    expect(parsed.canPublish).toBe(false);
    expect(parsed.issues).toContain('primary_missing_image_input');
  });
});

describe('AI Gateway: 障害・通知は自動実行しない', () => {
  it('固定リンクだけを置く', () => {
    expect(overviewPage).toContain('to="/incidents/new"');
    expect(overviewPage).toContain('to="/notifications/new"');
    expect(featurePage).toContain('to="/incidents/new"');
    expect(featurePage).toContain('to="/notifications/new"');
  });

  it('AI 画面から Incident / Push を送る API を持たない', () => {
    for (const ng of [
      'create_ops_incident',
      'enqueue-admin-broadcast',
      'send-admin-test-notification',
      'notificationApi',
    ]) {
      expect(allAiSources).not.toContain(ng);
    }
  });

  it('Kill Switch はアプリ全体を止めないと明記している', () => {
    expect(aiTypes).toContain('アプリ全体は停止しません');
  });
});

describe('AI Gateway: Route と権限', () => {
  it('5 つの Route が Lazy Load で登録されている', () => {
    for (const path of [
      'path="/ai"',
      'path="/ai/models"',
      'path="/ai/health"',
      'path="/ai/history"',
      'path="/ai/features/:featureKey"',
    ]) {
      expect(routes).toContain(path);
    }
    for (const page of [
      'AiOverviewPage',
      'AiFeaturePage',
      'AiModelsPage',
      'AiHealthPage',
      'AiHistoryPage',
    ]) {
      expect(routes).toContain(`const ${page} = lazy(() =>`);
    }
  });

  it('/ai が未実装ページのままになっていない', () => {
    const futureStart = routes.indexOf('const FUTURE_PAGES');
    const futureEnd = routes.indexOf('];', futureStart);
    const block = routes.slice(futureStart, futureEnd);
    expect(block).not.toContain("path: '/ai'");
  });

  it('新しい Permission が定義されている', () => {
    expect([...PERMISSION_KEYS]).toContain('ai.health.run');
    expect([...PERMISSION_KEYS]).toContain('ai.cost.write');
  });

  it('Health は ai.health.run、単価は ai.cost.write でガードする', () => {
    expect(featurePage).toContain('permission="ai.health.run"');
    expect(featurePage).toContain('permission="ai.route.write"');
    expect(modelsPage).toContain('permission="ai.cost.write"');
  });
});

describe('AI Gateway: appMeta', () => {
  // LATEST_MIGRATION_* は Phase ごとに進むため、
  // ここでは **OPS-6 の migration が存在し、それ以降であること**だけを見る
  // （最大連番との一致は appMeta.test.ts が検証する）。
  it('OPS-6 の migration が存在し、最新がそれ以降になっている', () => {
    const repoRoot = join(here, '..', '..');
    const migrations = readdirSync(join(repoRoot, 'supabase', 'migrations'));
    expect(migrations).toContain('0036_ops_ai_gateway.sql');
    expect(Number(LATEST_MIGRATION_NUMBER)).toBeGreaterThanOrEqual(36);
    expect(LATEST_MIGRATION_FILE).toMatch(/^\d{4}_.*\.sql$/);
  });

  it('ai 機能が実装済みになっている', () => {
    const ai = OPS_FEATURES.find((f) => f.key === 'ai');
    expect(ai?.status).toBe('available');
    expect(ai?.phase).toBe('OPS-6');
  });

  it('外部設定の未完了項目に AI の項目がある', () => {
    const joined = EXTERNAL_SETUP_ITEMS.join('\n');
    expect(joined).toContain('AI_OPS_CRON_TOKEN');
    expect(joined).toContain('実 AI ルーティング');
  });
});
