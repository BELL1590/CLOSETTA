import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { shortenId } from '../../lib/permissions';
import {
  faqErrorMessage,
  fetchFaqArticle,
  fetchFaqVersions,
  rollbackFaqArticle,
  toFaqErrorCode,
  type FaqErrorCode,
} from './faqApi';
import { diffLines, summarizeDiff } from './lineDiff';
import { formatLocalDateTime } from '../notifications/draftState';

const ROLLBACK_WORD = '復元';

/// Version 履歴と Rollback（実装指示書 §8.7）。
///
/// 過去 Version 自体は変更しない。Rollback は「対象 Version の内容で
/// 新しい Version を作る」動作で、公開状態は変えない（別途「公開する」が必要）。
export function FaqVersionsPage() {
  const { articleId = '' } = useParams();
  const queryClient = useQueryClient();
  const [selected, setSelected] = useState<number | null>(null);
  const [dialogVersion, setDialogVersion] = useState<number | null>(null);
  const [confirmText, setConfirmText] = useState('');
  const [errorCode, setErrorCode] = useState<FaqErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const article = useQuery({
    queryKey: ['ops', 'faq', 'article', articleId],
    queryFn: () => fetchFaqArticle(articleId),
    retry: false,
    enabled: articleId.length > 0,
  });

  const versions = useQuery({
    queryKey: ['ops', 'faq', 'versions', articleId],
    queryFn: () => fetchFaqVersions(articleId),
    retry: false,
    enabled: articleId.length > 0,
  });

  const rows = useMemo(() => versions.data ?? [], [versions.data]);

  // 選択 Version と、その 1 つ前の Version を比較する。
  const diff = useMemo(() => {
    if (selected === null) return null;
    const index = rows.findIndex((v) => v.version === selected);
    if (index === -1) return null;
    const current = rows[index]!;
    const previous = rows[index + 1];
    return {
      current,
      previous: previous ?? null,
      lines: diffLines(previous?.body_markdown ?? '', current.body_markdown),
    };
  }, [rows, selected]);

  const rollback = useMutation({
    mutationFn: (targetVersion: number) => {
      const expected = article.data?.current_version;
      if (expected === undefined) throw new Error('missing article');
      return rollbackFaqArticle(articleId, targetVersion, expected);
    },
    onSuccess: (result) => {
      setDialogVersion(null);
      setConfirmText('');
      setErrorCode(null);
      setNotice(
        `v${result.currentVersion} として復元しました。公開するには「公開する」を実行してください。`,
      );
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
    },
    onError: (error) => {
      setDialogVersion(null);
      setConfirmText('');
      setNotice(null);
      setErrorCode(toFaqErrorCode(error));
    },
  });

  if (versions.isPending || article.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (versions.isError || article.isError) {
    const error = versions.error ?? article.error;
    return (
      <section className="page">
        <header className="page-header">
          <h1>Version履歴</h1>
        </header>
        <div className="card">
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(error))}（{toFaqErrorCode(error)}）
          </p>
          <Link to="/faq">FAQ管理へ戻る</Link>
        </div>
      </section>
    );
  }

  const publishedVersion = article.data.published_version;

  return (
    <section className="page">
      <header className="page-header">
        <h1>Version履歴</h1>
        <Link to={`/faq/${articleId}`}>記事へ戻る</Link>
        <Link to="/faq">一覧へ戻る</Link>
      </header>

      <div aria-live="polite">
        {errorCode !== null && (
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(errorCode)}（{errorCode}）
          </p>
        )}
        {notice !== null && (
          <p className="alert alert-warn" role="status">
            {notice}
          </p>
        )}
      </div>

      <div className="card">
        <h2>{article.data.title}</h2>
        <div className="table-scroll">
          <table className="data-table">
            <thead>
              <tr>
                <th scope="col">Version</th>
                <th scope="col">作成日時</th>
                <th scope="col">作成者</th>
                <th scope="col">公開中</th>
                <th scope="col">変更メモ</th>
                <th scope="col">差分</th>
                <th scope="col"> </th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row, index) => {
                const previous = rows[index + 1];
                const stat = summarizeDiff(
                  previous?.body_markdown ?? '',
                  row.body_markdown,
                );
                return (
                  <tr key={row.id}>
                    <td>v{row.version}</td>
                    <td>{formatLocalDateTime(row.created_at)}</td>
                    <td className="mono">{shortenId(row.created_by ?? '')}</td>
                    <td>
                      {publishedVersion === row.version ? (
                        <span className="badge badge-faq-published">公開中</span>
                      ) : (
                        '-'
                      )}
                    </td>
                    <td>{row.change_note ?? '-'}</td>
                    <td>
                      +{stat.added} / -{stat.removed}
                    </td>
                    <td>
                      <button
                        type="button"
                        className="btn btn-secondary btn-inline"
                        onClick={() => setSelected(row.version)}
                      >
                        差分を見る
                      </button>
                      <PermissionGate permission="faq.write">
                        {' '}
                        <button
                          type="button"
                          className="btn btn-secondary btn-inline"
                          onClick={() => {
                            setConfirmText('');
                            setDialogVersion(row.version);
                          }}
                          disabled={rollback.isPending}
                        >
                          この版へ戻す
                        </button>
                      </PermissionGate>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>

      {diff !== null && (
        <div className="card">
          <h2>
            v{diff.current.version} の差分
            {diff.previous ? `（v${diff.previous.version} との比較）` : '（初版）'}
          </h2>
          <div className="diff-view">
            {diff.lines.map((line, index) => (
              <div key={index} className={`diff-line diff-${line.kind}`}>
                <span className="diff-marker" aria-hidden="true">
                  {line.kind === 'added' ? '+' : line.kind === 'removed' ? '-' : ' '}
                </span>
                <span className="diff-text">{line.text || ' '}</span>
                <span className="visually-hidden">
                  {line.kind === 'added'
                    ? '（追加）'
                    : line.kind === 'removed'
                      ? '（削除）'
                      : ''}
                </span>
              </div>
            ))}
          </div>
        </div>
      )}

      {dialogVersion !== null && (
        <div className="dialog-backdrop" role="presentation">
          <div
            className="dialog"
            role="dialog"
            aria-modal="true"
            aria-labelledby="faq-rollback-title"
          >
            <h2 id="faq-rollback-title">v{dialogVersion} の内容へ戻します</h2>
            <p className="alert alert-warn" role="alert">
              過去 Version は変更されません。v{dialogVersion} の内容で新しい
              Version を作成します。公開するには、そのあとに「公開する」を実行
              してください。
            </p>
            <div className="form-field">
              <label htmlFor="faq-rollback-confirm">
                実行するには「{ROLLBACK_WORD}」と入力してください
              </label>
              <input
                id="faq-rollback-confirm"
                value={confirmText}
                onChange={(event) => setConfirmText(event.target.value)}
              />
            </div>
            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setDialogVersion(null)}
                disabled={rollback.isPending}
              >
                キャンセル
              </button>
              <button
                type="button"
                className="btn btn-primary"
                disabled={
                  confirmText.trim() !== ROLLBACK_WORD || rollback.isPending
                }
                onClick={() => rollback.mutate(dialogVersion)}
              >
                {rollback.isPending ? '実行中…' : '復元する'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
