import { useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useNavigate } from 'react-router';

import {
  incidentErrorMessage,
  saveIncidentDraft,
  toIncidentErrorCode,
  type IncidentErrorCode,
} from './incidentApi';
import {
  CONTENT_VIOLATION_LABELS,
  INCIDENT_SEVERITIES,
  INCIDENT_SEVERITY_LABELS,
  INCIDENT_TYPES,
  INCIDENT_TYPE_LABELS,
  MAX_SUMMARY_LENGTH,
  MAX_TITLE_LENGTH,
  findContentViolations,
  validateSchedule,
  type IncidentSeverity,
  type IncidentType,
} from './incidentTypes';

/// 障害・メンテナンスの新規作成（実装指示書 §11.4）。
///
/// - HTML・画像・外部 URL を入力させない（DB の CHECK でも拒否する）
/// - 作成した時点では **社内のみ**。公開は詳細画面で明示的に行う
/// - **ここから Push は送らない**
export function IncidentEditorPage() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();

  const [title, setTitle] = useState('');
  const [summary, setSummary] = useState('');
  const [severity, setSeverity] = useState<IncidentSeverity>('minor');
  const [incidentType, setIncidentType] = useState<IncidentType>('incident');
  const [scheduledStart, setScheduledStart] = useState('');
  const [scheduledEnd, setScheduledEnd] = useState('');
  const [faqSlug, setFaqSlug] = useState('');
  const [errorCode, setErrorCode] = useState<IncidentErrorCode | null>(null);

  const titleViolations = findContentViolations(title);
  const summaryViolations = findContentViolations(summary);
  const schedule = validateSchedule(scheduledStart, scheduledEnd);

  const slugValid = faqSlug.length === 0 || /^[a-z0-9][a-z0-9-]{1,79}$/.test(faqSlug);

  const canSave =
    title.trim().length > 0 &&
    title.length <= MAX_TITLE_LENGTH &&
    summary.trim().length > 0 &&
    summary.length <= MAX_SUMMARY_LENGTH &&
    titleViolations.length === 0 &&
    summaryViolations.length === 0 &&
    schedule === 'ok' &&
    slugValid;

  const save = useMutation({
    mutationFn: () =>
      saveIncidentDraft({
        incidentId: null,
        title: title.trim(),
        summary: summary.trim(),
        severity,
        incidentType,
        startedAt: null,
        scheduledStartAt:
          scheduledStart.length > 0
            ? new Date(scheduledStart).toISOString()
            : null,
        scheduledEndAt:
          scheduledEnd.length > 0 ? new Date(scheduledEnd).toISOString() : null,
        relatedFaqSlug: faqSlug.length > 0 ? faqSlug : null,
        relatedTicketLabelKey: null,
        expectedVersion: null,
      }),
    onSuccess: (result) => {
      void queryClient.invalidateQueries({ queryKey: ['ops', 'incidents'] });
      void navigate(`/incidents/${result.id}`);
    },
    onError: (error) => setErrorCode(toIncidentErrorCode(error)),
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>障害情報の新規作成</h1>
      </header>

      <div className="card">
        <p className="hint">
          作成した時点では <strong>社内のみ</strong> の状態です。利用者へ公開するには、
          作成後の詳細画面で「利用者へ公開」を実行してください。
          作成・公開のどちらでも Push 通知は自動送信されません。
        </p>

        {errorCode !== null && (
          <p className="alert alert-error" role="alert">
            {incidentErrorMessage(errorCode)}（{errorCode}）
          </p>
        )}

        <div className="field">
          <label htmlFor="inc-title">
            タイトル（{title.length} / {MAX_TITLE_LENGTH}）
          </label>
          <input
            id="inc-title"
            type="text"
            value={title}
            maxLength={MAX_TITLE_LENGTH}
            onChange={(e) => setTitle(e.target.value)}
          />
          {titleViolations.map((violation) => (
            <p key={violation} className="alert alert-error" role="alert">
              {CONTENT_VIOLATION_LABELS[violation]}
            </p>
          ))}
        </div>

        <div className="field">
          <label htmlFor="inc-summary">
            概要（{summary.length} / {MAX_SUMMARY_LENGTH}）
          </label>
          <textarea
            id="inc-summary"
            rows={4}
            value={summary}
            maxLength={MAX_SUMMARY_LENGTH}
            onChange={(e) => setSummary(e.target.value)}
          />
          {summaryViolations.map((violation) => (
            <p key={violation} className="alert alert-error" role="alert">
              {CONTENT_VIOLATION_LABELS[violation]}
            </p>
          ))}
        </div>

        <div className="filter-grid">
          <div className="field">
            <label htmlFor="inc-new-severity">重大度</label>
            <select
              id="inc-new-severity"
              value={severity}
              onChange={(e) => setSeverity(e.target.value as IncidentSeverity)}
            >
              {INCIDENT_SEVERITIES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_SEVERITY_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-new-type">種類</label>
            <select
              id="inc-new-type"
              value={incidentType}
              onChange={(e) => setIncidentType(e.target.value as IncidentType)}
            >
              {INCIDENT_TYPES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_TYPE_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-start">メンテナンス開始（任意）</label>
            <input
              id="inc-start"
              type="datetime-local"
              value={scheduledStart}
              onChange={(e) => setScheduledStart(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="inc-end">メンテナンス終了（任意）</label>
            <input
              id="inc-end"
              type="datetime-local"
              value={scheduledEnd}
              onChange={(e) => setScheduledEnd(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="inc-faq">関連 FAQ の slug（任意）</label>
            <input
              id="inc-faq"
              type="text"
              value={faqSlug}
              onChange={(e) => setFaqSlug(e.target.value)}
              placeholder="login-trouble"
            />
            {!slugValid && (
              <p className="alert alert-error" role="alert">
                slug の形式が正しくありません（英小文字・数字・ハイフン）。
                URL は入力できません。
              </p>
            )}
          </div>
        </div>

        {schedule === 'incomplete' && (
          <p className="alert alert-error" role="alert">
            メンテナンス期間は開始と終了の両方を入力してください。
          </p>
        )}
        {schedule === 'order' && (
          <p className="alert alert-error" role="alert">
            開始は終了より前にしてください。
          </p>
        )}
        {schedule === 'too_far' && (
          <p className="alert alert-error" role="alert">
            予定は 180 日以内にしてください。
          </p>
        )}

        <div className="button-row">
          <button
            type="button"
            className="btn btn-primary"
            disabled={!canSave || save.isPending}
            onClick={() => {
              setErrorCode(null);
              save.mutate();
            }}
          >
            {save.isPending ? '保存しています…' : '下書きとして保存'}
          </button>
          <button
            type="button"
            className="btn btn-secondary"
            onClick={() => void navigate('/incidents')}
          >
            戻る
          </button>
        </div>
      </div>
    </section>
  );
}
