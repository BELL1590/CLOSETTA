import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  adminErrorMessage,
  approveAdminChange,
  disableAdmin,
  executeMfaReset,
  executeOwnerChange,
  executeRoleChange,
  fetchAdmin,
  previewRoleChange,
  reactivateAdmin,
  rejectAdminChange,
  requestAdminChange,
  requestMfaReset,
  toAdminErrorCode,
} from './adminApi';
import type { AdminDetail, ChangeRequest } from './adminSchemas';
import {
  ADMIN_METRIC_UNAVAILABLE,
  BAN_FAILURE_NOTICE,
  CONFIRM_DISABLE,
  CONFIRM_MFA_RESET,
  CONFIRM_REACTIVATE,
  DISABLE_NOT_DELETE_NOTICE,
  DISABLE_REASONS,
  IMMEDIATE_BLOCK_NOTICE,
  INVITABLE_ROLES,
  LAST_OWNER_NOTICE,
  LAST_SEEN_NOTICE,
  MFA_RECOVERY_FLOW_NOTICE,
  MFA_RESET_REASONS,
  NO_SECRET_NOTICE,
  SERVER_ONLY_NOTICE,
  TWO_PERSON_APPROVAL_NOTICE,
  authBanStateLabel,
  changeRequestStatusLabel,
  changeTypeLabel,
  disableReasonLabel,
  formatDateTime,
  roleLabelOf,
  safeMaskedEmail,
  securityEventLabel,
  shortAdminId,
  type DisableReason,
  type MfaResetReason,
} from './adminTypes';

