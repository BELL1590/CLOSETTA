import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  fetchRelease,
  fetchReleaseChecklist,
  releaseErrorMessage,
  setChecklistItem,
  toReleaseErrorCode,
} from './releaseApi';
import type { ChecklistItem } from './releaseSchemas';
import {
  CHECKLIST_DISCLAIMER,
  CHECKLIST_STATUSES,
  CHECKLIST_STATUS_LABELS,
  EVIDENCE_DISCLAIMER,
  RELEASE_METRIC_UNAVAILABLE,
  checklistCategoryLabel,
  formatDateTime,
  type ChecklistStatus,
} from './releaseTypes';

/// リリースチェックリスト（実装指示書 §5 / §15）。
///
/// - **実行していない確認を「確認済み」にしない**（画面にも明示する）
/// - 必須項目の免除は owner のみ（DB が拒否する）。理由の記録が必須
/// - Evidence に Secret / 証明書 / URL / ログ全文を入れさせない
/// - AI（OPS-6）の項目は **Health 先行 Deploy の順序**をそのまま並べる
export function ReleaseChecklistPage() {
  const params = useParams();
  const releaseId = params.releaseId ?? '';
  const queryClient = useQueryClient();

  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const release = useQuery({
    queryKey: ['ops', 'releases', 'detail', releaseId],
    queryFn: () => fetchRelease(releaseId),
    retry: false,
    enabled: releaseId.length > 0,
  });

  const checklist = useQuery({
    queryKey: ['ops', 'releases', 'checklist', releaseId],
    queryFn: () => fetchReleaseChecklist(releaseId),
    retry: false,
    enabled: releaseId.length > 0,
  });

  const grouped = useMemo(() => {
    const items = checklist.data ?? [];
    const map = new Map<string, ChecklistItem[]>();
    for (const item of items) {
      const list = map.get(item.category) ?? [];
      list.push(item);
      map.set(item.category, list);
    }
    return [...map.entries()];
  }, [checklist.data]);

  function reportError(error: unknown) {
    const code = toReleaseErrorCode(error);
    setMessage(null);
    setErrorText(`${releaseErrorMessage(code)}（${code}）`);
  }

  function reportSuccess(text: string) {
    setErrorText(null);
    setMessage(text);
    void queryClient.invalidateQueries({ queryKey: ['ops', 'releases'] });
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>リリースチェックリスト</h1>
        <Link
          className="btn btn-secondary btn-inline"
          to={`/releases/${releaseId}`}
        >
          詳細へ戻る
        </Link>
      </header>

      <p className="hint">{CHECKLIST_DISCLAIMER}</p>
      <p className="hint">{EVIDENCE_DISCLAIMER}</p>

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

      {(release.isPending || checklist.isPending) && (
        <p role="status">読み込み中…</p>
      )}
      {(release.isError || checklist.isError) && (
        <p className="alert alert-error" role="alert">
          {RELEASE_METRIC_UNAVAILABLE}：
          {releaseErrorMessage(
            toReleaseErrorCode(release.error ?? checklist.error),
          )}
        </p>
      )}

      {release.isSuccess && checklist.isSuccess && (
        <>
          <div className="card">
            <h2>
              {release.data.publicId} / v{release.data.versionName} (
              {release.data.buildNumber})
            </h2>
            {release.data.checklist !== null && (
              <dl className="kv">
                <div>
                  <dt>必須の未確認</dt>
                  <dd>{release.data.checklist.requiredPending}</dd>
                </div>
                <div>
                  <dt>問題あり</dt>
                  <dd>{release.data.checklist.failed}</dd>
                </div>
                <div>
                  <dt>確認済み</dt>
                  <dd>{release.data.checklist.passed}</dd>
                </div>
                <div>
                  <dt>免除</dt>
                  <dd>{release.data.checklist.waived}</dd>
                </div>
                <div>
                  <dt>対象外</dt>
                  <dd>{release.data.checklist.notApplicable}</dd>
                </div>
              </dl>
            )}
          </div>

          {grouped.map(([category, items]) => (
            <div className="card" key={category}>
              <h2>{checklistCategoryLabel(category)}</h2>
              {category === 'ai' && (
                <p className="hint">
                  AI（OPS-6）は **この順序どおり**に進めてください。
                  ai-provider-health を先に Deploy し、Model の Health を
                  成功させてから稼働可へ昇格し、その後で AI 実行 Function を
                  Deploy します。**未検証 Model を新しい Route へ
                  切り替えないでください。**
                </p>
              )}
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>項目</th>
                      <th>必須</th>
                      <th>状態</th>
                      <th>記録</th>
                      <th>更新</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {items.map((item) => (
                      <ChecklistRow
                        key={item.id}
                        releaseId={releaseId}
                        expectedVersion={release.data.version}
                        item={item}
                        onDone={reportSuccess}
                        onError={reportError}
                      />
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          ))}
        </>
      )}
    </section>
  );
}

function ChecklistRow({
  releaseId,
  expectedVersion,
  item,
  onDone,
  onError,
}: {
  releaseId: string;
  expectedVersion: number;
  item: ChecklistItem;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [open, setOpen] = useState(false);
  const [status, setStatus] = useState<ChecklistStatus>(item.status);
  const [note, setNote] = useState(item.evidenceNote ?? '');
  const [reference, setReference] = useState(item.evidenceReferenceMasked ?? '');
  const [waiverReason, setWaiverReason] = useState(item.waiverReason ?? '');

  const mutation = useMutation({
    mutationFn: () =>
      setChecklistItem({
        releaseId,
        templateKey: item.templateKey,
        status,
        evidenceNote: note.trim() === '' ? null : note.trim(),
        evidenceReferenceMasked:
          reference.trim() === '' ? null : reference.trim(),
        waiverReason:
          status === 'waived' && waiverReason.trim() !== ''
            ? waiverReason.trim()
            : null,
        expectedVersion,
      }),
    onSuccess: () => {
      setOpen(false);
      onDone('チェックリストを更新しました。');
    },
    onError,
  });

  const waiverMissing = status === 'waived' && waiverReason.trim() === '';

  return (
    <>
      <tr>
        <td>{item.title}</td>
        <td>{item.isRequired ? '必須' : '任意'}</td>
        <td>
          <span className={`badge badge-ck-${item.status}`}>
            {CHECKLIST_STATUS_LABELS[item.status]}
          </span>
        </td>
        <td>{item.evidenceNote ?? item.evidenceReferenceMasked ?? '-'}</td>
        <td>{formatDateTime(item.updatedAt)}</td>
        <td>
          <PermissionGate permission="release.write">
            <button
              type="button"
              className="btn btn-secondary btn-inline"
              onClick={() => setOpen((v) => !v)}
            >
              {open ? '閉じる' : '記録する'}
            </button>
          </PermissionGate>
        </td>
      </tr>
      {open && (
        <tr>
          <td colSpan={6}>
            <div className="field">
              <label htmlFor={`ck-status-${item.id}`}>状態</label>
              <select
                id={`ck-status-${item.id}`}
                value={status}
                onChange={(e) => setStatus(e.target.value as ChecklistStatus)}
              >
                {CHECKLIST_STATUSES.map((value) => (
                  <option key={value} value={value}>
                    {CHECKLIST_STATUS_LABELS[value]}
                  </option>
                ))}
              </select>
            </div>
            <div className="field">
              <label htmlFor={`ck-note-${item.id}`}>
                記録（任意・300文字まで）
              </label>
              <input
                id={`ck-note-${item.id}`}
                type="text"
                maxLength={300}
                value={note}
                onChange={(e) => setNote(e.target.value)}
              />
              <p className="hint">{EVIDENCE_DISCLAIMER}</p>
            </div>
            <div className="field">
              <label htmlFor={`ck-ref-${item.id}`}>
                マスク済み参照（任意）
              </label>
              <input
                id={`ck-ref-${item.id}`}
                type="text"
                maxLength={40}
                value={reference}
                placeholder="build-1234 / ****5678"
                onChange={(e) => setReference(e.target.value)}
              />
            </div>
            {status === 'waived' && (
              <div className="field">
                <label htmlFor={`ck-waiver-${item.id}`}>
                  免除の理由（必須）
                </label>
                <textarea
                  id={`ck-waiver-${item.id}`}
                  rows={2}
                  maxLength={300}
                  value={waiverReason}
                  onChange={(e) => setWaiverReason(e.target.value)}
                />
                {item.isRequired && (
                  <p className="alert alert-warn" role="alert">
                    必須項目の免除はオーナーのみが行えます。
                    実行していない確認を「確認済み」にしないでください。
                  </p>
                )}
              </div>
            )}
            <button
              type="button"
              className="btn btn-primary"
              disabled={waiverMissing || mutation.isPending}
              onClick={() => mutation.mutate()}
            >
              保存する
            </button>
          </td>
        </tr>
      )}
    </>
  );
}
