import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  activatePolicy,
  approvePolicy,
  cancelPolicy,
  confirmPolicyStore,
  fetchUpdatePolicy,
  releaseErrorMessage,
  requestPolicyApproval,
  toReleaseErrorCode,
} from './releaseApi';
import type { UpdatePolicyDetail } from './releaseSchemas';
import {
  CONFIRM_CANCEL_POLICY,
  CONFIRM_REQUIRED_UPDATE,
  CONFIRM_STORE_AVAILABILITY,
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_INCIDENT_NOTICE,
  RELEASE_PLATFORM_LABELS,
  REQUIRED_UPDATE_REQUIREMENTS,
  STORE_CONFIRMATION_NOTICE,
  UPDATE_POLICY_MODE_LABELS,
  ZERO_GRACE_REASON_LABELS,
  formatDateTime,
  policyIssueLabel,
  policyStatusLabel,
  type ZeroGraceReason,
} from './releaseTypes';

/// 更新ポリシーの詳細（実装指示書 §7 / §15）。
///
/// - **required の有効化には** ストア公開確認・別管理者承認・
///   最低 Build Number・猶予期限がすべて必要
/// - 作成者本人には承認ボタンを出さない（最終判定は DB）
/// - 必須更新の有効化は確認入力「必須更新」、取消は「解除」
/// - 取消すると公開 Snapshot がすぐに作り直される
export function UpdatePolicyDetailPage() {
  const params = useParams();
  const policyId = params.policyId ?? '';
  const queryClient = useQueryClient();

  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const policy = useQuery({
    queryKey: ['ops', 'releases', 'policy', policyId],
    queryFn: () => fetchUpdatePolicy(policyId),
    retry: false,
    enabled: policyId.length > 0,
  });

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
        <h1>更新ポリシー詳細</h1>
        <Link className="btn btn-secondary btn-inline" to="/releases/policies">
          一覧へ戻る
        </Link>
      </header>

      <p className="hint">{OPS_NOT_STORE_DISCLAIMER}</p>
      <p className="hint">{REQUIRED_UPDATE_REQUIREMENTS}</p>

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

      {policy.isPending && <p role="status">読み込み中…</p>}
      {policy.isError && (
        <p className="alert alert-error" role="alert">
          {releaseErrorMessage(toReleaseErrorCode(policy.error))}（
          {toReleaseErrorCode(policy.error)}）
        </p>
      )}

      {policy.isSuccess && (
        <>
          <div className="card">
            <h2>{policy.data.title}</h2>
            <dl className="kv">
              <div>
                <dt>ID</dt>
                <dd>{policy.data.publicId}</dd>
              </div>
              <div>
                <dt>プラットフォーム</dt>
                <dd>{RELEASE_PLATFORM_LABELS[policy.data.platform]}</dd>
              </div>
              <div>
                <dt>種別</dt>
                <dd>
                  <span className={`badge badge-upd-${policy.data.mode}`}>
                    {UPDATE_POLICY_MODE_LABELS[policy.data.mode]}
                  </span>
                </dd>
              </div>
              <div>
                <dt>状態</dt>
                <dd>{policyStatusLabel(policy.data.status)}</dd>
              </div>
              <div>
                <dt>最低 Build Number</dt>
                <dd>{policy.data.minimumBuildNumber ?? '-'}</dd>
              </div>
              <div>
                <dt>推奨 Build Number</dt>
                <dd>{policy.data.recommendedBuildNumber ?? '-'}</dd>
              </div>
              <div>
                <dt>対象 Release</dt>
                <dd>
                  {policy.data.targetRelease === null
                    ? '-'
                    : `${policy.data.targetRelease.publicId} / v${policy.data.targetRelease.versionName} (${policy.data.targetRelease.buildNumber})`}
                </dd>
              </div>
              <div>
                <dt>ストア公開確認</dt>
                <dd>
                  {policy.data.storeAvailabilityConfirmed
                    ? '確認済み'
                    : '未確認'}
                </dd>
              </div>
              <div>
                <dt>適用開始</dt>
                <dd>{formatDateTime(policy.data.effectiveAt)}</dd>
              </div>
              <div>
                <dt>猶予期限</dt>
                <dd>{formatDateTime(policy.data.graceUntil)}</dd>
              </div>
              <div>
                <dt>終了日時</dt>
                <dd>{formatDateTime(policy.data.expiresAt)}</dd>
              </div>
              {policy.data.zeroGraceReasonCode !== null && (
                <div>
                  <dt>短い猶予の理由</dt>
                  <dd>
                    {ZERO_GRACE_REASON_LABELS[
                      policy.data.zeroGraceReasonCode as ZeroGraceReason
                    ] ?? policy.data.zeroGraceReasonCode}
                  </dd>
                </div>
              )}
              <div>
                <dt>設定バージョン</dt>
                <dd>v{policy.data.version}</dd>
              </div>
            </dl>

            <h3>利用者へ表示する文面</h3>
            <p className="pre-wrap">{policy.data.message}</p>
          </div>

          {policy.data.issues.length > 0 && (
            <div className="card">
              <h2>有効化前に解消が必要な項目</h2>
              <ul className="alert alert-warn" role="alert">
                {policy.data.issues.map((issue) => (
                  <li key={issue}>{policyIssueLabel(issue)}</li>
                ))}
              </ul>
            </div>
          )}

          <PermissionGate permission="release.store.confirm">
            <PolicyStorePanel
              detail={policy.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="release.policy.write">
            <PolicyApprovalPanel
              detail={policy.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <PermissionGate permission="release.policy.write">
            <PolicyActivationPanel
              detail={policy.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <div className="card">
            <h2>承認履歴</h2>
            {policy.data.approvals.length === 0 ? (
              <p className="hint">承認申請はありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>状態</th>
                      <th>申請メモ</th>
                      <th>審査メモ</th>
                      <th>申請日時</th>
                      <th>審査日時</th>
                    </tr>
                  </thead>
                  <tbody>
                    {policy.data.approvals.map((approval, index) => (
                      <tr key={`${approval.requestedAt}-${index}`}>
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
            <h2>告知・障害の連携</h2>
            <p className="hint">{RELEASE_INCIDENT_NOTICE}</p>
            <div className="button-row">
              <Link
                className="btn btn-secondary btn-inline"
                to="/notifications/new"
              >
                通知センターでリリース告知を作成
              </Link>
              <Link className="btn btn-secondary btn-inline" to="/incidents/new">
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
// ストア公開確認
// ------------------------------------------------------------
function PolicyStorePanel({
  detail,
  onDone,
  onError,
}: {
  detail: UpdatePolicyDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [confirmText, setConfirmText] = useState('');
  const confirmed = confirmText.trim() === CONFIRM_STORE_AVAILABILITY;

  const mutation = useMutation({
    mutationFn: () =>
      confirmPolicyStore({
        policyId: detail.id,
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setConfirmText('');
      onDone('ストアで取得できることを確認した記録を残しました。');
    },
    onError,
  });

  return (
    <div className="card">
      <h2>ストア公開確認</h2>
      <p className="alert alert-warn" role="note">
        {STORE_CONFIRMATION_NOTICE}
      </p>
      {detail.storeAvailabilityConfirmed ? (
        <p>確認済みです。</p>
      ) : detail.targetRelease === null ? (
        <p className="hint">先に対象 Release を設定してください。</p>
      ) : !detail.targetRelease.storeConfirmed ? (
        <p className="alert alert-warn" role="alert">
          対象 Release 側のストア公開確認が先に必要です。
        </p>
      ) : (
        <>
          <div className="field">
            <label htmlFor="upd-store-confirm">
              確認のため「{CONFIRM_STORE_AVAILABILITY}」と入力
            </label>
            <input
              id="upd-store-confirm"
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
// 承認（作成者本人は承認できない）
// ------------------------------------------------------------
function PolicyApprovalPanel({
  detail,
  onDone,
  onError,
}: {
  detail: UpdatePolicyDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [note, setNote] = useState('');

  const request = useMutation({
    mutationFn: () =>
      requestPolicyApproval({
        policyId: detail.id,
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
      approvePolicy({
        policyId: detail.id,
        reviewNote: note.trim() === '' ? null : note.trim(),
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setNote('');
      onDone('承認しました。有効化は別の操作が必要です。');
    },
    onError,
  });

  const pending = request.isPending || approve.isPending;

  return (
    <div className="card">
      <h2>承認</h2>
      <p className="hint">
        必須更新は **作成者とは別の管理者** が承認します。
        承認しただけでは利用者へ配信されません。
      </p>
      <div className="field">
        <label htmlFor="upd-approval-note">メモ（任意・300文字まで）</label>
        <textarea
          id="upd-approval-note"
          rows={2}
          maxLength={300}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
      </div>

      {detail.status === 'draft' && (
        <>
          {detail.issues.length > 0 && (
            <p className="alert alert-warn" role="alert">
              未解消の項目があるため、承認を依頼できません。
            </p>
          )}
          <button
            type="button"
            className="btn btn-primary"
            disabled={detail.issues.length > 0 || pending}
            onClick={() => request.mutate()}
          >
            承認を依頼する
          </button>
        </>
      )}

      {detail.status === 'pending_approval' && (
        <PermissionGate
          permission="release.approve"
          fallback={
            <p className="hint">承認には release.approve 権限が必要です。</p>
          }
        >
          {detail.isOwnPolicy ? (
            <p className="alert alert-warn" role="alert">
              自分が作成した更新ポリシーは承認できません。
              別の管理者に依頼してください。
            </p>
          ) : (
            <button
              type="button"
              className="btn btn-primary"
              disabled={pending}
              onClick={() => approve.mutate()}
            >
              承認する
            </button>
          )}
        </PermissionGate>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// 有効化・取消
// ------------------------------------------------------------
function PolicyActivationPanel({
  detail,
  onDone,
  onError,
}: {
  detail: UpdatePolicyDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [activateText, setActivateText] = useState('');
  const [cancelText, setCancelText] = useState('');

  const activateWord =
    detail.mode === 'required' ? CONFIRM_REQUIRED_UPDATE : '有効化';
  const canActivate = activateText.trim() === activateWord;
  const canCancel = cancelText.trim() === CONFIRM_CANCEL_POLICY;

  const activate = useMutation({
    mutationFn: () =>
      activatePolicy({
        policyId: detail.id,
        expectedVersion: detail.version,
      }),
    onSuccess: () => {
      setActivateText('');
      onDone('更新ポリシーを有効化しました。公開情報を作り直しました。');
    },
    onError,
  });

  const cancel = useMutation({
    mutationFn: () =>
      cancelPolicy({ policyId: detail.id, expectedVersion: detail.version }),
    onSuccess: () => {
      setCancelText('');
      onDone('更新ポリシーを解除しました。公開情報を作り直しました。');
    },
    onError,
  });

  return (
    <div className="card">
      <h2>有効化・解除</h2>
      <p className="hint">
        有効化すると、この内容が利用者のアプリへ配信されます。
        自動では有効化されません。
      </p>

      {detail.status === 'approved' && (
        <>
          {detail.issues.length > 0 && (
            <p className="alert alert-warn" role="alert">
              未解消の項目があるため、有効化できません。
            </p>
          )}
          <div className="field">
            <label htmlFor="upd-activate-confirm">
              確認のため「{activateWord}」と入力
            </label>
            <input
              id="upd-activate-confirm"
              type="text"
              value={activateText}
              onChange={(e) => setActivateText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-danger"
            disabled={
              !canActivate || detail.issues.length > 0 || activate.isPending
            }
            onClick={() => activate.mutate()}
          >
            有効化する
          </button>
        </>
      )}

      {(detail.status === 'active' ||
        detail.status === 'approved' ||
        detail.status === 'pending_approval' ||
        detail.status === 'draft') && (
        <>
          <div className="field">
            <label htmlFor="upd-cancel-confirm">
              確認のため「{CONFIRM_CANCEL_POLICY}」と入力
            </label>
            <input
              id="upd-cancel-confirm"
              type="text"
              value={cancelText}
              onChange={(e) => setCancelText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-danger"
            disabled={!canCancel || cancel.isPending}
            onClick={() => cancel.mutate()}
          >
            解除する
          </button>
        </>
      )}
    </div>
  );
}