/// 管理者の詳細（実装指示書 §8 / §9 / §10 / §13 詳細）。
///
/// **この画面から Supabase Auth Admin API を呼ばない。**
/// 無効化・再有効化・MFA 復旧は Edge Function 経由で行う。
///
/// - 自分自身の Role 変更・無効化・MFA 復旧はできない
/// - **最終 Active Owner は無効化・降格できない**
/// - オーナー昇格 / 降格 / 再有効化 / MFA 復旧は **二者承認**。
///   自分が申請したものは自分で承認できない（承認ボタンを出さない）
/// - **表示しないもの**: Full Email / Password / Factor ID / JWT /
///   Auth Metadata 全文 / IP / User Agent
export function AdminDetailPage() {
  const params = useParams();
  const adminUserId = params.adminId ?? '';
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const detail = useQuery({
    queryKey: ['ops', 'admins', 'detail', adminUserId],
    queryFn: () => fetchAdmin(adminUserId),
    enabled: adminUserId !== '',
    retry: false,
  });

  function reportError(error: unknown) {
    const code = toAdminErrorCode(error);
    setMessage(null);
    setErrorText(`${adminErrorMessage(code)}（${code}）`);
  }

  function reportSuccess(text: string) {
    setErrorText(null);
    setMessage(text);
    void queryClient.invalidateQueries({ queryKey: ['ops', 'admins'] });
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>管理者の詳細</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings/admins">
            管理者一覧へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">{SERVER_ONLY_NOTICE}</p>
      <p className="hint">{NO_SECRET_NOTICE}</p>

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

      {detail.isPending && <p role="status">読み込み中…</p>}
      {detail.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(detail.error))}（
          {toAdminErrorCode(detail.error)}）
        </p>
      )}

      {detail.isSuccess && (
        <>
          <AdminSummaryCard admin={detail.data} />

          <PermissionGate
            permission="admin.manage"
            fallback={
              <p className="hint">
                変更の操作には admin.manage 権限が必要です。
              </p>
            }
          >
            <RoleChangeCard
              admin={detail.data}
              onDone={reportSuccess}
              onError={reportError}
            />
            <DisableCard
              admin={detail.data}
              onDone={reportSuccess}
              onError={reportError}
            />
            <ReactivateCard
              admin={detail.data}
              onDone={reportSuccess}
              onError={reportError}
            />
            <MfaResetCard
              admin={detail.data}
              onDone={reportSuccess}
              onError={reportError}
            />
            <ChangeRequestCard
              admin={detail.data}
              onDone={reportSuccess}
              onError={reportError}
            />
          </PermissionGate>

          <SecurityEventCard admin={detail.data} />
        </>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// 基本情報
// ------------------------------------------------------------
function AdminSummaryCard({ admin }: { admin: AdminDetail }) {
  return (
    <div className="card">
      <h2>{admin.displayName ?? '(表示名なし)'}</h2>

      {admin.isSelf && (
        <p className="alert alert-warn" role="note">
          これはあなた自身の管理者アカウントです。
          自分の Role 変更・無効化・MFA 復旧はできません。
        </p>
      )}
      {admin.isLastActiveOwner && (
        <p className="alert alert-warn" role="note">
          {LAST_OWNER_NOTICE}
        </p>
      )}
      {admin.authBanState === 'ban_failed' && (
        <p className="alert alert-error" role="alert">
          {BAN_FAILURE_NOTICE}
        </p>
      )}
      {admin.authBanState === 'unban_failed' && (
        <p className="alert alert-error" role="alert">
          ログイン禁止の解除に失敗しています。
          再有効化をやり直してください。
        </p>
      )}

      <dl className="kv">
        <div>
          <dt>識別子</dt>
          {/* **Auth User ID 全文は出さない。** */}
          <dd>{shortAdminId(admin.adminUserId)}</dd>
        </div>
        <div>
          <dt>メール（マスク）</dt>
          <dd>{safeMaskedEmail(admin.maskedEmail)}</dd>
        </div>
        <div>
          <dt>Role</dt>
          <dd>{roleLabelOf(admin.role)}</dd>
        </div>
        <div>
          <dt>状態</dt>
          <dd>
            <span
              className={`badge badge-adm-${
                admin.isActive ? 'active' : 'disabled'
              }`}
            >
              {admin.isActive ? '有効' : '無効'}
            </span>
          </dd>
        </div>
        <div>
          <dt>MFA</dt>
          <dd>{admin.mfaVerified ? '確認済み' : '未確認'}</dd>
        </div>
        <div>
          <dt>ログイン</dt>
          <dd>{authBanStateLabel(admin.authBanState)}</dd>
        </div>
        <div>
          <dt>最終利用</dt>
          <dd>{formatDateTime(admin.lastOpsSeenAt)}</dd>
        </div>
        <div>
          <dt>最終 MFA</dt>
          <dd>{formatDateTime(admin.lastAal2SeenAt)}</dd>
        </div>
        <div>
          <dt>最後に見た画面</dt>
          <dd>{admin.lastRouteCategory ?? '-'}</dd>
        </div>
        <div>
          <dt>Role 変更日時</dt>
          <dd>{formatDateTime(admin.roleChangedAt)}</dd>
        </div>
        <div>
          <dt>無効化日時</dt>
          <dd>{formatDateTime(admin.disabledAt)}</dd>
        </div>
        <div>
          <dt>無効化の理由</dt>
          <dd>{disableReasonLabel(admin.disabledReasonCode)}</dd>
        </div>
        <div>
          <dt>再有効化日時</dt>
          <dd>{formatDateTime(admin.reactivatedAt)}</dd>
        </div>
        <div>
          <dt>最終レビュー</dt>
          <dd>{formatDateTime(admin.lastReviewedAt)}</dd>
        </div>
      </dl>
      <p className="hint">{LAST_SEEN_NOTICE}</p>
    </div>
  );
}

// ------------------------------------------------------------
// Role 変更（owner が絡む変更は二者承認の申請になる）
// ------------------------------------------------------------
const ROLE_CHANGE_REASONS = [
  'role_changed',
  'employment_ended',
  'access_review',
  'security_incident',
] as const;

function RoleChangeCard({
  admin,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [nextRole, setNextRole] = useState<string>('readonly');
  const [reasonCode, setReasonCode] = useState<string>('role_changed');
  const [reasonNote, setReasonNote] = useState('');

  const preview = useQuery({
    queryKey: ['ops', 'admins', 'role-preview', admin.adminUserId, nextRole],
    queryFn: () =>
      previewRoleChange({ adminUserId: admin.adminUserId, nextRole }),
    enabled: !admin.isSelf,
    retry: false,
  });

  const execute = useMutation({
    mutationFn: () =>
      executeRoleChange({
        adminUserId: admin.adminUserId,
        nextRole,
        reasonCode,
        expectedVersion: admin.version,
      }),
    onSuccess: () => onDone('Role を変更しました。'),
    onError,
  });

  const request = useMutation({
    mutationFn: () =>
      requestAdminChange({
        adminUserId: admin.adminUserId,
        changeType: nextRole === 'owner' ? 'promote_to_owner' : 'demote_owner',
        reasonCode,
        reasonNote: reasonNote.trim() === '' ? null : reasonNote.trim(),
        afterSnapshot: { role: nextRole },
      }),
    onSuccess: (result) =>
      onDone(
        `二者承認の申請を作成しました（${result.publicId}）。`
        + '別の管理者に承認を依頼してください。',
      ),
    onError,
  });

  // owner が絡む変更は **必ず**二者承認の経路を通す。
  const needsApproval = preview.data?.requiresTwoPersonApproval ?? false;
  const canProceed = preview.data?.canProceed ?? false;

  return (
    <div className="card">
      <h2>Role を変更する</h2>
      <p className="hint">{TWO_PERSON_APPROVAL_NOTICE}</p>

      {admin.isSelf && (
        <p className="alert alert-warn" role="note">
          自分自身の Role は変更できません。
        </p>
      )}

      <div className="field">
        <label htmlFor="adm-next-role">変更後の Role</label>
        <select
          id="adm-next-role"
          value={nextRole}
          disabled={admin.isSelf}
          onChange={(e) => setNextRole(e.target.value)}
        >
          <option value="owner">{roleLabelOf('owner')}</option>
          {INVITABLE_ROLES.map((value) => (
            <option key={value} value={value}>
              {roleLabelOf(value)}
            </option>
          ))}
        </select>
      </div>

      <div className="field">
        <label htmlFor="adm-role-reason">理由</label>
        <select
          id="adm-role-reason"
          value={reasonCode}
          disabled={admin.isSelf}
          onChange={(e) => setReasonCode(e.target.value)}
        >
          {ROLE_CHANGE_REASONS.map((value) => (
            <option key={value} value={value}>
              {disableReasonLabel(value)}
            </option>
          ))}
        </select>
      </div>

      {preview.isError && (
        <p className="alert alert-error" role="alert">
          {adminErrorMessage(toAdminErrorCode(preview.error))}
        </p>
      )}

      {preview.isSuccess && (
        <>
          <dl className="kv">
            <div>
              <dt>現在の Role</dt>
              <dd>{roleLabelOf(preview.data.currentRole)}</dd>
            </div>
            <div>
              <dt>変更後</dt>
              <dd>{roleLabelOf(preview.data.nextRole)}</dd>
            </div>
            <div>
              <dt>二者承認</dt>
              <dd>{needsApproval ? '必要' : '不要'}</dd>
            </div>
          </dl>
          {preview.data.issues.length > 0 && (
            <ul className="alert alert-warn">
              {preview.data.issues.map((issue) => (
                <li key={issue}>{roleIssueLabel(issue)}</li>
              ))}
            </ul>
          )}
        </>
      )}

      {needsApproval ? (
        <>
          <div className="field">
            <label htmlFor="adm-role-note">補足（300文字まで・任意）</label>
            <textarea
              id="adm-role-note"
              maxLength={300}
              rows={3}
              value={reasonNote}
              onChange={(e) => setReasonNote(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-primary"
            disabled={admin.isSelf || !canProceed || request.isPending}
            onClick={() => request.mutate()}
          >
            二者承認を申請する
          </button>
        </>
      ) : (
        <button
          type="button"
          className="btn btn-primary"
          disabled={admin.isSelf || !canProceed || execute.isPending}
          onClick={() => execute.mutate()}
        >
          Role を変更する
        </button>
      )}
    </div>
  );
}

function roleIssueLabel(issue: string): string {
  switch (issue) {
    case 'invalid_role':
      return 'この Role には変更できません。';
    case 'self_change_forbidden':
      return '自分自身の Role は変更できません。';
    case 'no_change':
      return '現在の Role と同じです。';
    case 'last_owner_protected':
      return LAST_OWNER_NOTICE;
    default:
      return issue;
  }
}

// ------------------------------------------------------------
// 緊急無効化（DB を先に確定 → そのあと Auth Ban）
// ------------------------------------------------------------
function DisableCard({
  admin,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [reasonCode, setReasonCode] = useState<DisableReason>(
    'security_incident',
  );
  const [confirmText, setConfirmText] = useState('');

  const disable = useMutation({
    mutationFn: () =>
      disableAdmin({
        adminUserId: admin.adminUserId,
        reasonCode,
        expectedVersion: admin.version,
        confirmText: confirmText.trim(),
      }),
    onSuccess: (result) => {
      setConfirmText('');
      // **Auth Ban に失敗しても管理権限は無効のまま。**
      onDone(
        result.authBanSucceeded
          ? '管理者を無効化し、ログインを禁止しました。'
          : '管理者を無効化しました。'
            + 'ログイン禁止の設定には失敗していますが、'
            + '管理操作はサーバー側で拒否されています。',
      );
    },
    onError,
  });

  if (!admin.isActive) {
    return (
      <div className="card">
        <h2>無効化</h2>
        <p className="hint">この管理者はすでに無効です。</p>
        <p className="hint">{DISABLE_NOT_DELETE_NOTICE}</p>
      </div>
    );
  }

  const blocked = admin.isSelf || admin.isLastActiveOwner;
  const confirmed = confirmText.trim() === CONFIRM_DISABLE;

  return (
    <div className="card">
      <h2>無効化する</h2>
      <p className="hint">{IMMEDIATE_BLOCK_NOTICE}</p>
      <p className="hint">{DISABLE_NOT_DELETE_NOTICE}</p>
      <p className="hint">{BAN_FAILURE_NOTICE}</p>

      {admin.isSelf && (
        <p className="alert alert-warn" role="note">
          自分自身を無効化することはできません。
        </p>
      )}
      {admin.isLastActiveOwner && (
        <p className="alert alert-warn" role="note">
          {LAST_OWNER_NOTICE}
        </p>
      )}

      <div className="field">
        <label htmlFor="adm-disable-reason">理由</label>
        <select
          id="adm-disable-reason"
          value={reasonCode}
          disabled={blocked}
          onChange={(e) => setReasonCode(e.target.value as DisableReason)}
        >
          {DISABLE_REASONS.map((value) => (
            <option key={value} value={value}>
              {disableReasonLabel(value)}
            </option>
          ))}
        </select>
      </div>

      <div className="field">
        <label htmlFor="adm-disable-confirm">
          確認のため「{CONFIRM_DISABLE}」と入力
        </label>
        <input
          id="adm-disable-confirm"
          type="text"
          value={confirmText}
          disabled={blocked}
          onChange={(e) => setConfirmText(e.target.value)}
        />
      </div>

      <button
        type="button"
        className="btn btn-danger"
        disabled={blocked || !confirmed || disable.isPending}
        onClick={() => disable.mutate()}
      >
        いますぐ無効化する
      </button>
    </div>
  );
}

// ------------------------------------------------------------
// 再有効化（**二者承認済みの申請が必要**）
// ------------------------------------------------------------
function ReactivateCard({
  admin,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [confirmText, setConfirmText] = useState('');
  const [reasonNote, setReasonNote] = useState('');

  const approved = admin.changeRequests.find(
    (row) => row.changeType === 'reactivate_admin' && row.status === 'approved',
  );
  const pending = admin.changeRequests.find(
    (row) => row.changeType === 'reactivate_admin' && row.status === 'pending',
  );

  const request = useMutation({
    mutationFn: () =>
      requestAdminChange({
        adminUserId: admin.adminUserId,
        changeType: 'reactivate_admin',
        reasonCode: 'manual_emergency',
        reasonNote: reasonNote.trim() === '' ? null : reasonNote.trim(),
        afterSnapshot: { isActive: true },
      }),
    onSuccess: (result) =>
      onDone(
        `再有効化の申請を作成しました（${result.publicId}）。`
        + '別の管理者に承認を依頼してください。',
      ),
    onError,
  });

  const reactivate = useMutation({
    mutationFn: () => {
      if (approved === undefined) {
        throw new Error('OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED');
      }
      return reactivateAdmin({
        changeRequestId: approved.id,
        adminUserId: admin.adminUserId,
        expectedVersion: admin.version,
        confirmText: confirmText.trim(),
      });
    },
    onSuccess: (result) => {
      setConfirmText('');
      onDone(
        result.requiresMfaEnrollment
          ? '再有効化しました。対象の方は MFA を登録し直してください。'
          : '再有効化しました。',
      );
    },
    onError,
  });

  if (admin.isActive) return null;

  const confirmed = confirmText.trim() === CONFIRM_REACTIVATE;

  return (
    <div className="card">
      <h2>再有効化する</h2>
      <p className="hint">{TWO_PERSON_APPROVAL_NOTICE}</p>
      <p className="hint">
        再有効化は、先にログイン禁止を解除してから管理台帳を有効へ戻します。
        ログイン禁止の解除に失敗した場合は有効へ戻しません。
      </p>

      {approved === undefined ? (
        <>
          {pending !== undefined ? (
            <p className="alert alert-info" role="status">
              承認待ちの申請があります（{pending.publicId}）。
              {pending.isOwnRequest
                ? '申請者は自分で承認できません。別の管理者に依頼してください。'
                : '下の一覧から承認してください。'}
            </p>
          ) : (
            <>
              <div className="field">
                <label htmlFor="adm-reactivate-note">
                  補足（300文字まで・任意）
                </label>
                <textarea
                  id="adm-reactivate-note"
                  maxLength={300}
                  rows={3}
                  value={reasonNote}
                  onChange={(e) => setReasonNote(e.target.value)}
                />
              </div>
              <button
                type="button"
                className="btn btn-primary"
                disabled={admin.isSelf || request.isPending}
                onClick={() => request.mutate()}
              >
                再有効化を申請する
              </button>
            </>
          )}
        </>
      ) : (
        <>
          <p className="alert alert-info" role="status">
            承認済みの申請があります（{approved.publicId}）。
          </p>
          <div className="field">
            <label htmlFor="adm-reactivate-confirm">
              確認のため「{CONFIRM_REACTIVATE}」と入力
            </label>
            <input
              id="adm-reactivate-confirm"
              type="text"
              value={confirmText}
              onChange={(e) => setConfirmText(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-primary"
            disabled={!confirmed || reactivate.isPending}
            onClick={() => reactivate.mutate()}
          >
            再有効化する
          </button>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// MFA 復旧（**二者承認済みのときだけ Factor を削除**）
// ------------------------------------------------------------
function MfaResetCard({
  admin,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [reasonCode, setReasonCode] = useState<MfaResetReason>('mfa_lost');
  const [reasonNote, setReasonNote] = useState('');
  const [requestConfirm, setRequestConfirm] = useState('');
  const [executeConfirm, setExecuteConfirm] = useState('');

  const approved = admin.changeRequests.find(
    (row) => row.changeType === 'mfa_factor_reset' && row.status === 'approved',
  );
  const pending = admin.changeRequests.find(
    (row) => row.changeType === 'mfa_factor_reset' && row.status === 'pending',
  );

  const request = useMutation({
    mutationFn: () =>
      requestMfaReset({
        adminUserId: admin.adminUserId,
        reasonCode,
        reasonNote: reasonNote.trim() === '' ? null : reasonNote.trim(),
        confirmText: requestConfirm.trim(),
      }),
    onSuccess: (result) => {
      setRequestConfirm('');
      onDone(
        `MFA 復旧を申請しました（${result.publicId}）。`
        + '別の管理者に承認を依頼してください。',
      );
    },
    onError,
  });

  const execute = useMutation({
    mutationFn: () => {
      if (approved === undefined) {
        throw new Error('OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED');
      }
      return executeMfaReset({
        changeRequestId: approved.id,
        confirmText: executeConfirm.trim(),
      });
    },
    onSuccess: (result) => {
      setExecuteConfirm('');
      // **Factor ID は返らない。件数だけ表示する。**
      onDone(
        `MFA を ${result.deletedFactorCount} 件削除しました。`
        + '対象の方が MFA を登録し直したあと、'
        + '別の管理者の承認を経て再有効化してください。',
      );
    },
    onError,
  });

  const requestConfirmed = requestConfirm.trim() === CONFIRM_MFA_RESET;
  const executeConfirmed = executeConfirm.trim() === CONFIRM_MFA_RESET;

  return (
    <div className="card">
      <h2>MFA を復旧する</h2>
      <p className="hint">{MFA_RECOVERY_FLOW_NOTICE}</p>
      <p className="hint">{TWO_PERSON_APPROVAL_NOTICE}</p>
      <p className="hint">
        MFA の削除はサーバー側の専用処理だけが行います。
        削除できた件数のみを記録し、Factor ID や秘密鍵は保存しません。
      </p>

      {admin.isSelf && (
        <p className="alert alert-warn" role="note">
          自分自身の MFA 復旧はできません。
          自分が MFA を失った場合は、別のオーナーに依頼してください。
        </p>
      )}
      {admin.isActive && (
        <p className="alert alert-warn" role="note">
          MFA 復旧は、先に対象を無効化してから行ってください。
        </p>
      )}

      {approved === undefined ? (
        pending !== undefined ? (
          <p className="alert alert-info" role="status">
            承認待ちの申請があります（{pending.publicId}）。
            {pending.isOwnRequest
              ? '申請者は自分で承認できません。別の管理者に依頼してください。'
              : '下の一覧から承認してください。'}
          </p>
        ) : (
          <>
            <div className="field">
              <label htmlFor="adm-mfa-reason">理由</label>
              <select
                id="adm-mfa-reason"
                value={reasonCode}
                disabled={admin.isSelf}
                onChange={(e) =>
                  setReasonCode(e.target.value as MfaResetReason)
                }
              >
                {MFA_RESET_REASONS.map((value) => (
                  <option key={value} value={value}>
                    {disableReasonLabel(value)}
                  </option>
                ))}
              </select>
            </div>
            <div className="field">
              <label htmlFor="adm-mfa-note">補足（300文字まで・任意）</label>
              <textarea
                id="adm-mfa-note"
                maxLength={300}
                rows={3}
                value={reasonNote}
                onChange={(e) => setReasonNote(e.target.value)}
              />
            </div>
            <div className="field">
              <label htmlFor="adm-mfa-confirm">
                確認のため「{CONFIRM_MFA_RESET}」と入力
              </label>
              <input
                id="adm-mfa-confirm"
                type="text"
                value={requestConfirm}
                disabled={admin.isSelf}
                onChange={(e) => setRequestConfirm(e.target.value)}
              />
            </div>
            <button
              type="button"
              className="btn btn-primary"
              disabled={admin.isSelf || !requestConfirmed || request.isPending}
              onClick={() => request.mutate()}
            >
              MFA 復旧を申請する
            </button>
          </>
        )
      ) : (
        <>
          <p className="alert alert-info" role="status">
            承認済みの申請があります（{approved.publicId}）。
          </p>
          <div className="field">
            <label htmlFor="adm-mfa-exec-confirm">
              確認のため「{CONFIRM_MFA_RESET}」と入力
            </label>
            <input
              id="adm-mfa-exec-confirm"
              type="text"
              value={executeConfirm}
              onChange={(e) => setExecuteConfirm(e.target.value)}
            />
          </div>
          <button
            type="button"
            className="btn btn-danger"
            disabled={!executeConfirmed || execute.isPending}
            onClick={() => execute.mutate()}
          >
            MFA を削除する
          </button>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------
// 承認待ちの変更（**自分の申請は承認できない**）
// ------------------------------------------------------------
function ChangeRequestCard({
  admin,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  return (
    <div className="card">
      <h2>高権限操作の申請</h2>
      <p className="hint">{TWO_PERSON_APPROVAL_NOTICE}</p>
      {admin.changeRequests.length === 0 ? (
        <p className="hint">申請はありません。</p>
      ) : (
        <div className="table-scroll">
          <table className="data-table">
            <thead>
              <tr>
                <th>ID</th>
                <th>種別</th>
                <th>状態</th>
                <th>理由</th>
                <th>申請日時</th>
                <th>期限</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {admin.changeRequests.map((row) => (
                <ChangeRequestRow
                  key={row.id}
                  admin={admin}
                  row={row}
                  onDone={onDone}
                  onError={onError}
                />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}

function ChangeRequestRow({
  admin,
  row,
  onDone,
  onError,
}: {
  admin: AdminDetail;
  row: ChangeRequest;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const approve = useMutation({
    mutationFn: () =>
      approveAdminChange({
        changeRequestId: row.id,
        expectedVersion: row.version,
      }),
    onSuccess: () => onDone('申請を承認しました。'),
    onError,
  });

  const reject = useMutation({
    mutationFn: () =>
      rejectAdminChange({
        changeRequestId: row.id,
        expectedVersion: row.version,
      }),
    onSuccess: () => onDone('申請を却下しました。'),
    onError,
  });

  const executeOwner = useMutation({
    mutationFn: () =>
      executeOwnerChange({
        changeRequestId: row.id,
        expectedVersion: row.version,
      }),
    onSuccess: () => onDone('オーナーの変更を実行しました。'),
    onError,
  });

  const isOwnerChange =
    row.changeType === 'promote_to_owner' || row.changeType === 'demote_owner';

  return (
    <tr>
      <td>{row.publicId}</td>
      <td>{changeTypeLabel(row.changeType)}</td>
      <td>{changeRequestStatusLabel(row.status)}</td>
      <td>
        {disableReasonLabel(row.reasonCode)}
        {row.reasonNote !== null && (
          <span className="muted"> / {row.reasonNote}</span>
        )}
      </td>
      <td>{formatDateTime(row.requestedAt)}</td>
      <td>{formatDateTime(row.expiresAt)}</td>
      <td>
        {row.status === 'pending' && (
          // **申請者本人・対象本人には承認ボタンを出さない。**
          row.isOwnRequest || admin.isSelf ? (
            <span className="muted">
              自分が申請したものは承認できません
            </span>
          ) : (
            <div className="button-row">
              <button
                type="button"
                className="btn btn-primary btn-inline"
                disabled={approve.isPending}
                onClick={() => approve.mutate()}
              >
                承認
              </button>
              <button
                type="button"
                className="btn btn-secondary btn-inline"
                disabled={reject.isPending}
                onClick={() => reject.mutate()}
              >
                却下
              </button>
            </div>
          )
        )}
        {row.status === 'approved' && isOwnerChange && (
          <button
            type="button"
            className="btn btn-primary btn-inline"
            disabled={executeOwner.isPending}
            onClick={() => executeOwner.mutate()}
          >
            実行
          </button>
        )}
      </td>
    </tr>
  );
}

// ------------------------------------------------------------
// セキュリティ履歴（**Token / Factor ID / Full Email は含まれない**）
// ------------------------------------------------------------
function SecurityEventCard({ admin }: { admin: AdminDetail }) {
  return (
    <div className="card">
      <h2>セキュリティ履歴</h2>
      <p className="hint">{NO_SECRET_NOTICE}</p>
      {admin.securityEvents.length === 0 ? (
        <p className="hint">履歴はありません。</p>
      ) : (
        <div className="table-scroll">
          <table className="data-table">
            <thead>
              <tr>
                <th>日時</th>
                <th>操作</th>
                <th>結果</th>
                <th>理由</th>
              </tr>
            </thead>
            <tbody>
              {admin.securityEvents.map((event, index) => (
                <tr key={`${event.createdAt ?? ''}-${index}`}>
                  <td>{formatDateTime(event.createdAt)}</td>
                  <td>{securityEventLabel(event.eventType)}</td>
                  <td>{event.resultStatus}</td>
                  <td>{disableReasonLabel(event.reasonCode)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
