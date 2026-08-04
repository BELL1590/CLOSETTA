import { useMemo, useState } from 'react';
import { useNavigate } from 'react-router';

import {
  notifyErrorMessage,
  previewBroadcast,
  queueBroadcast,
  sendTestNotification,
  toNotifyErrorCode,
  type NotifyErrorCode,
} from './notificationApi';
import type { PreviewResult, TestSendResult } from './notificationSchemas';
import {
  AUDIENCE_PLANS,
  AUDIENCE_PLATFORMS,
  DEEP_LINK_LABELS,
  DEEP_LINK_PRESETS,
  DEFAULT_AUDIENCE,
  MAX_BODY_LENGTH,
  MAX_TITLE_LENGTH,
  PLAN_LABELS,
  PLATFORM_LABELS,
  type BroadcastDraft,
  type DeepLinkPreset,
} from './notificationTypes';
import {
  draftHash,
  formatLocalDateTime,
  localTimeZoneName,
  scheduleBounds,
  validateDraft,
} from './draftState';

const CONFIRM_WORD = '配信';

const EMPTY_DRAFT: BroadcastDraft = {
  title: '',
  body: '',
  deepLink: 'none',
  audience: { ...DEFAULT_AUDIENCE },
  scheduledForLocal: '',
};

/// 新規配信。
///
/// 必須操作フロー（§9.6）:
///   内容入力 → 対象件数を確認（dryRun）→ 自分へテスト送信 → 最終確認
///   → 「配信」と入力 → キュー投入
/// 内容・対象・日時を変更したら dryRun とテスト送信の完了状態をリセットする。
export function NewBroadcastPage() {
  const navigate = useNavigate();
  const [draft, setDraft] = useState<BroadcastDraft>(EMPTY_DRAFT);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [errorCode, setErrorCode] = useState<NotifyErrorCode | null>(null);

  const [preview, setPreview] = useState<PreviewResult | null>(null);
  const [lastPreviewHash, setLastPreviewHash] = useState<string | null>(null);
  const [testResult, setTestResult] = useState<TestSendResult | null>(null);
  const [lastTestSendHash, setLastTestSendHash] = useState<string | null>(null);

  const [previewing, setPreviewing] = useState(false);
  const [testing, setTesting] = useState(false);
  const [queueing, setQueueing] = useState(false);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [confirmText, setConfirmText] = useState('');
  // 冪等キーは Dialog を開いた時点で 1 回だけ発行し、二重投入を防ぐ。
  const [idempotencyKey, setIdempotencyKey] = useState<string | null>(null);

  const currentHash = useMemo(() => draftHash(draft), [draft]);
  const bounds = useMemo(() => scheduleBounds(), []);

  const previewFresh = lastPreviewHash === currentHash && preview !== null;
  const testFresh = lastTestSendHash === currentHash && testResult !== null;
  const hasTargets = preview !== null && preview.targetUserCount > 0;
  const canQueue = previewFresh && testFresh && hasTargets;

  function update(patch: Partial<BroadcastDraft>) {
    setDraft((current) => ({ ...current, ...patch }));
    setErrorCode(null);
  }

  function updateAudience(patch: Partial<BroadcastDraft['audience']>) {
    setDraft((current) => ({
      ...current,
      audience: { ...current.audience, ...patch },
    }));
    setErrorCode(null);
  }

  async function handlePreview() {
    if (previewing) return;
    const validation = validateDraft(draft);
    if (!validation.ok) {
      setErrors(validation.errors);
      return;
    }
    setErrors({});
    setErrorCode(null);
    setPreviewing(true);
    try {
      const result = await previewBroadcast(validation.input);
      setPreview(result);
      setLastPreviewHash(currentHash);
    } catch (error) {
      setPreview(null);
      setLastPreviewHash(null);
      setErrorCode(toNotifyErrorCode(error));
    } finally {
      setPreviewing(false);
    }
  }

  async function handleTestSend() {
    if (testing) return;
    const validation = validateDraft(draft);
    if (!validation.ok) {
      setErrors(validation.errors);
      return;
    }
    setErrors({});
    setErrorCode(null);
    setTesting(true);
    try {
      const result = await sendTestNotification({
        title: validation.input.title,
        body: validation.input.body,
        deepLink: validation.input.deepLink,
      });
      setTestResult(result);
      setLastTestSendHash(currentHash);
    } catch (error) {
      setTestResult(null);
      setLastTestSendHash(null);
      setErrorCode(toNotifyErrorCode(error));
    } finally {
      setTesting(false);
    }
  }

  function openDialog() {
    if (!canQueue) return;
    setConfirmText('');
    setIdempotencyKey(crypto.randomUUID());
    setDialogOpen(true);
  }

  async function handleQueue() {
    if (queueing || confirmText.trim() !== CONFIRM_WORD) return;
    if (idempotencyKey === null) return;
    const validation = validateDraft(draft);
    if (!validation.ok) {
      setErrors(validation.errors);
      setDialogOpen(false);
      return;
    }
    setQueueing(true);
    setErrorCode(null);
    try {
      const result = await queueBroadcast(validation.input, idempotencyKey);
      setDialogOpen(false);
      navigate(`/notifications/${result.broadcastId}`);
    } catch (error) {
      setErrorCode(toNotifyErrorCode(error));
      setDialogOpen(false);
    } finally {
      setQueueing(false);
    }
  }

  const validation = validateDraft(draft);
  const scheduledIso = validation.ok ? validation.input.scheduledFor : null;

  return (
    <section className="page">
      <header className="page-header">
        <h1>新規配信</h1>
      </header>

      <div className="card">
        <h2>1. 基本情報</h2>
        <div className="form-field">
          <label htmlFor="nb-title">
            タイトル（{draft.title.trim().length} / {MAX_TITLE_LENGTH}）
          </label>
          <input
            id="nb-title"
            value={draft.title}
            maxLength={MAX_TITLE_LENGTH}
            aria-invalid={errors.title !== undefined}
            onChange={(event) => update({ title: event.target.value })}
          />
          {errors.title && <p className="field-error">{errors.title}</p>}
        </div>

        <div className="form-field">
          <label htmlFor="nb-body">
            本文（{draft.body.trim().length} / {MAX_BODY_LENGTH}）
          </label>
          <textarea
            id="nb-body"
            rows={3}
            value={draft.body}
            maxLength={MAX_BODY_LENGTH}
            aria-invalid={errors.body !== undefined}
            onChange={(event) => update({ body: event.target.value })}
          />
          {errors.body && <p className="field-error">{errors.body}</p>}
        </div>

        <div className="form-field">
          <label htmlFor="nb-deeplink">遷移先</label>
          <select
            id="nb-deeplink"
            value={draft.deepLink}
            onChange={(event) =>
              update({ deepLink: event.target.value as DeepLinkPreset })
            }
          >
            {DEEP_LINK_PRESETS.map((preset) => (
              <option key={preset} value={preset}>
                {DEEP_LINK_LABELS[preset]}
              </option>
            ))}
          </select>
          <p className="muted">
            アプリ内のプリセット画面のみ指定できます（外部URLは指定できません）。
          </p>
        </div>
      </div>

      <div className="card">
        <h2>2. 配信対象</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="nb-plan">プラン</label>
            <select
              id="nb-plan"
              value={draft.audience.plan}
              onChange={(event) =>
                updateAudience({
                  plan: event.target.value as (typeof AUDIENCE_PLANS)[number],
                })
              }
            >
              {AUDIENCE_PLANS.map((plan) => (
                <option key={plan} value={plan}>
                  {PLAN_LABELS[plan]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="nb-platform">OS</label>
            <select
              id="nb-platform"
              value={draft.audience.platform}
              onChange={(event) =>
                updateAudience({
                  platform: event.target
                    .value as (typeof AUDIENCE_PLATFORMS)[number],
                })
              }
            >
              {AUDIENCE_PLATFORMS.map((platform) => (
                <option key={platform} value={platform}>
                  {PLATFORM_LABELS[platform]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="nb-appversion">アプリバージョン（完全一致）</label>
            <input
              id="nb-appversion"
              placeholder="すべて"
              value={draft.audience.appVersion ?? ''}
              aria-invalid={errors.appVersion !== undefined}
              onChange={(event) => {
                const value = event.target.value.trim();
                updateAudience({ appVersion: value.length === 0 ? null : value });
              }}
            />
            {errors.appVersion && (
              <p className="field-error">{errors.appVersion}</p>
            )}
          </div>
        </div>
      </div>

      <div className="card">
        <h2>3. 配信日時</h2>
        <div className="form-field">
          <label htmlFor="nb-schedule">
            配信日時（空欄なら今すぐ・{localTimeZoneName()}）
          </label>
          <input
            id="nb-schedule"
            type="datetime-local"
            min={bounds.min}
            max={bounds.max}
            value={draft.scheduledForLocal}
            aria-invalid={errors.scheduledFor !== undefined}
            onChange={(event) =>
              update({ scheduledForLocal: event.target.value })
            }
          />
          {errors.scheduledFor && (
            <p className="field-error">{errors.scheduledFor}</p>
          )}
          <p className="muted">
            {draft.scheduledForLocal.trim().length === 0
              ? '今すぐ配信します。'
              : `予約配信: ${formatLocalDateTime(scheduledIso)}（${localTimeZoneName()}）`}
          </p>
        </div>
      </div>

      <div className="card">
        <h2>4. 対象件数の確認（dryRun）</h2>
        <p className="muted">
          内容・対象・日時を変更すると、確認とテスト送信の完了状態はリセットされます。
        </p>
        <button
          type="button"
          className="btn btn-secondary"
          onClick={() => void handlePreview()}
          disabled={previewing}
        >
          {previewing ? '確認中…' : '対象件数を確認'}
        </button>

        <div aria-live="polite">
          {previewFresh && preview !== null && (
            <dl className="kv">
              <div>
                <dt>対象ユーザー数</dt>
                <dd>{preview.targetUserCount}</dd>
              </div>
              <div>
                <dt>対象端末数</dt>
                <dd>{preview.targetDeviceCount}</dd>
              </div>
              <div>
                <dt>通知OFFで除外</dt>
                <dd>{preview.settingsExcludedCount}</dd>
              </div>
              <div>
                <dt>無効Tokenで除外</dt>
                <dd>{preview.invalidTokenCount}</dd>
              </div>
              <div>
                <dt>条件不一致で除外</dt>
                <dd>{preview.conditionExcludedCount}</dd>
              </div>
            </dl>
          )}
          {previewFresh && preview !== null && preview.targetUserCount === 0 && (
            <p className="alert alert-warn" role="status">
              条件に一致する配信対象がありません。配信できません。
            </p>
          )}
          {!previewFresh && preview !== null && (
            <p className="alert alert-warn" role="status">
              内容が変更されました。もう一度、対象件数を確認してください。
            </p>
          )}
        </div>
      </div>

      <div className="card">
        <h2>5. 自分へテスト送信</h2>
        <p className="muted">
          ログイン中の管理者本人の端末にだけ送信します。他の利用者には届きません。
        </p>
        <button
          type="button"
          className="btn btn-secondary"
          onClick={() => void handleTestSend()}
          disabled={testing}
        >
          {testing ? '送信中…' : '自分へテスト送信'}
        </button>

        <div aria-live="polite">
          {testFresh && testResult !== null && (
            <>
              <dl className="kv">
                <div>
                  <dt>対象端末数</dt>
                  <dd>{testResult.targetCount}</dd>
                </div>
                <div>
                  <dt>成功</dt>
                  <dd>{testResult.sentCount}</dd>
                </div>
                <div>
                  <dt>失敗</dt>
                  <dd>{testResult.failedCount}</dd>
                </div>
              </dl>
              {testResult.targetCount === 0 && (
                <p className="alert alert-warn" role="status">
                  CLOSETTAアプリへ同じアカウントでログインし、通知を許可した端末が
                  必要です。
                </p>
              )}
            </>
          )}
          {!testFresh && testResult !== null && (
            <p className="alert alert-warn" role="status">
              内容が変更されました。もう一度、テスト送信してください。
            </p>
          )}
        </div>
      </div>

      <div className="card">
        <h2>6. 配信</h2>
        {errorCode !== null && (
          <p className="alert alert-error" role="alert">
            {notifyErrorMessage(errorCode)}（{errorCode}）
          </p>
        )}
        <ul className="checklist">
          <li>{previewFresh ? '済' : '未'}：対象件数の確認（dryRun）</li>
          <li>{testFresh ? '済' : '未'}：自分へテスト送信</li>
          <li>{hasTargets ? '済' : '未'}：配信対象が1件以上</li>
        </ul>
        <button
          type="button"
          className="btn btn-danger"
          onClick={openDialog}
          disabled={!canQueue || queueing}
        >
          配信内容を確認する
        </button>
      </div>

      {dialogOpen && (
        <div className="dialog-backdrop" role="presentation">
          <div
            className="dialog"
            role="dialog"
            aria-modal="true"
            aria-labelledby="nb-dialog-title"
          >
            <h2 id="nb-dialog-title">配信の最終確認</h2>
            <dl className="kv">
              <div>
                <dt>タイトル</dt>
                <dd>{draft.title.trim()}</dd>
              </div>
              <div>
                <dt>本文</dt>
                <dd>{draft.body.trim()}</dd>
              </div>
              <div>
                <dt>遷移先</dt>
                <dd>{DEEP_LINK_LABELS[draft.deepLink]}</dd>
              </div>
              <div>
                <dt>対象条件</dt>
                <dd>
                  {PLAN_LABELS[draft.audience.plan]} /{' '}
                  {PLATFORM_LABELS[draft.audience.platform]}
                  {draft.audience.appVersion
                    ? ` / v${draft.audience.appVersion}`
                    : ''}
                </dd>
              </div>
              <div>
                <dt>対象ユーザー数</dt>
                <dd>{preview?.targetUserCount ?? 0}</dd>
              </div>
              <div>
                <dt>対象端末数</dt>
                <dd>{preview?.targetDeviceCount ?? 0}</dd>
              </div>
              <div>
                <dt>配信日時</dt>
                <dd>
                  {scheduledIso === null
                    ? '今すぐ'
                    : `${formatLocalDateTime(scheduledIso)}（${localTimeZoneName()}）`}
                </dd>
              </div>
            </dl>
            <p className="alert alert-warn" role="alert">
              一度送信したPushは取り消せません。送信済みの通知は端末から削除でき
              ません。
            </p>
            <div className="form-field">
              <label htmlFor="nb-confirm">
                実行するには「{CONFIRM_WORD}」と入力してください
              </label>
              <input
                id="nb-confirm"
                value={confirmText}
                onChange={(event) => setConfirmText(event.target.value)}
              />
            </div>
            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setDialogOpen(false)}
                disabled={queueing}
              >
                キャンセル
              </button>
              <button
                type="button"
                className="btn btn-danger"
                onClick={() => void handleQueue()}
                disabled={queueing || confirmText.trim() !== CONFIRM_WORD}
              >
                {queueing ? '登録中…' : '配信をキューへ投入'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
