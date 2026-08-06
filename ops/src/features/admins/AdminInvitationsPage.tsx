import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  adminErrorMessage,
  cancelInvitation,
  fetchInvitations,
  inviteAdmin,
  resendInvitation,
  toAdminErrorCode,
} from './adminApi';
import type { InvitationRow } from './adminSchemas';
import {
  ADMIN_METRIC_UNAVAILABLE,
  CONFIRM_CANCEL_INVITE,
  INVITABLE_ROLES,
  INVITE_MAX_SEND_COUNT,
  INVITE_RESEND_INTERVAL_MINUTES,
  NO_SECRET_NOTICE,
  SERVER_ONLY_NOTICE,
  canCancelInvitation,
  canResendInvitation,
  formatDateTime,
  invitationStatusLabel,
  isValidDisplayName,
  isValidEmail,
  roleLabelOf,
  safeMaskedEmail,
  type InvitableRole,
} from './adminTypes';

/// 管理者の招待（実装指示書 §6 / §7）。
///
/// - **Browser から Auth Admin API を呼ばない。** すべて Edge Function 経由
/// - **owner を直接招待できない**（選択肢に owner を出さない）
/// - **Full Email / Invite Token / 招待 URL は保存も表示もしない**
///   （一覧に出るのは Masked Email だけ）
/// - 再送は 15 分に 1 回・最大 5 回。accepted は再送も取消もできない
/// - 取消の確認入力は `招待取消`。**Auth User は削除しない**
export function AdminInvitationsPage() {
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const invitations = useQuery({
    queryKey: ['ops', 'admins', 'invitations'],
    queryFn: () => fetchInvitations(),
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
        <h1>管理者の招待</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings/admins">
            管理者一覧
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/settings">
            管理者設定へ戻る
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

      <PermissionGate
        permission="admin.manage"
        fallback={
          <p className="hint">招待の操作には admin.manage 権限が必要です。</p>
        }
      >
        <InviteForm onDone={reportSuccess} onError={reportError} />
      </PermissionGate>

      {invitations.isPending && <p role="status">読み込み中…</p>}
      {invitations.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(invitations.error))}（
          {toAdminErrorCode(invitations.error)}）
        </p>
      )}

      {invitations.isSuccess && (
        <div className="card">
          <h2>招待</h2>
          {invitations.data.length === 0 ? (
            <p className="hint">招待はまだありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>ID</th>
                    <th>メール（マスク）</th>
                    <th>Role</th>
                    <th>表示名</th>
                    <th>状態</th>
                    <th>送信回数</th>
                    <th>最終送信</th>
                    <th>期限</th>
                    <th />
                  </tr>
                </thead>
                <tbody>
                  {invitations.data.map((row) => (
                    <InvitationRowView
                      key={row.id}
                      row={row}
                      onDone={reportSuccess}
                      onError={reportError}
                    />
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// 招待フォーム（owner は選べない）
// ------------------------------------------------------------
function InviteForm({
  onDone,
  onError,
}: {
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [email, setEmail] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [role, setRole] = useState<InvitableRole>('readonly');

  const emailValid = email === '' || isValidEmail(email);
  const nameValid = displayName === '' || isValidDisplayName(displayName);
  const canSubmit =
    email.trim() !== '' && emailValid && displayName.trim() !== '' && nameValid;

  const mutation = useMutation({
    mutationFn: () =>
      inviteAdmin({
        email: email.trim(),
        displayName: displayName.trim(),
        role,
      }),
    onSuccess: (result) => {
      setEmail('');
      setDisplayName('');
      onDone(
        `招待を作成しました（${result.publicId} / ${
          safeMaskedEmail(result.maskedEmail)
        }）。`,
      );
    },
    onError,
  });

  return (
    <div className="card">
      <h2>管理者を招待する</h2>
      <p className="hint">
        オーナーとして直接招待することはできません。
        通常の Role で招待したあと、二者承認でオーナーへ昇格してください。
      </p>
      <p className="hint">
        メールアドレスはサーバー側でハッシュ化し、
        画面表示用のマスクだけを保存します。
        招待リンクやトークンは保存しません。
      </p>

      <div className="field">
        <label htmlFor="adm-invite-email">メールアドレス</label>
        <input
          id="adm-invite-email"
          type="email"
          value={email}
          autoComplete="off"
          onChange={(e) => setEmail(e.target.value)}
        />
        {!emailValid && (
          <p className="alert alert-error" role="alert">
            メールアドレスの形式を確認してください。
          </p>
        )}
      </div>

      <div className="field">
        <label htmlFor="adm-invite-name">表示名（40文字まで）</label>
        <input
          id="adm-invite-name"
          type="text"
          maxLength={40}
          value={displayName}
          onChange={(e) => setDisplayName(e.target.value)}
        />
        {!nameValid && (
          <p className="alert alert-error" role="alert">
            表示名にメールアドレスは入力できません。40文字までです。
          </p>
        )}
      </div>

      <div className="field">
        <label htmlFor="adm-invite-role">Role</label>
        <select
          id="adm-invite-role"
          value={role}
          onChange={(e) => setRole(e.target.value as InvitableRole)}
        >
          {INVITABLE_ROLES.map((value) => (
            <option key={value} value={value}>
              {roleLabelOf(value)}
            </option>
          ))}
        </select>
      </div>

      <button
        type="button"
        className="btn btn-primary"
        disabled={!canSubmit || mutation.isPending}
        onClick={() => mutation.mutate()}
      >
        招待を送信する
      </button>
    </div>
  );
}

// ------------------------------------------------------------
// 招待 1 件（再送 / 取消）
// ------------------------------------------------------------
function InvitationRowView({
  row,
  onDone,
  onError,
}: {
  row: InvitationRow;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [confirmText, setConfirmText] = useState('');
  const [cancelOpen, setCancelOpen] = useState(false);

  const resend = useMutation({
    mutationFn: () => resendInvitation(row.id),
    onSuccess: () => onDone('招待を再送しました。'),
    onError,
  });

  const cancel = useMutation({
    mutationFn: () =>
      cancelInvitation({
        invitationId: row.id,
        expectedVersion: row.version,
        confirmText: confirmText.trim(),
      }),
    onSuccess: (result) => {
      setCancelOpen(false);
      setConfirmText('');
      onDone(
        result.authBanSucceeded
          ? '招待を取消しました。'
          : '招待を取消しました。ログイン禁止の設定には失敗しています。',
      );
    },
    onError,
  });

  const resendable = canResendInvitation(row.status) &&
    row.canResendNow &&
    row.sendCount < INVITE_MAX_SEND_COUNT;
  const cancellable = canCancelInvitation(row.status);
  const confirmed = confirmText.trim() === CONFIRM_CANCEL_INVITE;

  return (
    <>
      <tr>
        <td>{row.publicId}</td>
        {/* **Masked Email のみ。** */}
        <td>{safeMaskedEmail(row.maskedEmail)}</td>
        <td>{roleLabelOf(row.requestedRole)}</td>
        <td>{row.displayName ?? '-'}</td>
        <td>
          {invitationStatusLabel(row.status)}
          {row.failureCode !== null && (
            <span className="muted"> / {row.failureCode}</span>
          )}
        </td>
        <td>
          {row.sendCount} / {INVITE_MAX_SEND_COUNT}
        </td>
        <td>{formatDateTime(row.lastSentAt)}</td>
        <td>{formatDateTime(row.expiresAt)}</td>
        <td>
          <PermissionGate permission="admin.manage">
            <div className="button-row">
              <button
                type="button"
                className="btn btn-secondary btn-inline"
                disabled={!resendable || resend.isPending}
                onClick={() => resend.mutate()}
                title={
                  resendable
                    ? undefined
                    : `${INVITE_RESEND_INTERVAL_MINUTES}分に1回・最大${INVITE_MAX_SEND_COUNT}回まで`
                }
              >
                再送
              </button>
              <button
                type="button"
                className="btn btn-danger btn-inline"
                disabled={!cancellable}
                onClick={() => setCancelOpen((v) => !v)}
              >
                取消
              </button>
            </div>
          </PermissionGate>
        </td>
      </tr>
      {cancelOpen && (
        <tr>
          <td colSpan={9}>
            <p className="hint">
              取消しても Auth のアカウントは削除しません。
              まだ管理者として作られている場合は無効化し、
              ログイン禁止を試みます。
            </p>
            <div className="field">
              <label htmlFor={`adm-cancel-${row.id}`}>
                確認のため「{CONFIRM_CANCEL_INVITE}」と入力
              </label>
              <input
                id={`adm-cancel-${row.id}`}
                type="text"
                value={confirmText}
                onChange={(e) => setConfirmText(e.target.value)}
              />
            </div>
            <button
              type="button"
              className="btn btn-danger"
              disabled={!confirmed || cancel.isPending}
              onClick={() => cancel.mutate()}
            >
              招待を取消する
            </button>
          </td>
        </tr>
      )}
    </>
  );
}
