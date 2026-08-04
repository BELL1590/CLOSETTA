import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { shortenId } from '../../lib/permissions';
import {
  cancelBroadcast,
  fetchBroadcastDetail,
  notifyErrorMessage,
  toNotifyErrorCode,
  type NotifyErrorCode,
} from './notificationApi';
import {
  BROADCAST_STATUS_LABELS,
  CANCEL_REASON_CODES,
  CANCEL_REASON_LABELS,
  DEEP_LINK_LABELS,
  PLAN_LABELS,
  PLATFORM_LABELS,
  type CancelReasonCode,
  type DeepLinkPreset,
} from './notificationTypes';
import { formatLocalDateTime, localTimeZoneName } from './draftState';

/// 実 route → プリセット名（表示用の逆引き）。
const ROUTE_TO_PRESET: Record<string, DeepLinkPreset> = {
  '': 'none',
  '/home': 'home',
  '/closet': 'closet',
  '/wear-log': 'wear_log',
  '/settings': 'notification_settings',
};

const CANCELLABLE = new Set(['queued', 'processing']);

/// 配信詳細。Push Token・User ID 一覧は表示しない（§9.11）。
export function BroadcastDetailPage() {
  const { broadcastId = '' } = useParams();
  const queryClient = useQueryClient();
  const [dialogOpen, setDialogOpen] = useState(false);
  const [reasonCode, setReasonCode] =
    useState<CancelReasonCode>('operator_cancelled');
  const [errorCode, setErrorCode] = useState<NotifyErrorCode | null>(null);
  const [copied, setCopied] = useState(false);

  const detail = useQuery({
    queryKey: ['ops', 'notifications', 'detail', broadcastId],
    queryFn: () => fetchBroadcastDetail(broadcastId),
    retry: false,
    enabled: broadcastId.length > 0,
  });

  const cancel = useMutation({
    mutationFn: () => cancelBroadcast(broadcastId, reasonCode),
    onSuccess: () => {
      setDialogOpen(false);
      setErrorCode(null);
      void queryClient.invalidateQueries({ queryKey: ['ops', 'notifications'] });
    },
    onError: (error) => {
      setDialogOpen(false);
      setErrorCode(toNotifyErrorCode(error));
    },
  });

  if (detail.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (detail.isError) {
    return (
      <section className="page">
        <header className="page-header">
          <h1>配信詳細</h1>
        </header>
        <div className="card">
          <p className="alert alert-error" role="alert">
            {notifyErrorMessage(toNotifyErrorCode(detail.error))}（
            {toNotifyErrorCode(detail.error)}）
          </p>
          <Link to="/notifications">通知センターへ戻る</Link>
        </div>
      </section>
    );
  }

  const row = detail.data;
  const preset = ROUTE_TO_PRESET[row.route ?? ''] ?? 'none';
  const partiallySent = row.cancelled_at !== null && row.sent_count > 0;
  const canCancel = CANCELLABLE.has(row.status) && row.cancelled_at === null;

  async function copyId() {
    try {
      await navigator.clipboard.writeText(broadcastId);
      setCopied(true);
    } catch {
      setCopied(false);
    }
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>配信詳細</h1>
        <span className={`badge badge-${row.status}`}>
          {BROADCAST_STATUS_LABELS[row.status]}
        </span>
        <Link to="/notifications">一覧へ戻る</Link>
      </header>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {notifyErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}

      {partiallySent && (
        <p className="alert alert-warn" role="status">
          一部配信後に停止しました。すでに送信済みの通知は取り消せません。
        </p>
      )}

      <div className="card">
        <h2>内容</h2>
        <dl className="kv">
          <div>
            <dt>Broadcast ID</dt>
            <dd>
              <span className="mono">{shortenId(broadcastId)}</span>{' '}
              <button
                type="button"
                className="btn btn-secondary btn-inline"
                onClick={() => void copyId()}
              >
                {copied ? 'コピーしました' : 'IDをコピー'}
              </button>
            </dd>
          </div>
          <div>
            <dt>タイトル</dt>
            <dd>{row.title}</dd>
          </div>
          <div>
            <dt>本文</dt>
            <dd>{row.body}</dd>
          </div>
          <div>
            <dt>遷移先</dt>
            <dd>{DEEP_LINK_LABELS[preset]}</dd>
          </div>
          <div>
            <dt>対象条件</dt>
            <dd>
              {PLAN_LABELS[row.audience_config?.plan ?? 'all']} /{' '}
              {PLATFORM_LABELS[row.audience_config?.platform ?? 'all']}
              {row.audience_config?.appVersion
                ? ` / v${row.audience_config.appVersion}`
                : ''}
            </dd>
          </div>
        </dl>
      </div>

      <div className="card">
        <h2>日時（{localTimeZoneName()}）</h2>
        <dl className="kv">
          <div>
            <dt>作成者</dt>
            <dd className="mono">{shortenId(row.created_by ?? '')}</dd>
          </div>
          <div>
            <dt>作成日時</dt>
            <dd>{formatLocalDateTime(row.created_at)}</dd>
          </div>
          <div>
            <dt>配信予定日時</dt>
            <dd>{formatLocalDateTime(row.scheduled_for)}</dd>
          </div>
          <div>
            <dt>開始日時</dt>
            <dd>{formatLocalDateTime(row.started_at)}</dd>
          </div>
          <div>
            <dt>完了日時</dt>
            <dd>{formatLocalDateTime(row.completed_at)}</dd>
          </div>
          <div>
            <dt>キャンセル日時</dt>
            <dd>{formatLocalDateTime(row.cancelled_at)}</dd>
          </div>
        </dl>
      </div>

      <div className="card">
        <h2>件数</h2>
        <dl className="kv">
          <div>
            <dt>対象端末数</dt>
            <dd>{row.target_count}</dd>
          </div>
          <div>
            <dt>Queue投入ユーザー数</dt>
            <dd>{row.queued_count}</dd>
          </div>
          <div>
            <dt>成功</dt>
            <dd>{row.sent_count}</dd>
          </div>
          <div>
            <dt>失敗</dt>
            <dd>{row.failed_count}</dd>
          </div>
          <div>
            <dt>スキップ</dt>
            <dd>{row.skipped_count}</dd>
          </div>
        </dl>
      </div>

      <PermissionGate permission="notification.send">
        {canCancel && (
          <div className="card">
            <h2>配信のキャンセル</h2>
            <p className="muted">
              未送信の通知だけをキャンセルします。送信済みの通知は取り消せません。
            </p>
            <button
              type="button"
              className="btn btn-danger"
              onClick={() => setDialogOpen(true)}
              disabled={cancel.isPending}
            >
              配信をキャンセルする
            </button>
          </div>
        )}
      </PermissionGate>

      {dialogOpen && (
        <div className="dialog-backdrop" role="presentation">
          <div
            className="dialog"
            role="dialog"
            aria-modal="true"
            aria-labelledby="bd-cancel-title"
          >
            <h2 id="bd-cancel-title">配信のキャンセル</h2>
            <p className="alert alert-warn" role="alert">
              未送信の通知をキャンセルします。すでに送信済みの通知は取り消せません。
            </p>
            <div className="form-field">
              <label htmlFor="bd-reason">理由</label>
              <select
                id="bd-reason"
                value={reasonCode}
                onChange={(event) =>
                  setReasonCode(event.target.value as CancelReasonCode)
                }
              >
                {CANCEL_REASON_CODES.map((code) => (
                  <option key={code} value={code}>
                    {CANCEL_REASON_LABELS[code]}
                  </option>
                ))}
              </select>
            </div>
            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setDialogOpen(false)}
                disabled={cancel.isPending}
              >
                閉じる
              </button>
              <button
                type="button"
                className="btn btn-danger"
                onClick={() => cancel.mutate()}
                disabled={cancel.isPending}
              >
                {cancel.isPending ? '実行中…' : 'キャンセルを実行'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
