import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  aiErrorMessage,
  disableAiFeature,
  enableAiFeature,
  fetchAiFeature,
  fetchAiModels,
  previewAiRouteChange,
  publishAiRouteChange,
  rollbackAiRoute,
  runAiHealthCheck,
  toAiErrorCode,
  type AiRouteInput,
} from './aiApi';
import type { AiRoutePreview } from './aiSchemas';
import {
  AI_CHANGE_REASONS,
  AI_CHANGE_REASON_LABELS,
  AI_CONFIRM_DISABLE,
  AI_CONFIRM_ENABLE,
  AI_CONFIRM_PUBLISH,
  AI_CONFIRM_ROLLBACK,
  AI_DISABLE_REASONS,
  AI_DISABLE_REASON_LABELS,
  AI_INCIDENT_NOTICE,
  AI_KILL_SWITCH_NOTICE,
  AI_MODE_HINTS,
  AI_MODE_LABELS,
  AI_REQUIRED_CAPABILITIES,
  AI_SECRET_NOTICE,
  aiFeatureLabel,
  formatDateTime,
  healthStatusLabel,
  isAiFeatureKey,
  latencyText,
  reasonLabel,
  routeIssueLabel,
  versionReasonLabel,
  type AiChangeReason,
  type AiDisableReason,
  type AiMode,
} from './aiTypes';

