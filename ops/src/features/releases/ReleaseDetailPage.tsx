import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  approveRelease,
  changeReleaseStatus,
  confirmStoreAvailability,
  fetchRelease,
  rejectRelease,
  releaseErrorMessage,
  requestReleaseApproval,
  toReleaseErrorCode,
} from './releaseApi';
import type { ReleaseDetail } from './releaseSchemas';
import {
  CONFIRM_STORE_AVAILABILITY,
  NO_AUTOMATION_NOTICE,
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_CHANNEL_LABELS,
  RELEASE_INCIDENT_NOTICE,
  RELEASE_PLATFORM_LABELS,
  STORE_CONFIRMATION_NOTICE,
  formatDateTime,
  isChecklistReady,
  isManualRecordStatus,
  nextStatusesFor,
  releaseStatusLabel,
  type ReleaseStatus,
} from './releaseTypes';

/// リリース詳細（実装指示書 §15）。
///
/// - **Ops の状態はストアの状態ではない**と常時表示する
/// - submitted 以降は「手動で記録した値」であると明示する
/// - 作成者本人には承認ボタンを出さない（最終判定は DB）
/// - ストア公開確認は確認入力「ストア確認」が必要
/// - 障害・通知は自動実行せず、固定リンクだけを置く
export function ReleaseDetailPage() {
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

  function invalidate() {
    void queryClient.invalidateQueries({ queryKey: ['ops', 'releases'] });
  }

  function reportError(error: unknown) {
    const code = toReleaseErrorCode(error);
    setMessage(null);
    setErrorText(`${releaseErrorMessage(code)}（${code}）`);
  }

  function reportSuccess(text: string) {
    setErrorText(null);
    setMessage(text);
    invalidate();
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>リリース詳細</h1>
        <div className="button-row">
          <Link
            className="btn btn-secondary btn-inline"
            to={`/releases/${releaseId}/checklist`}
          >
            チェックリスト
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/releases">
            一覧へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">{OPS_NOT_STORE_DISCLAIMER}</p>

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

      {release.isPending && <p role="status">読み込み中…</p>}
      {release.isError && (
        <p className="alert alert-error" role="alert">
          {releaseErrorMessage(toReleaseErrorCode(release.error))}（
          {toReleaseErrorCode(release.error)}）
        </p>
      )}

      {release.isSuccess && (
        <>
          <div className="card">
            <h2>{release.data.releaseTitle}</h2>
            <dl className="kv">
              <div>
                <dt>ID</dt>
                <dd>{release.data.publicId}</dd>
              </div>
              <div>
                <dt>プラットフォーム</dt>
                <dd>{RELEASE_PLATFORM_LABELS[release.data.platform]}</dd>
              </div>
              <div>
                <dt>Version</dt>
                <dd>v{release.data.versionName}</dd>
              </div>
              <div>
                <dt>Build Number</dt>
                <dd>{release.data.buildNumber}</dd>
              </div>
              <div>
                <dt>チャネル</dt>
                <dd>{RELEASE_CHANNEL_LABELS[release.data.channel]}</dd>
              </div>
              <div>
                <dt>状態</dt>
                <dd>
                  <span className={`badge badge-rel-${release.data.status}`}>
                    {releaseStatusLabel(release.data.status)}
                  </span>
                </dd>
              </div>
              <div>
                <dt>ストア公開確認</dt>
                <dd>
                  {release.data.storeConfirmed
                    ? `確認済み（${formatDateTime(release.data.storeAvailableAt)}）`
                    : '未確認'}
                </dd>
              </div>
              <div>
                <dt>Commit</dt>
                <dd>{release.data.sourceCommitSha ?? '-'}</dd>
              </div>
              <div>
                <dt>ブランチ</dt>
                <dd>{release.data.sourceBranch ?? '-'}</dd>
              </div>
              <div>
                <dt>ビルド元</dt>
                <dd>{release.data.buildProvider ?? '-'}</dd>
              </div>
              <div>
                <dt>提出記録</dt>
                <dd>{formatDateTime(release.data.submittedAt)}</dd>
              </div>
              <div>
                <dt>承認</dt>
                <dd>{formatDateTime(release.data.approvedAt)}</dd>
              </div>
              <div>
                <dt>設定バージョン</dt>
                <dd>v{release.data.version}</dd>
              </div>
            </dl>

            {isManualRecordStatus(release.data.status) && (
              <p className="alert alert-warn" role="note">
                この状態は担当者が手動で記録した値です。
                実際の App Store / Google Play の状態とは別に管理されています。
                {NO_AUTOMATION_NOTICE}
              </p>
            )}

            {release.data.publicReleaseNotes !== null && (
              <>
                <h3>公開 Release Notes</h3>
                <p className="pre-wrap">{release.data.publicReleaseNotes}</p>
              </>
            )}
            {release.data.internalSummary !== null && (
              <>
                <h3>社内向けメモ（非公開）</h3>
                <p className="pre-wrap">{release.data.internalSummary}</p>
              </>
            )}
          </div>

          <div className="card">
            <h2>チェックリスト</h2>
            {release.data.checklist === null ? (
              <p className="hint">状態を取得できませんでした。</p>
            ) : (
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
              </dl>
            )}
            <Link
              className="btn btn-secondary btn-inline"
              to={`/releases/${releaseId}/checklist`}
            >
              チェックリストを開く
            </Link>
          </div>

          <PermissionGate permission="release.write">
            <ApprovalPanel
              detail={release.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="release.store.confirm">
            <StoreConfirmPanel
              detail={release.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="release.write">
            <StatusPanel
              detail={release.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <div className="card">
            <h2>承認履歴</h2>
            {release.data.approvals.length === 0 ? (
              <p className="hint">承認申請はありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>種別</th>
                      <th>状態</th>
                      <th>申請メモ</th>
                      <th>審査メモ</th>
                      <th>申請日時</th>
                      <th>審査日時</th>
                    </tr>
                  </thead>
                  <tbody>
                    {release.data.approvals.map((approval, index) => (
                      <tr key={`${approval.requestedAt}-${index}`}>
                        <td>{approval.approvalType}</td>
                        <td>{approval.status}</td>
                        <td>{approval.requestNote ?? '-'}</td>
                        <td>{approval.reviewNote ?? '-'}</td>
                        <td>{formatDateTime(approval.requestedAt)}</td>
                        <td>{formatDateTime(approval.reviewedAt)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="card">
            <h2>変更履歴</h2>
            {release.data.versions.length === 0 ? (
              <p className="hint">履歴がありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Version</th>
                      <th>理由</th>
                      <th>日時</th>
                    </tr>
                  </thead>
                  <tbody>
                    {release.data.versions.map((version) => (
                      <tr key={version.version}>
                        <td>v{version.version}</td>
                        <td>{version.changeReason ?? '-'}</td>
                        <td>{formatDateTime(version.createdAt)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="card">
            <h2>告知・障害の連携</h2>
            <p className="hint">{RELEASE_INCIDENT_NOTICE}</p>
            <div className="button-row">
              <Link
                className="btn btn-secondary btn-inline"
                to="/notifications/new"
              >
                通知センターでリリース告知を作成
              </Link>
              <Link
                className="btn btn-secondary btn-inline"
                to="/incidents/new"
              >
                障害情報を作成
              </Link>
            </div>
          </div>
        </>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// 承認（作成者本人は承認できない）
// ------------------------------------------------------------
function ApprovalPanel({
  detail,
  onDone,
  onError,
}: {
  detail: ReleaseDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [note, setNote] = useState('');
  const checklistReady = isChecklistReady(detail.checklist);

  const request = useMutation({
    mutationFn: () =>
      requestReleaseApproval({
        releaseId: detail.id,
        requestNote: note.trim() === '' ? null : note.trim(),
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setNote('');
      onDone('承認を依頼しました。別の管理者による承認が必要です。');
    },
    onError,
  });

  const approve = useMutation({
    mutationFn: () =>
      approveRelease({
        releaseId: detail.id,
        reviewNote: note.trim() === '' ? null : note.trim(),
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setNote('');
      onDone('承認しました。ストアへの提出は別途、手動で行ってください。');
    },
    onError,
  });

  const reject = useMutation({
    mutationFn: () =>
      rejectRelease({
        releaseId: detail.id,
        reviewNote: note.trim() === '' ? null : note.trim(),
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setNote('');
      onDone('差し戻しました。');
    },
    onError,
  });

  const pending =
    request.isPending || approve.isPending || reject.isPending;

  return (
    <div className="card">
      <h2>承認</h2>
      <p className="hint">
        承認は **別の管理者** が行います。作成者・申請者本人は承認できません。
        Ops の承認はストア審査の承認ではありません。
      </p>

      <div className="field">
        <label htmlFor="rel-approval-note">メモ（任意・300文字まで）</label>
        <textarea
          id="rel-approval-note"
          rows={2}
          maxLength={300}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
      </div>

      {(detail.status === 'draft' || detail.status === 'qa') && (
        <>
          {!checklistReady && (
            <p className="alert alert-warn" role="alert">
              必須チェックリストが完了していないため、承認を依頼できません。
              「問題あり」が残っていないかも確認してください。
            </p>
          )}
          <button
            type="button"
            className="btn btn-primary"
            disabled={!checklistReady || pending}
            onClick={() => request.mutate()}
          >
            承認を依頼する
          </button>
        </>
      )}

      {detail.status === 'ready_for_approval' && (
        <PermissionGate
          permission="release.approve"
          fallback={
            <p className="hint">承認には release.approve 権限が必要です。</p>
          }
        >
          {detail.isOwnRelease ? (
            <p className="alert alert-warn" role="alert">
              自分が作成したリリースは承認できません。別の管理者に依頼してください。
            </p>
          ) : (
            <div className="button-row">
              <button
                type="button"
                className="btn btn-primary btn-inline"
                disabled={pending}
                onClick={() => approve.mutate()}
              >
                承認する
              </button>
              <button
                type="button"
                className="btn btn-danger btn-inline"
                disabled={pending}
                onClick={() => reject.mutate()}
              >
                差し戻す
              </button>
            </div>
          )}
        </PermissionGate>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// ストア公開確認（この操作はストアへ公開しない）
// ------------------------------------------------------------
function StoreConfirmPanel({
  detail,
  onDone,
  onError,
}: {
  detail: ReleaseDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [confirmText, setConfirmText] = useState('');
  const confirmed = confirmText.trim() === CONFIRM_STORE_AVAILABILITY;

  const mutation = useMutation({
    mutationFn: () =>
      confirmStoreAvailability({
        releaseId: detail.id,
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setConfirmText('');
      onDone('ストアで取得できることを確認した記録を残しました。');
    },
    onError,
  });

  if (detail.storeConfirmed) {
    return (
      <div className="card">
        <h2>ストア公開確認</h2>
        <p className="hint">{STORE_CONFIRMATION_NOTICE}</p>
        <p>
          確認済み（{formatDateTime(detail.storeAvailableAt)}）
        </p>
      </div>
    );
  }

  const eligible =
    detail.status === 'store_approved' ||
    detail.status === 'rolling_out' ||
    detail.status === 'live';

  return (
    <div className="card">
      <h2>ストア公開確認</h2>
      <p className="alert alert-warn" role="note">
        {STORE_CONFIRMATION_NOTICE}
      </p>
      <dl className="kv">
        <div>
          <dt>プラットフォーム</dt>
          <dd>{RELEASE_PLATFORM_LABELS[detail.platform]}</dd>
        </div>
        <div>
          <dt>Version</dt>
          <dd>v{detail.versionName}</dd>
        </div>
        <div>
          <dt>Build</dt>
          <dd>{detail.buildNumber}</dd>
        </div>
      </dl>

      {!eligible ? (
        <p className="hint">
          ストア承認済み・配信中・公開中のいずれかになってから記録できます。
        </p>
      ) : (
        <>
          <div className="field">
            <label htmlFor="rel-store-confirm">
              確認のため「{CONFIRM_STORE_AVAILABILITY}」と入力
            </label>
            <input
              id="rel-store-confirm"
              type="text"
              value={confirmText}
              onChange={(e) => setConfirmText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-primary"
            disabled={!confirmed || mutation.isPending}
            onClick={() => mutation.mutate()}
          >
            ストアで取得できることを確認した
          </button>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// 状態変更（ストアへは何も送らない）
// ------------------------------------------------------------
function StatusPanel({
  detail,
  onDone,
  onError,
}: {
  detail: ReleaseDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const candidates = nextStatusesFor(detail.status);
  const [next, setNext] = useState<ReleaseStatus | ''>('');
  const [note, setNote] = useState('');

  const mutation = useMutation({
    mutationFn: () =>
      changeReleaseStatus({
        releaseId: detail.id,
        nextStatus: next as ReleaseStatus,
        note: note.trim() === '' ? null : note.trim(),
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setNext('');
      setNote('');
      onDone('状態を記録しました。ストアへは何も送信していません。');
    },
    onError,
  });

  if (candidates.length === 0) {
    return (
      <div className="card">
        <h2>状態</h2>
        <p className="hint">この状態から進める先はありません。</p>
      </div>
    );
  }

  return (
    <div className="card">
      <h2>状態を記録する</h2>
      <p className="alert alert-warn" role="note">
        ここでの操作はストアへ何も送信しません。
        担当者がストアの画面で確認した結果を記録するだけです。
      </p>
      <div className="field">
        <label htmlFor="rel-next-status">次の状態</label>
        <select
          id="rel-next-status"
          value={next}
          onChange={(e) => setNext(e.target.value as ReleaseStatus | '')}
        >
          <option value="">選択してください</option>
          {candidates.map((value) => (
            <option key={value} value={value}>
              {releaseStatusLabel(value)}
            </option>
          ))}
        </select>
      </div>
      <div className="field">
        <label htmlFor="rel-status-note">メモ（任意・300文字まで）</label>
        <textarea
          id="rel-status-note"
          rows={2}
          maxLength={300}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
      </div>
      {(next === 'rolling_out' || next === 'live') &&
        !detail.storeConfirmed && (
          <p className="alert alert-warn" role="alert">
            先にストア公開確認を記録してください。
          </p>
        )}
      <button
        type="button"
        className="btn btn-primary"
        disabled={next === '' || mutation.isPending}
        onClick={() => mutation.mutate()}
      >
        状態を記録する
      </button>
    </div>
  );
}
