import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  addIncidentUpdate,
  changeIncidentStatus,
  fetchIncidentDetail,
  fetchIncidentTimeline,
  fetchServiceComponents,
  incidentErrorMessage,
  rebuildStatusSnapshot,
  scheduleMaintenance,
  setIncidentBanner,
  setIncidentComponents,
  setIncidentVisibility,
  toIncidentErrorCode,
  type IncidentErrorCode,
} from './incidentApi';
import {
  ALLOWED_INCIDENT_TRANSITIONS,
  COMPONENT_IMPACTS,
  COMPONENT_IMPACT_LABELS,
  CONFIRM_PUBLISH,
  CONFIRM_REOPEN,
  CONFIRM_RESOLVE,
  CONTENT_VIOLATION_LABELS,
  INCIDENT_SEVERITY_LABELS,
  INCIDENT_STATUS_LABELS,
  INCIDENT_TYPE_LABELS,
  INCIDENT_VISIBILITY_LABELS,
  MAX_INTERNAL_NOTE_LENGTH,
  MAX_PUBLIC_MESSAGE_LENGTH,
  findContentViolations,
  isScheduleOverdue,
  validateSchedule,
  type ComponentImpact,
  type IncidentStatus,
} from './incidentTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const EVENT_LABELS: Record<string, string> = {
  created: '作成',
  updated: '内容を更新',
  published: '公開範囲を変更',
  update_added: '公開更新を追加',
  internal_note_added: '内部メモを追加',
  status_changed: '状態を変更',
  components_changed: '影響範囲を変更',
  banner_changed: 'バナー設定を変更',
  scheduled: 'メンテナンスを予約',
  schedule_overdue: '予定終了を超過',
  resolved: '解決',
  reopened: '再発',
  cancelled: '取消',
  snapshot_rebuilt: '公開情報を再生成',
};