/// 機能ごとの AI Gateway 詳細（実装指示書 §14 Feature詳細 / §9 / §10）。
///
/// - **Prompt / 画像 / User ID / AI 出力 / Secret は表示しない**
/// - Kill Switch は確認入力（停止 / 再開）が一致するまで実行できない
/// - Route 変更は「候補選択 → Health → 差分Preview → 切替」の順
/// - Rollback は過去 Version を上書きせず、新 Version として複製する
export function AiFeaturePage() {
  const params = useParams();
  const featureKey = params.featureKey ?? '';
  const queryClient = useQueryClient();

  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const feature = useQuery({
    queryKey: ['ops', 'ai', 'feature', featureKey],
    queryFn: () => fetchAiFeature(featureKey),
    retry: false,
    enabled: featureKey.length > 0,
  });

  const models = useQuery({
    queryKey: ['ops', 'ai', 'models'],
    queryFn: fetchAiModels,
    retry: false,
    staleTime: 60_000,
  });

  function invalidate() {
    void queryClient.invalidateQueries({ queryKey: ['ops', 'ai'] });
  }

  function reportError(error: unknown) {
    const code = toAiErrorCode(error);
    setMessage(null);
    setErrorText(`${aiErrorMessage(code)}（${code}）`);
  }

  if (!isAiFeatureKey(featureKey)) {
    return (
      <section className="page">
        <p className="alert alert-error" role="alert">
          対象の機能が見つかりませんでした。
        </p>
        <Link to="/ai">AI Gateway へ戻る</Link>
      </section>
    );
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>{aiFeatureLabel(featureKey)}</h1>
        <Link className="btn btn-secondary btn-inline" to="/ai">
          AI Gateway へ戻る
        </Link>
      </header>

      <p className="hint">{AI_SECRET_NOTICE}</p>

      {message !== null && (
        <p className="alert alert-info" role="status">
          {message}
        </p>
      )}
      {errorText !== null && (
        <p className="alert alert-error" role="alert">
          {errorText}
        </p>
      )}

      {feature.isPending && <p role="status">読み込み中…</p>}
      {feature.isError && (
        <p className="alert alert-error" role="alert">
          {aiErrorMessage(toAiErrorCode(feature.error))}（
          {toAiErrorCode(feature.error)}）
        </p>
      )}

      {feature.isSuccess && (
        <>
          <div className="card">
            <h2>現在の設定</h2>
            <dl className="kv">
              <div>
                <dt>Mode</dt>
                <dd>
                  <span className={`badge badge-ai-${feature.data.mode}`}>
                    {AI_MODE_LABELS[feature.data.mode]}
                  </span>
                </dd>
              </div>
              <div>
                <dt>Primary</dt>
                <dd>
                  {feature.data.primaryProvider ?? '-'} /{' '}
                  {feature.data.primaryModel ?? '-'}
                </dd>
              </div>
              <div>
                <dt>Fallback</dt>
                <dd>
                  {feature.data.fallbackEnabled
                    ? `${feature.data.fallbackProvider ?? '-'} / ${
                      feature.data.fallbackModel ?? '-'
                    }`
                    : '無効'}
                </dd>
              </div>
              <div>
                <dt>タイムアウト</dt>
                <dd>{feature.data.timeoutMs}ms</dd>
              </div>
              <div>
                <dt>Provider 呼び出し上限</dt>
                <dd>{feature.data.maxProviderAttempts} 回</dd>
              </div>
              <div>
                <dt>AIクレジット</dt>
                <dd>
                  {feature.data.consumesCredit
                    ? '1リクエストにつき1消費（Fallback では追加消費しない）'
                    : '消費しない'}
                </dd>
              </div>
              <div>
                <dt>モック対応</dt>
                <dd>{feature.data.supportsMock ? '対応' : '非対応'}</dd>
              </div>
              <div>
                <dt>Config バージョン</dt>
                <dd>v{feature.data.version}</dd>
              </div>
              <div>
                <dt>最終更新</dt>
                <dd>{formatDateTime(feature.data.updatedAt)}</dd>
              </div>
            </dl>
            <p className="hint">{AI_MODE_HINTS[feature.data.mode]}</p>
          </div>

          <PermissionGate permission="ai.health.run">
            <HealthPanel
              featureKey={featureKey}
              onDone={(text) => {
                setErrorText(null);
                setMessage(text);
                invalidate();
              }}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="ai.route.write">
            <KillSwitchPanel
              featureKey={featureKey}
              mode={feature.data.mode}
              version={feature.data.version}
              supportsMock={feature.data.supportsMock}
              onDone={(text) => {
                setErrorText(null);
                setMessage(text);
                invalidate();
              }}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="ai.route.write">
            <RouteChangePanel
              featureKey={featureKey}
              current={{
                featureKey,
                mode: feature.data.mode,
                primaryProvider: feature.data.primaryProvider,
                primaryModel: feature.data.primaryModel,
                fallbackEnabled: feature.data.fallbackEnabled,
                fallbackProvider: feature.data.fallbackProvider,
                fallbackModel: feature.data.fallbackModel,
                timeoutMs: feature.data.timeoutMs,
                maxProviderAttempts: feature.data.maxProviderAttempts,
              }}
              version={feature.data.version}
              supportsMock={feature.data.supportsMock}
              modelOptions={(models.data ?? []).map((m) => ({
                providerKey: m.providerKey,
                modelKey: m.modelKey,
                lifecycleStatus: m.lifecycleStatus,
                isSelectable: m.isSelectable,
                capabilities: m.capabilities,
              }))}
              onDone={(text) => {
                setErrorText(null);
                setMessage(text);
                invalidate();
              }}
              onError={reportError}
            />
          </PermissionGate>

          <div className="card">
            <h2>Health 履歴</h2>
            {feature.data.health.length === 0 ? (
              <p className="hint">まだ実行履歴がありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Model</th>
                      <th>種別</th>
                      <th>結果</th>
                      <th>理由</th>
                      <th>応答時間</th>
                      <th>実行日時</th>
                    </tr>
                  </thead>
                  <tbody>
                    {feature.data.health.map((h, index) => (
                      <tr key={`${h.modelKey}-${index}`}>
                        <td>
                          {h.providerKey} / {h.modelKey}
                        </td>
                        <td>
                          {h.checkType === 'smoke_test'
                            ? 'スモークテスト'
                            : 'メタデータ確認'}
                        </td>
                        <td>{healthStatusLabel(h.status)}</td>
                        <td>{reasonLabel(h.reasonCode)}</td>
                        <td>{latencyText(h.latencyMs)}</td>
                        <td>{formatDateTime(h.createdAt)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <RollbackPanel
            featureKey={featureKey}
            versions={feature.data.versions}
            currentVersion={feature.data.version}
            onDone={(text) => {
              setErrorText(null);
              setMessage(text);
              invalidate();
            }}
            onError={reportError}
          />

          <div className="card">
            <h2>障害・通知の連携</h2>
            <p className="hint">{AI_INCIDENT_NOTICE}</p>
            <div className="button-row">
              <Link
                className="btn btn-secondary btn-inline"
                to="/incidents/new"
              >
                障害情報を作成
              </Link>
              <Link
                className="btn btn-secondary btn-inline"
                to="/notifications/new"
              >
                通知センターを開く
              </Link>
            </div>
          </div>
        </>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// Provider Health
// ------------------------------------------------------------
function HealthPanel({
  featureKey,
  onDone,
  onError,
}: {
  featureKey: string;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const mutation = useMutation({
    mutationFn: (checkType: 'metadata' | 'smoke_test') =>
      runAiHealthCheck({ featureKey, checkType }),
    onSuccess: (result) => {
      const label = result.checkType === 'smoke_test'
        ? 'スモークテスト'
        : 'メタデータ確認';
      onDone(
        result.status === 'available'
          ? `${label}に成功しました（${latencyText(result.latencyMs)}）。`
          : `${label}は失敗しました：${reasonLabel(result.reason)}`,
      );
    },
    onError,
  });

  return (
    <div className="card">
      <h2>Provider Health</h2>
      <p className="hint">
        送信するのは機能キーと確認種別だけです。Model は サーバー側が DB から
        解決します。API Key・Endpoint・Prompt は送信しません。
      </p>
      <p className="hint">
        スモークテストは固定の最小プロンプトのみを送り、応答本文は保存しません。
        同じ Model は 5 分に 1 回まで実行できます。
      </p>
      <div className="button-row">
        <button
          type="button"
          className="btn btn-secondary btn-inline"
          disabled={mutation.isPending}
          onClick={() => mutation.mutate('metadata')}
        >
          メタデータを確認
        </button>
        <button
          type="button"
          className="btn btn-secondary btn-inline"
          disabled={mutation.isPending}
          onClick={() => mutation.mutate('smoke_test')}
        >
          スモークテストを実行
        </button>
      </div>
    </div>
  );
}

// ------------------------------------------------------------
// Kill Switch
// ------------------------------------------------------------
function KillSwitchPanel({
  featureKey,
  mode,
  version,
  supportsMock,
  onDone,
  onError,
}: {
  featureKey: string;
  mode: AiMode;
  version: number;
  supportsMock: boolean;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [reasonCode, setReasonCode] = useState<AiDisableReason>(
    'provider_incident',
  );
  const [targetMode, setTargetMode] = useState<'enabled' | 'mock'>('enabled');
  const [confirmText, setConfirmText] = useState('');

  const disabling = mode !== 'disabled';
  const requiredWord = disabling ? AI_CONFIRM_DISABLE : AI_CONFIRM_ENABLE;
  const confirmed = confirmText.trim() === requiredWord;

  const disable = useMutation({
    mutationFn: () =>
      disableAiFeature({ featureKey, expectedVersion: version, reasonCode }),
    onSuccess: (result) => {
      setConfirmText('');
      onDone(`AI 機能を停止しました（v${result.version}）。`);
    },
    onError,
  });

  const enable = useMutation({
    mutationFn: () =>
      enableAiFeature({ featureKey, expectedVersion: version, targetMode }),
    onSuccess: (result) => {
      setConfirmText('');
      onDone(`AI 機能を再開しました（${result.mode} / v${result.version}）。`);
    },
    onError,
  });

  const pending = disable.isPending || enable.isPending;

  return (
    <div className="card">
      <h2>Kill Switch</h2>
      <p className="hint">{AI_KILL_SWITCH_NOTICE}</p>

      {disabling ? (
        <>
          <div className="field">
            <label htmlFor="ai-disable-reason">停止理由</label>
            <select
              id="ai-disable-reason"
              value={reasonCode}
              onChange={(e) =>
                setReasonCode(e.target.value as AiDisableReason)}
            >
              {AI_DISABLE_REASONS.map((r) => (
                <option key={r} value={r}>
                  {AI_DISABLE_REASON_LABELS[r]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="ai-disable-confirm">
              確認のため「{AI_CONFIRM_DISABLE}」と入力
            </label>
            <input
              id="ai-disable-confirm"
              type="text"
              value={confirmText}
              onChange={(e) => setConfirmText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-danger"
            disabled={!confirmed || pending}
            onClick={() => disable.mutate()}
          >
            この機能の AI を停止する
          </button>
        </>
      ) : (
        <>
          <div className="field">
            <label htmlFor="ai-enable-mode">再開後の Mode</label>
            <select
              id="ai-enable-mode"
              value={targetMode}
              onChange={(e) =>
                setTargetMode(e.target.value as 'enabled' | 'mock')}
            >
              <option value="enabled">{AI_MODE_LABELS.enabled}</option>
              {supportsMock && (
                <option value="mock">{AI_MODE_LABELS.mock}</option>
              )}
            </select>
          </div>
          <p className="hint">{AI_MODE_HINTS[targetMode]}</p>
          <div className="field">
            <label htmlFor="ai-enable-confirm">
              確認のため「{AI_CONFIRM_ENABLE}」と入力
            </label>
            <input
              id="ai-enable-confirm"
              type="text"
              value={confirmText}
              onChange={(e) => setConfirmText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-primary"
            disabled={!confirmed || pending}
            onClick={() => enable.mutate()}
          >
            この機能の AI を再開する
          </button>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// Route 変更（候補選択 → 差分Preview → 「切替」）
// ------------------------------------------------------------
type ModelOption = {
  providerKey: string;
  modelKey: string;
  lifecycleStatus: string;
  isSelectable: boolean;
  capabilities: string[];
};

function RouteChangePanel({
  featureKey,
  current,
  version,
  supportsMock,
  modelOptions,
  onDone,
  onError,
}: {
  featureKey: string;
  current: AiRouteInput;
  version: number;
  supportsMock: boolean;
  modelOptions: ModelOption[];
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [draft, setDraft] = useState<AiRouteInput>(current);
  const [reasonCode, setReasonCode] = useState<AiChangeReason>('model_upgrade');
  const [note, setNote] = useState('');
  const [confirmText, setConfirmText] = useState('');
  const [preview, setPreview] = useState<AiRoutePreview | null>(null);

  // Feature に必須の Capability を満たし、かつ選択可の Model だけを出す。
  // 最終判定は DB の ai_validate_route が行う（ここは誤操作防止の一次選別）。
  const selectable = useMemo(() => {
    const required = AI_REQUIRED_CAPABILITIES[
      featureKey as keyof typeof AI_REQUIRED_CAPABILITIES
    ] ?? [];
    return modelOptions.filter((m) =>
      m.isSelectable && required.every((cap) => m.capabilities.includes(cap))
    );
  }, [modelOptions, featureKey]);

  const previewMutation = useMutation({
    mutationFn: () => previewAiRouteChange(draft),
    onSuccess: (result) => {
      setPreview(result);
      setConfirmText('');
    },
    onError,
  });

  const publishMutation = useMutation({
    mutationFn: () =>
      publishAiRouteChange({
        input: draft,
        reasonCode,
        note: note.trim().length > 0 ? note.trim().slice(0, 300) : null,
        expectedVersion: version,
      }),
    onSuccess: (result) => {
      setPreview(null);
      setConfirmText('');
      onDone(`ルーティングを切り替えました（v${result.version}）。`);
    },
    onError,
  });

  const confirmed = confirmText.trim() === AI_CONFIRM_PUBLISH;

  function update(patch: Partial<AiRouteInput>) {
    setDraft((prev) => ({ ...prev, ...patch }));
    setPreview(null);
    setConfirmText('');
  }

  return (
    <div className="card">
      <h2>ルーティング変更</h2>
      <p className="hint">
        選べるのは「選択可」かつ必要な Capability を満たす Model だけです。
        未検証の Model は Health を成功させてから稼働可にしてください。
        ここでの変更は Secret の変更ではありません。
      </p>

      <div className="field">
        <label htmlFor="ai-route-mode">Mode</label>
        <select
          id="ai-route-mode"
          value={draft.mode}
          onChange={(e) => update({ mode: e.target.value as AiMode })}
        >
          <option value="enabled">{AI_MODE_LABELS.enabled}</option>
          {supportsMock && <option value="mock">{AI_MODE_LABELS.mock}</option>}
          <option value="disabled">{AI_MODE_LABELS.disabled}</option>
        </select>
      </div>

      <div className="field">
        <label htmlFor="ai-route-primary">Primary Model</label>
        <select
          id="ai-route-primary"
          value={draft.primaryModel ?? ''}
          onChange={(e) => {
            const hit = selectable.find((m) => m.modelKey === e.target.value);
            update({
              primaryProvider: hit?.providerKey ?? null,
              primaryModel: hit?.modelKey ?? null,
            });
          }}
        >
          <option value="">選択してください</option>
          {selectable.map((m) => (
            <option key={`${m.providerKey}/${m.modelKey}`} value={m.modelKey}>
              {m.providerKey} / {m.modelKey}
            </option>
          ))}
        </select>
      </div>

      <label className="checkbox-label">
        <input
          type="checkbox"
          checked={draft.fallbackEnabled}
          onChange={(e) =>
            update({
              fallbackEnabled: e.target.checked,
              ...(e.target.checked
                ? {}
                : { fallbackProvider: null, fallbackModel: null }),
            })}
        />
        <span>Fallback を有効にする（Primary 失敗時に 1 回だけ再試行）</span>
      </label>

      {draft.fallbackEnabled && (
        <div className="field">
          <label htmlFor="ai-route-fallback">Fallback Model</label>
          <select
            id="ai-route-fallback"
            value={draft.fallbackModel ?? ''}
            onChange={(e) => {
              const hit = selectable.find((m) => m.modelKey === e.target.value);
              update({
                fallbackProvider: hit?.providerKey ?? null,
                fallbackModel: hit?.modelKey ?? null,
              });
            }}
          >
            <option value="">選択してください</option>
            {selectable
              .filter((m) => m.modelKey !== draft.primaryModel)
              .map((m) => (
                <option
                  key={`${m.providerKey}/${m.modelKey}`}
                  value={m.modelKey}
                >
                  {m.providerKey} / {m.modelKey}
                </option>
              ))}
          </select>
        </div>
      )}

      <div className="field">
        <label htmlFor="ai-route-timeout">タイムアウト（3000〜60000ms）</label>
        <input
          id="ai-route-timeout"
          type="number"
          min={3000}
          max={60000}
          value={draft.timeoutMs}
          onChange={(e) => update({ timeoutMs: Number(e.target.value) })}
        />
      </div>

      <div className="field">
        <label htmlFor="ai-route-attempts">
          Provider 呼び出し上限（1〜2 回）
        </label>
        <input
          id="ai-route-attempts"
          type="number"
          min={1}
          max={2}
          value={draft.maxProviderAttempts}
          onChange={(e) =>
            update({ maxProviderAttempts: Number(e.target.value) })}
        />
      </div>

      <button
        type="button"
        className="btn btn-secondary"
        disabled={previewMutation.isPending}
        onClick={() => previewMutation.mutate()}
      >
        差分を確認する
      </button>

      {preview !== null && (
        <div className="card">
          <h3>差分</h3>
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th>項目</th>
                  <th>変更前</th>
                  <th>変更後</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>Mode</td>
                  <td>{preview.before.mode ?? '-'}</td>
                  <td>{preview.after.mode ?? '-'}</td>
                </tr>
                <tr>
                  <td>Primary</td>
                  <td>{preview.before.primaryModel ?? '-'}</td>
                  <td>{preview.after.primaryModel ?? '-'}</td>
                </tr>
                <tr>
                  <td>Fallback</td>
                  <td>
                    {preview.before.fallbackEnabled === true
                      ? (preview.before.fallbackModel ?? '-')
                      : '無効'}
                  </td>
                  <td>
                    {preview.after.fallbackEnabled === true
                      ? (preview.after.fallbackModel ?? '-')
                      : '無効'}
                  </td>
                </tr>
                <tr>
                  <td>タイムアウト</td>
                  <td>{preview.before.timeoutMs ?? '-'}ms</td>
                  <td>{preview.after.timeoutMs ?? '-'}ms</td>
                </tr>
                <tr>
                  <td>呼び出し上限</td>
                  <td>{preview.before.maxProviderAttempts ?? '-'} 回</td>
                  <td>{preview.after.maxProviderAttempts ?? '-'} 回</td>
                </tr>
              </tbody>
            </table>
          </div>

          {preview.issues.length > 0 && (
            <ul className="alert alert-error" role="alert">
              {preview.issues.map((issue) => (
                <li key={issue}>{routeIssueLabel(issue)}</li>
              ))}
            </ul>
          )}

          {preview.canPublish && (
            <>
              <div className="field">
                <label htmlFor="ai-route-reason">変更理由</label>
                <select
                  id="ai-route-reason"
                  value={reasonCode}
                  onChange={(e) =>
                    setReasonCode(e.target.value as AiChangeReason)}
                >
                  {AI_CHANGE_REASONS.map((r) => (
                    <option key={r} value={r}>
                      {AI_CHANGE_REASON_LABELS[r]}
                    </option>
                  ))}
                </select>
              </div>
              <div className="field">
                <label htmlFor="ai-route-note">メモ（任意・300文字まで）</label>
                <textarea
                  id="ai-route-note"
                  rows={2}
                  maxLength={300}
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                />
              </div>
              <div className="field">
                <label htmlFor="ai-route-confirm">
                  確認のため「{AI_CONFIRM_PUBLISH}」と入力
                </label>
                <input
                  id="ai-route-confirm"
                  type="text"
                  value={confirmText}
                  onChange={(e) => setConfirmText(e.target.value)}
                />
              </div>
              <button
                type="button"
                className="btn btn-primary"
                disabled={!confirmed || publishMutation.isPending}
                onClick={() => publishMutation.mutate()}
              >
                切替を実行する
              </button>
            </>
          )}
        </div>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// Rollback（過去 Version を新 Version として複製）
// ------------------------------------------------------------
type AiVersionRow = {
  version: number;
  reasonCode: string;
  createdAt: string | null;
  config: { mode: string | null; primaryModel: string | null };
};

function RollbackPanel({
  featureKey,
  versions,
  currentVersion,
  onDone,
  onError,
}: {
  featureKey: string;
  versions: AiVersionRow[];
  currentVersion: number;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [target, setTarget] = useState<number | null>(null);
  const [confirmText, setConfirmText] = useState('');

  const mutation = useMutation({
    mutationFn: () =>
      rollbackAiRoute({
        featureKey,
        targetVersion: target ?? 0,
        expectedVersion: currentVersion,
      }),
    onSuccess: (result) => {
      setTarget(null);
      setConfirmText('');
      onDone(`v${result.restoredFrom ?? '-'} の内容を v${result.version} として復元しました。`);
    },
    onError,
  });

  const confirmed = confirmText.trim() === AI_CONFIRM_ROLLBACK;

  return (
    <div className="card">
      <h2>設定履歴</h2>
      <p className="hint">
        復元しても過去のバージョンは上書きされず、新しいバージョンとして
        追加されます。Secret は復元対象ではありません。
      </p>
      {versions.length === 0 ? (
        <p className="hint">履歴がありません。</p>
      ) : (
        <div className="table-scroll">
          <table className="data-table">
            <thead>
              <tr>
                <th>Version</th>
                <th>Mode</th>
                <th>Primary</th>
                <th>理由</th>
                <th>日時</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {versions.map((v) => (
                <VersionRow
                  key={v.version}
                  version={v}
                  currentVersion={currentVersion}
                  selected={target === v.version}
                  onSelect={() => {
                    setTarget(v.version);
                    setConfirmText('');
                  }}
                />
              ))}
            </tbody>
          </table>
        </div>
      )}

      <PermissionGate permission="ai.route.write">
        {target !== null && (
          <>
            <div className="field">
              <label htmlFor="ai-rollback-confirm">
                確認のため「{AI_CONFIRM_ROLLBACK}」と入力
              </label>
              <input
                id="ai-rollback-confirm"
                type="text"
                value={confirmText}
                onChange={(e) => setConfirmText(e.target.value)}
              />
            </div>
            <button
              type="button"
              className="btn btn-danger"
              disabled={!confirmed || mutation.isPending}
              onClick={() => mutation.mutate()}
            >
              v{target} の内容を復元する
            </button>
          </>
        )}
      </PermissionGate>
    </div>
  );
}

function VersionRow({
  version,
  currentVersion,
  selected,
  onSelect,
}: {
  version: AiVersionRow;
  currentVersion: number;
  selected: boolean;
  onSelect: () => void;
}) {
  return (
    <tr>
      <td>
        v{version.version}
        {version.version === currentVersion && '（現在）'}
      </td>
      <td>{version.config.mode ?? '-'}</td>
      <td>{version.config.primaryModel ?? '-'}</td>
      <td>{versionReasonLabel(version.reasonCode)}</td>
      <td>{formatDateTime(version.createdAt)}</td>
      <td>
        {version.version !== currentVersion && (
          <button
            type="button"
            className="btn btn-secondary btn-inline"
            onClick={onSelect}
            aria-pressed={selected}
          >
            復元候補にする
          </button>
        )}
      </td>
    </tr>
  );
}
