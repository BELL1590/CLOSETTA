import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  aiErrorMessage,
  createAiModel,
  fetchAiModels,
  setAiModelPricing,
  setAiModelStatus,
  toAiErrorCode,
} from './aiApi';
import {
  AI_CAPABILITIES,
  AI_CAPABILITY_LABELS,
  AI_COST_DISCLAIMER,
  AI_LIFECYCLE_STATUSES,
  AI_SECRET_NOTICE,
  capabilityLabel,
  formatDateTime,
  healthStatusLabel,
  lifecycleLabel,
} from './aiTypes';

/// Model カタログ（実装指示書 §14 Model Catalog）。
///
/// - 新規 Model は必ず `unverified` で作られる（DB 側で固定）
/// - Health 成功前に active へ変更できない（DB 側が拒否する）
/// - **Secret / Endpoint の入力欄は作らない**
/// - 価格は実値を表示せず「設定済みかどうか」だけを出す
export function AiModelsPage() {
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const models = useQuery({
    queryKey: ['ops', 'ai', 'models'],
    queryFn: fetchAiModels,
    retry: false,
  });

  function invalidate() {
    void queryClient.invalidateQueries({ queryKey: ['ops', 'ai'] });
  }

  function reportError(error: unknown) {
    const code = toAiErrorCode(error);
    setMessage(null);
    setErrorText(`${aiErrorMessage(code)}（${code}）`);
  }

  function reportSuccess(text: string) {
    setErrorText(null);
    setMessage(text);
    invalidate();
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>Model カタログ</h1>
        <Link className="btn btn-secondary btn-inline" to="/ai">
          AI Gateway へ戻る
        </Link>
      </header>

      <p className="hint">{AI_SECRET_NOTICE}</p>
      <p className="hint">{AI_COST_DISCLAIMER}</p>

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

      {models.isPending && <p role="status">読み込み中…</p>}
      {models.isError && (
        <p className="alert alert-error" role="alert">
          {aiErrorMessage(toAiErrorCode(models.error))}（
          {toAiErrorCode(models.error)}）
        </p>
      )}

      {models.isSuccess && (
        <div className="card">
          <h2>登録済み Model</h2>
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th>Provider / Model</th>
                  <th>Capability</th>
                  <th>Lifecycle</th>
                  <th>選択可</th>
                  <th>直近 Health</th>
                  <th>検証日時</th>
                  <th>単価設定</th>
                </tr>
              </thead>
              <tbody>
                {models.data.map((m) => (
                  <tr key={m.id}>
                    <td>
                      {m.providerKey} / {m.modelKey}
                    </td>
                    <td>
                      {m.capabilities.length === 0
                        ? '-'
                        : m.capabilities
                          .map((c) => capabilityLabel(c))
                          .join(' / ')}
                    </td>
                    <td>
                      <span
                        className={`badge badge-ai-${m.lifecycleStatus}`}
                      >
                        {lifecycleLabel(m.lifecycleStatus)}
                      </span>
                    </td>
                    <td>{m.isSelectable ? '選択可' : '選択不可'}</td>
                    <td>
                      {healthStatusLabel(m.lastHealthStatus)}
                      {m.lastHealthAt !== null &&
                        `（${formatDateTime(m.lastHealthAt)}）`}
                    </td>
                    <td>{formatDateTime(m.verifiedAt)}</td>
                    <td>
                      {m.pricingConfigured
                        ? `設定済み（${m.pricingCurrency ?? '-'} / ${
                          formatDateTime(m.pricingEffectiveAt)
                        }）`
                        : '未設定'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="hint">
            単価が未設定の Model は推定コストを計算できません。
            推測値を入力せず、Provider の公表価格を確認してから登録してください。
          </p>
        </div>
      )}

      <PermissionGate permission="ai.route.write">
        <CreateModelForm onDone={reportSuccess} onError={reportError} />
        <ModelStatusForm
          models={(models.data ?? []).map((m) => ({
            providerKey: m.providerKey,
            modelKey: m.modelKey,
            verifiedAt: m.verifiedAt,
          }))}
          onDone={reportSuccess}
          onError={reportError}
        />
      </PermissionGate>

      <PermissionGate permission="ai.cost.write">
        <PricingForm
          models={(models.data ?? []).map((m) => ({
            providerKey: m.providerKey,
            modelKey: m.modelKey,
          }))}
          onDone={reportSuccess}
          onError={reportError}
        />
      </PermissionGate>
    </section>
  );
}

// ------------------------------------------------------------
// Model 追加（必ず unverified）
// ------------------------------------------------------------
function CreateModelForm({
  onDone,
  onError,
}: {
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [modelKey, setModelKey] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [capabilities, setCapabilities] = useState<string[]>(['text']);

  const mutation = useMutation({
    mutationFn: () =>
      createAiModel({
        providerKey: 'gemini',
        modelKey: modelKey.trim(),
        displayName: displayName.trim() || null,
        capabilities,
      }),
    onSuccess: () => {
      setModelKey('');
      setDisplayName('');
      onDone('Model を「未検証」として登録しました。Health を実行してください。');
    },
    onError,
  });

  return (
    <div className="card">
      <h2>Model を追加</h2>
      <p className="hint">
        追加した Model は必ず「未検証」になります。Health を成功させてから
        別操作で「稼働可」にしてください。
        API Key と Endpoint はここでは扱いません。
      </p>
      <div className="field">
        <label htmlFor="ai-model-key">Model Key</label>
        <input
          id="ai-model-key"
          type="text"
          value={modelKey}
          maxLength={64}
          placeholder="gemini-2.5-flash"
          onChange={(e) => setModelKey(e.target.value)}
        />
      </div>
      <div className="field">
        <label htmlFor="ai-model-name">表示名（任意）</label>
        <input
          id="ai-model-name"
          type="text"
          value={displayName}
          maxLength={80}
          onChange={(e) => setDisplayName(e.target.value)}
        />
      </div>
      <fieldset className="fieldset">
        <legend>Capability</legend>
        {AI_CAPABILITIES.map((cap) => (
          <label key={cap} className="checkbox-label">
            <input
              type="checkbox"
              checked={capabilities.includes(cap)}
              onChange={(e) =>
                setCapabilities((prev) =>
                  e.target.checked
                    ? [...prev, cap]
                    : prev.filter((c) => c !== cap)
                )}
            />
            <span>{AI_CAPABILITY_LABELS[cap]}</span>
          </label>
        ))}
      </fieldset>
      <button
        type="button"
        className="btn btn-primary"
        disabled={modelKey.trim().length === 0 || mutation.isPending}
        onClick={() => mutation.mutate()}
      >
        未検証として登録する
      </button>
    </div>
  );
}

// ------------------------------------------------------------
// Lifecycle 変更
// ------------------------------------------------------------
function ModelStatusForm({
  models,
  onDone,
  onError,
}: {
  models: { providerKey: string; modelKey: string; verifiedAt: string | null }[];
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [selected, setSelected] = useState('');
  const [lifecycleStatus, setLifecycleStatus] = useState('candidate');
  const [isSelectable, setIsSelectable] = useState(false);

  const hit = models.find((m) => m.modelKey === selected);

  const mutation = useMutation({
    mutationFn: () =>
      setAiModelStatus({
        providerKey: hit?.providerKey ?? '',
        modelKey: selected,
        lifecycleStatus,
        isSelectable,
      }),
    onSuccess: () => onDone('Model の状態を更新しました。'),
    onError,
  });

  return (
    <div className="card">
      <h2>Model の状態を変更</h2>
      <p className="hint">
        Health が成功していない Model は「稼働可」にできません。
        未検証のまま稼働させないための制限です。
      </p>
      <div className="field">
        <label htmlFor="ai-status-model">Model</label>
        <select
          id="ai-status-model"
          value={selected}
          onChange={(e) => setSelected(e.target.value)}
        >
          <option value="">選択してください</option>
          {models.map((m) => (
            <option key={`${m.providerKey}/${m.modelKey}`} value={m.modelKey}>
              {m.providerKey} / {m.modelKey}
            </option>
          ))}
        </select>
      </div>
      {hit !== undefined && hit.verifiedAt === null && (
        <p className="alert alert-warn" role="alert">
          この Model はまだ Health に成功していません。「稼働可」にはできません。
        </p>
      )}
      <div className="field">
        <label htmlFor="ai-status-lifecycle">Lifecycle</label>
        <select
          id="ai-status-lifecycle"
          value={lifecycleStatus}
          onChange={(e) => setLifecycleStatus(e.target.value)}
        >
          {AI_LIFECYCLE_STATUSES.filter((s) => s !== 'unverified').map((s) => (
            <option key={s} value={s}>
              {lifecycleLabel(s)}
            </option>
          ))}
        </select>
      </div>
      <label className="checkbox-label">
        <input
          type="checkbox"
          checked={isSelectable}
          onChange={(e) => setIsSelectable(e.target.checked)}
        />
        <span>ルーティングで選択できるようにする</span>
      </label>
      <button
        type="button"
        className="btn btn-primary"
        disabled={selected === '' || mutation.isPending}
        onClick={() => mutation.mutate()}
      >
        状態を更新する
      </button>
    </div>
  );
}

// ------------------------------------------------------------
// Pricing（推測値を入れない）
// ------------------------------------------------------------
function PricingForm({
  models,
  onDone,
  onError,
}: {
  models: { providerKey: string; modelKey: string }[];
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [selected, setSelected] = useState('');
  const [inputCost, setInputCost] = useState('');
  const [outputCost, setOutputCost] = useState('');
  const [currency, setCurrency] = useState('USD');
  const [effectiveAt, setEffectiveAt] = useState('');
  const [source, setSource] = useState('');

  const hit = models.find((m) => m.modelKey === selected);
  const complete = selected !== '' && inputCost !== '' && outputCost !== '' &&
    currency !== '' && effectiveAt !== '' && source.trim() !== '';

  const mutation = useMutation({
    mutationFn: () =>
      setAiModelPricing({
        providerKey: hit?.providerKey ?? '',
        modelKey: selected,
        inputCostMicrosPerMillion: Number(inputCost),
        outputCostMicrosPerMillion: Number(outputCost),
        currency,
        effectiveAt: new Date(effectiveAt).toISOString(),
        source: source.trim(),
      }),
    onSuccess: () => onDone('単価を更新しました。'),
    onError,
  });

  return (
    <div className="card">
      <h2>単価を設定</h2>
      <p className="hint">
        単価・通貨・適用日・出典をすべて入力したときだけ保存できます。
        推測値は入力しないでください。ここで設定した単価は
        「推定コスト」の計算にのみ使い、実請求額ではありません。
      </p>
      <div className="field">
        <label htmlFor="ai-pricing-model">Model</label>
        <select
          id="ai-pricing-model"
          value={selected}
          onChange={(e) => setSelected(e.target.value)}
        >
          <option value="">選択してください</option>
          {models.map((m) => (
            <option key={`${m.providerKey}/${m.modelKey}`} value={m.modelKey}>
              {m.providerKey} / {m.modelKey}
            </option>
          ))}
        </select>
      </div>
      <div className="field">
        <label htmlFor="ai-pricing-input">
          入力 100 万トークンあたりの単価（micros）
        </label>
        <input
          id="ai-pricing-input"
          type="number"
          min={0}
          value={inputCost}
          onChange={(e) => setInputCost(e.target.value)}
        />
      </div>
      <div className="field">
        <label htmlFor="ai-pricing-output">
          出力 100 万トークンあたりの単価（micros）
        </label>
        <input
          id="ai-pricing-output"
          type="number"
          min={0}
          value={outputCost}
          onChange={(e) => setOutputCost(e.target.value)}
        />
      </div>
      <div className="field">
        <label htmlFor="ai-pricing-currency">通貨</label>
        <input
          id="ai-pricing-currency"
          type="text"
          maxLength={3}
          value={currency}
          onChange={(e) => setCurrency(e.target.value.toUpperCase())}
        />
      </div>
      <div className="field">
        <label htmlFor="ai-pricing-effective">適用日時</label>
        <input
          id="ai-pricing-effective"
          type="datetime-local"
          value={effectiveAt}
          onChange={(e) => setEffectiveAt(e.target.value)}
        />
      </div>
      <div className="field">
        <label htmlFor="ai-pricing-source">出典（公表価格ページ名など）</label>
        <input
          id="ai-pricing-source"
          type="text"
          maxLength={120}
          value={source}
          onChange={(e) => setSource(e.target.value)}
        />
      </div>
      <button
        type="button"
        className="btn btn-primary"
        disabled={!complete || mutation.isPending}
        onClick={() => mutation.mutate()}
      >
        単価を保存する
      </button>
    </div>
  );
}