/// 障害詳細（実装指示書 §11.4〜§11.8）。
///
/// - **公開文と内部メモは別の入力欄・別の State**（混同しない）
/// - 公開・解決・再発は確認入力を必須にする
/// - 状態遷移は許可された遷移だけを選べる（最終判定は DB）
/// - **ここから Push を自動送信しない**。通知は通知センターへ遷移するだけ
export function IncidentDetailPage() {
  const { incidentId = '' } = useParams();
  const queryClient = useQueryClient();

  const [publicMessage, setPublicMessage] = useState('');
  const [internalNote, setInternalNote] = useState('');
  const [nextStatus, setNextStatus] = useState<IncidentStatus | ''>('');
  const [statusMessage, setStatusMessage] = useState('');
  const [confirmText, setConfirmText] = useState('');
  const [scheduleStart, setScheduleStart] = useState('');
  const [scheduleEnd, setScheduleEnd] = useState('');
  const [errorCode, setErrorCode] = useState<IncidentErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const detail = useQuery({
    queryKey: ['ops', 'incidents', 'detail', incidentId],
    queryFn: () => fetchIncidentDetail(incidentId),
    retry: false,
    enabled: incidentId.length > 0,
  });

  const timeline = useQuery({
    queryKey: ['ops', 'incidents', 'timeline', incidentId],
    queryFn: () => fetchIncidentTimeline(incidentId),
    retry: false,
    enabled: incidentId.length > 0,
  });

  const components = useQuery({
    queryKey: ['ops', 'incidents', 'components'],
    queryFn: fetchServiceComponents,
    retry: false,
  });

  const version = detail.data?.version ?? 0;

  function invalidate() {
    void queryClient.invalidateQueries({ queryKey: ['ops', 'incidents'] });
  }

  function handleError(error: unknown) {
    setNotice(null);
    setErrorCode(toIncidentErrorCode(error));
  }

  function handleSuccess(message: string) {
    setErrorCode(null);
    setNotice(message);
    setConfirmText('');
    invalidate();
  }

  const addUpdate = useMutation({
    mutationFn: (isPublic: boolean) =>
      addIncidentUpdate({
        incidentId,
        publicMessage: isPublic ? publicMessage.trim() : null,
        internalNote: isPublic ? null : internalNote.trim(),
        isPublic,
        expectedVersion: version,
      }),
    onSuccess: (_data, isPublic) => {
      if (isPublic) setPublicMessage('');
      else setInternalNote('');
      handleSuccess(isPublic ? '公開更新を追加しました。' : '内部メモを追加しました。');
    },
    onError: handleError,
  });

  const changeStatus = useMutation({
    mutationFn: () =>
      changeIncidentStatus({
        incidentId,
        status: nextStatus as IncidentStatus,
        publicMessage:
          statusMessage.trim().length > 0 ? statusMessage.trim() : null,
        expectedVersion: version,
      }),
    onSuccess: () => {
      setStatusMessage('');
      setNextStatus('');
      handleSuccess('状態を変更しました。');
    },
    onError: handleError,
  });

  const changeVisibility = useMutation({
    mutationFn: (visibility: 'internal' | 'public') =>
      setIncidentVisibility({ incidentId, visibility, expectedVersion: version }),
    onSuccess: () => handleSuccess('公開範囲を変更しました。'),
    onError: handleError,
  });

  const changeBanner = useMutation({
    mutationFn: (params: {
      enabled: boolean;
      dismissible: boolean;
      priority: number;
    }) => setIncidentBanner({ incidentId, ...params, expectedVersion: version }),
    onSuccess: () => handleSuccess('バナー設定を変更しました。'),
    onError: handleError,
  });

  const changeComponents = useMutation({
    mutationFn: (params: { keys: string[]; impacts: ComponentImpact[] }) =>
      setIncidentComponents({
        incidentId,
        componentKeys: params.keys,
        impacts: params.impacts,
        expectedVersion: version,
      }),
    onSuccess: () => handleSuccess('影響範囲を変更しました。'),
    onError: handleError,
  });

  const schedule = useMutation({
    mutationFn: () =>
      scheduleMaintenance({
        incidentId,
        scheduledStartAt: new Date(scheduleStart).toISOString(),
        scheduledEndAt: new Date(scheduleEnd).toISOString(),
        expectedVersion: version,
      }),
    onSuccess: () => handleSuccess('メンテナンスを予約しました。'),
    onError: handleError,
  });

  const rebuild = useMutation({
    mutationFn: rebuildStatusSnapshot,
    onSuccess: (result) =>
      handleSuccess(`公開情報を再生成しました（v${result.snapshotVersion}）。`),
    onError: handleError,
  });

  if (detail.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (detail.isError || detail.data === undefined) {
    const code = toIncidentErrorCode(detail.error);
    return (
      <section className="page">
        <p className="alert alert-error" role="alert">
          {incidentErrorMessage(code)}（{code}）
        </p>
        <Link className="btn btn-secondary btn-inline" to="/incidents">
          一覧へ戻る
        </Link>
      </section>
    );
  }

  const incident = detail.data;
  const publicViolations = findContentViolations(publicMessage);
  const noteViolations = findContentViolations(internalNote);
  const statusViolations = findContentViolations(statusMessage);
  const scheduleState = validateSchedule(scheduleStart, scheduleEnd);
  const overdue = isScheduleOverdue(incident.scheduledEndAt, incident.status);
  const transitions = ALLOWED_INCIDENT_TRANSITIONS[incident.status];

  // 解決・再発・公開は確認入力を必須にする。
  const requiredConfirm =
    nextStatus === 'resolved'
      ? CONFIRM_RESOLVE
      : nextStatus === 'investigating' && incident.status === 'resolved'
        ? CONFIRM_REOPEN
        : null;
  const statusConfirmed =
    requiredConfirm === null || confirmText.trim() === requiredConfirm;

  return (
    <section className="page">
      <header className="page-header">
        <h1>
          <span className="mono">{incident.publicId}</span> {incident.title}
        </h1>
        <Link className="btn btn-secondary btn-inline" to="/incidents">
          一覧へ戻る
        </Link>
      </header>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {incidentErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}
      {notice !== null && (
        <p className="alert alert-info" role="status">
          {notice}
        </p>
      )}

      <div className="ticket-layout">
        <div className="ticket-main">
          <div className="card">
            <h2>概要</h2>
            <p className="pre-wrap">{incident.summary}</p>
            <dl className="kv">
              <div>
                <dt>重大度</dt>
                <dd>{INCIDENT_SEVERITY_LABELS[incident.severity]}</dd>
              </div>
              <div>
                <dt>状態</dt>
                <dd>{INCIDENT_STATUS_LABELS[incident.status]}</dd>
              </div>
              <div>
                <dt>公開範囲</dt>
                <dd>{INCIDENT_VISIBILITY_LABELS[incident.visibility]}</dd>
              </div>
              <div>
                <dt>種類</dt>
                <dd>{INCIDENT_TYPE_LABELS[incident.incidentType]}</dd>
              </div>
              <div>
                <dt>発生</dt>
                <dd>{formatLocalDateTime(incident.startedAt)}</dd>
              </div>
              <div>
                <dt>解決</dt>
                <dd>{formatLocalDateTime(incident.resolvedAt)}</dd>
              </div>
              <div>
                <dt>予定開始</dt>
                <dd>{formatLocalDateTime(incident.scheduledStartAt)}</dd>
              </div>
              <div>
                <dt>予定終了</dt>
                <dd>
                  {formatLocalDateTime(incident.scheduledEndAt)}
                  {overdue && <span className="hint">（超過）</span>}
                </dd>
              </div>
            </dl>
            {overdue && (
              <p className="muted">
                予定終了時刻を過ぎています。自動では解決になりません。
                内容を確認して「解決」を実行してください。
              </p>
            )}
          </div>

          {/* 公開更新（利用者へ表示される） */}
          <PermissionGate permission="incident.write">
            <div className="card">
              <h2>公開更新を追加</h2>
              <p className="hint">
                ここに書いた内容は <strong>利用者のアプリに表示されます</strong>。
                内部向けの情報は下の「内部メモ」に書いてください。
              </p>
              <div className="field">
                <label htmlFor="inc-public-message">
                  公開メッセージ（{publicMessage.length} /{' '}
                  {MAX_PUBLIC_MESSAGE_LENGTH}）
                </label>
                <textarea
                  id="inc-public-message"
                  rows={4}
                  value={publicMessage}
                  maxLength={MAX_PUBLIC_MESSAGE_LENGTH}
                  onChange={(e) => setPublicMessage(e.target.value)}
                />
                {publicViolations.map((violation) => (
                  <p key={violation} className="alert alert-error" role="alert">
                    {CONTENT_VIOLATION_LABELS[violation]}
                  </p>
                ))}
              </div>
              <div className="field">
                <label htmlFor="inc-confirm-publish">
                  確認のため「{CONFIRM_PUBLISH}」と入力してください
                </label>
                <input
                  id="inc-confirm-publish"
                  type="text"
                  value={confirmText}
                  onChange={(e) => setConfirmText(e.target.value)}
                />
              </div>
              <button
                type="button"
                className="btn btn-primary"
                disabled={
                  publicMessage.trim().length === 0 ||
                  publicViolations.length > 0 ||
                  confirmText.trim() !== CONFIRM_PUBLISH ||
                  addUpdate.isPending
                }
                onClick={() => addUpdate.mutate(true)}
              >
                {addUpdate.isPending ? '追加しています…' : '公開更新を追加'}
              </button>
              <p className="muted">
                公開更新を追加しても Push 通知は送られません。
                通知が必要な場合は通知センターから配信してください。
              </p>
            </div>

            {/* 内部メモ（利用者へは返らない） */}
            <div className="card">
              <h2>内部メモ</h2>
              <p className="hint">
                <strong>内部メモ</strong> は Ops 内だけで見えます。
                利用者向け API には返しません。
              </p>
              <div className="field">
                <label htmlFor="inc-internal-note">
                  内部メモ（{internalNote.length} / {MAX_INTERNAL_NOTE_LENGTH}）
                </label>
                <textarea
                  id="inc-internal-note"
                  rows={4}
                  value={internalNote}
                  maxLength={MAX_INTERNAL_NOTE_LENGTH}
                  onChange={(e) => setInternalNote(e.target.value)}
                />
                {noteViolations.map((violation) => (
                  <p key={violation} className="alert alert-error" role="alert">
                    {CONTENT_VIOLATION_LABELS[violation]}
                  </p>
                ))}
              </div>
              <button
                type="button"
                className="btn btn-secondary"
                disabled={
                  internalNote.trim().length === 0 ||
                  noteViolations.length > 0 ||
                  addUpdate.isPending
                }
                onClick={() => addUpdate.mutate(false)}
              >
                内部メモを追加
              </button>
            </div>
          </PermissionGate>

          <div className="card">
            <h2>時系列</h2>
            {timeline.isPending && <p role="status">読み込み中…</p>}
            {timeline.isError && (
              <p className="alert alert-error" role="alert">
                {incidentErrorMessage(toIncidentErrorCode(timeline.error))}（
                {toIncidentErrorCode(timeline.error)}）
              </p>
            )}
            {timeline.isSuccess && timeline.data.updates.length === 0 && (
              <p role="status">まだ更新はありません。</p>
            )}
            {timeline.isSuccess &&
              timeline.data.updates.map((update) => (
                <article key={update.id} className="thread-item">
                  <header>
                    <span className="badge">
                      {update.isPublic ? '公開更新' : '内部メモ'}
                    </span>{' '}
                    <span className="mono">v{update.version}</span>{' '}
                    {INCIDENT_STATUS_LABELS[update.status]}{' '}
                    {formatLocalDateTime(update.createdAt)}
                  </header>
                  {update.publicMessage !== null && (
                    <p className="pre-wrap">{update.publicMessage}</p>
                  )}
                  {update.internalNote !== null && (
                    <p className="pre-wrap">
                      <strong>内部メモ:</strong> {update.internalNote}
                    </p>
                  )}
                </article>
              ))}

            <h3>操作履歴</h3>
            {timeline.isSuccess && timeline.data.events.length === 0 && (
              <p role="status">履歴はありません。</p>
            )}
            {timeline.isSuccess && timeline.data.events.length > 0 && (
              <ul className="event-list">
                {timeline.data.events.map((event) => (
                  <li key={event.id}>
                    {EVENT_LABELS[event.eventType] ?? event.eventType}{' '}
                    <span className="hint">
                      {formatLocalDateTime(event.createdAt)}
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>

        <aside className="ticket-side">
          <PermissionGate
            permission="incident.write"
            fallback={
              <div className="card">
                <h2>状態</h2>
                <p className="muted">変更する権限がありません。</p>
              </div>
            }
          >
            <div className="card">
              <h2>状態を変更</h2>
              <div className="field">
                <label htmlFor="inc-next-status">次の状態</label>
                <select
                  id="inc-next-status"
                  value={nextStatus}
                  onChange={(e) => {
                    setNextStatus(e.target.value as IncidentStatus | '');
                    setConfirmText('');
                  }}
                >
                  <option value="">選択してください</option>
                  {transitions.map((value) => (
                    <option key={value} value={value}>
                      {INCIDENT_STATUS_LABELS[value]}
                    </option>
                  ))}
                </select>
              </div>
              {nextStatus === 'investigating' &&
                incident.status === 'resolved' && (
                  <p className="alert alert-info" role="status">
                    解決済みの障害を再開します。別件として扱う場合は、
                    この障害は解決のままにして新しい障害情報を作成してください。
                  </p>
                )}
              <div className="field">
                <label htmlFor="inc-status-message">
                  公開メッセージ
                  {incident.visibility === 'public' &&
                    nextStatus === 'resolved' &&
                    '（解決時は必須）'}
                </label>
                <textarea
                  id="inc-status-message"
                  rows={3}
                  value={statusMessage}
                  maxLength={MAX_PUBLIC_MESSAGE_LENGTH}
                  onChange={(e) => setStatusMessage(e.target.value)}
                />
                {statusViolations.map((violation) => (
                  <p key={violation} className="alert alert-error" role="alert">
                    {CONTENT_VIOLATION_LABELS[violation]}
                  </p>
                ))}
              </div>
              {requiredConfirm !== null && (
                <div className="field">
                  <label htmlFor="inc-confirm-status">
                    確認のため「{requiredConfirm}」と入力してください
                  </label>
                  <input
                    id="inc-confirm-status"
                    type="text"
                    value={confirmText}
                    onChange={(e) => setConfirmText(e.target.value)}
                  />
                </div>
              )}
              <button
                type="button"
                className="btn btn-primary"
                disabled={
                  nextStatus === '' ||
                  !statusConfirmed ||
                  statusViolations.length > 0 ||
                  (nextStatus === 'resolved' &&
                    incident.visibility === 'public' &&
                    statusMessage.trim().length === 0) ||
                  changeStatus.isPending
                }
                onClick={() => changeStatus.mutate()}
              >
                {changeStatus.isPending ? '変更しています…' : '状態を変更'}
              </button>
            </div>

            <div className="card">
              <h2>公開範囲</h2>
              <p className="muted">
                {INCIDENT_VISIBILITY_LABELS[incident.visibility]}
              </p>
              <div className="button-row">
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={
                    incident.visibility === 'public' ||
                    changeVisibility.isPending
                  }
                  onClick={() => changeVisibility.mutate('public')}
                >
                  利用者へ公開
                </button>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={
                    incident.visibility === 'internal' ||
                    changeVisibility.isPending
                  }
                  onClick={() => changeVisibility.mutate('internal')}
                >
                  社内のみに戻す
                </button>
              </div>
            </div>

            <div className="card">
              <h2>アプリ内バナー</h2>
              <p className="muted">
                表示中: {incident.bannerEnabled ? 'はい' : 'いいえ'} / 閉じられる:{' '}
                {incident.bannerDismissible ? 'はい' : 'いいえ'} / 優先度:{' '}
                {incident.bannerPriority}
              </p>
              <p className="hint">
                バナーはアプリの画面上部に表示されます。
                閉じられない設定にしても、アプリの操作は妨げません。
              </p>
              <div className="button-row">
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={changeBanner.isPending}
                  onClick={() =>
                    changeBanner.mutate({
                      enabled: !incident.bannerEnabled,
                      dismissible: incident.bannerDismissible,
                      priority: incident.bannerPriority,
                    })
                  }
                >
                  {incident.bannerEnabled ? 'バナーを止める' : 'バナーを表示'}
                </button>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={changeBanner.isPending}
                  onClick={() =>
                    changeBanner.mutate({
                      enabled: incident.bannerEnabled,
                      dismissible: !incident.bannerDismissible,
                      priority: incident.bannerPriority,
                    })
                  }
                >
                  {incident.bannerDismissible
                    ? '閉じられないようにする'
                    : '閉じられるようにする'}
                </button>
              </div>
            </div>

            <div className="card">
              <h2>影響範囲</h2>
              {components.isSuccess && (
                <ul className="event-list">
                  {components.data.map((component) => {
                    const current = incident.componentKeys.find(
                      (c) => c.key === component.componentKey,
                    );
                    return (
                      <li key={component.id}>
                        <label htmlFor={`inc-comp-${component.componentKey}`}>
                          {component.name}
                        </label>
                        <select
                          id={`inc-comp-${component.componentKey}`}
                          value={current?.impact ?? ''}
                          disabled={changeComponents.isPending}
                          onChange={(e) => {
                            const impact = e.target.value;
                            const others = incident.componentKeys.filter(
                              (c) => c.key !== component.componentKey,
                            );
                            const keys = others.map((c) => c.key);
                            const impacts = others.map(
                              (c) => c.impact as ComponentImpact,
                            );
                            if (impact.length > 0) {
                              keys.push(component.componentKey);
                              impacts.push(impact as ComponentImpact);
                            }
                            changeComponents.mutate({ keys, impacts });
                          }}
                        >
                          <option value="">影響なし</option>
                          {COMPONENT_IMPACTS.map((value) => (
                            <option key={value} value={value}>
                              {COMPONENT_IMPACT_LABELS[value]}
                            </option>
                          ))}
                        </select>
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>

            <div className="card">
              <h2>メンテナンス予約</h2>
              <div className="field">
                <label htmlFor="inc-sched-start">開始</label>
                <input
                  id="inc-sched-start"
                  type="datetime-local"
                  value={scheduleStart}
                  onChange={(e) => setScheduleStart(e.target.value)}
                />
              </div>
              <div className="field">
                <label htmlFor="inc-sched-end">終了</label>
                <input
                  id="inc-sched-end"
                  type="datetime-local"
                  value={scheduleEnd}
                  onChange={(e) => setScheduleEnd(e.target.value)}
                />
              </div>
              {scheduleState !== 'ok' && (
                <p className="alert alert-error" role="alert">
                  開始と終了を正しく入力してください（開始 &lt; 終了・180 日以内）。
                </p>
              )}
              <button
                type="button"
                className="btn btn-secondary"
                disabled={scheduleState !== 'ok' || schedule.isPending}
                onClick={() => schedule.mutate()}
              >
                メンテナンスを予約
              </button>
              <p className="muted">
                予定終了を過ぎても自動では解決になりません。運営者が確定します。
              </p>
            </div>

            <div className="card">
              <h2>通知</h2>
              <p className="hint">
                障害情報からは Push を自動送信しません。
                告知が必要な場合は通知センターで作成し、
                内容確認（dryRun）・自分へのテスト送信・二段階確認を経て配信します。
              </p>
              <Link
                className="btn btn-secondary btn-inline"
                to="/notifications/new"
              >
                通知センターで告知を作成
              </Link>
            </div>

            <div className="card">
              <h2>公開情報</h2>
              <button
                type="button"
                className="btn btn-secondary"
                disabled={rebuild.isPending}
                onClick={() => rebuild.mutate()}
              >
                {rebuild.isPending ? '再生成しています…' : '公開情報を再生成'}
              </button>
              <p className="muted">
                アプリへ配信する公開情報を作り直します。
                内部メモ・管理者情報は含まれません。
              </p>
            </div>
          </PermissionGate>
        </aside>
      </div>
    </section>
  );
}
