import { useEffect, useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useNavigate, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  archiveFaqArticle,
  faqErrorMessage,
  fetchFaqArticle,
  fetchFaqCategories,
  publishFaqArticle,
  rebuildFaqSnapshot,
  saveFaqDraft,
  scheduleFaqArticle,
  toFaqErrorCode,
  type FaqErrorCode,
} from './faqApi';
import {
  APP_VERSION_PATTERN,
  EMPTY_ARTICLE_DRAFT,
  FAQ_PLANS,
  FAQ_PLATFORMS,
  FAQ_PLAN_LABELS,
  FAQ_PLATFORM_LABELS,
  FAQ_STATUS_LABELS,
  MARKDOWN_VIOLATION_MESSAGES,
  MAX_BODY_LENGTH,
  MAX_CHANGE_NOTE_LENGTH,
  MAX_KEYWORDS,
  MAX_KEYWORD_LENGTH,
  MAX_SUMMARY_LENGTH,
  MAX_TITLE_LENGTH,
  SLUG_PATTERN,
  findMarkdownViolations,
  type FaqArticleDraft,
  type FaqPlan,
  type FaqPlatform,
} from './faqTypes';
import { MarkdownPreview } from './MarkdownPreview';
import { localTimeZoneName, scheduleBounds } from '../notifications/draftState';

const PUBLISH_WORD = '公開';
const SCHEDULE_WORD = '予約';
const ARCHIVE_WORD = '非公開';

type DialogKind = 'publish' | 'schedule' | 'archive' | null;

/// FAQ 記事の編集（実装指示書 §8.4 / §8.5 / §8.6）。
///
/// - HTML / 画像 / 外部リンクは入力段階で警告し、サーバー側でも拒否される
/// - Optimistic Lock（expected_version）で他管理者の更新を上書きしない
/// - 公開 / 予約 / 非公開は確認語の入力を必須にする
export function FaqEditorPage() {
  const { articleId } = useParams();
  const isNew = articleId === undefined;
  const navigate = useNavigate();
  const queryClient = useQueryClient();

  const [draft, setDraft] = useState<FaqArticleDraft>(EMPTY_ARTICLE_DRAFT);
  const [baseline, setBaseline] = useState<string>(
    JSON.stringify(EMPTY_ARTICLE_DRAFT),
  );
  const [expectedVersion, setExpectedVersion] = useState<number | null>(null);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [errorCode, setErrorCode] = useState<FaqErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [dialog, setDialog] = useState<DialogKind>(null);
  const [confirmText, setConfirmText] = useState('');
  const [scheduledLocal, setScheduledLocal] = useState('');
  const [keywordInput, setKeywordInput] = useState('');

  const categories = useQuery({
    queryKey: ['ops', 'faq', 'categories'],
    queryFn: fetchFaqCategories,
    retry: false,
  });

  const article = useQuery({
    queryKey: ['ops', 'faq', 'article', articleId],
    queryFn: () => fetchFaqArticle(articleId!),
    retry: false,
    enabled: !isNew,
  });

  // 読み込んだ記事をフォームへ反映する（1回だけ）。
  useEffect(() => {
    if (!article.isSuccess) return;
    const row = article.data;
    const category = (categories.data ?? []).find(
      (c) => c.id === row.category_id,
    );
    const loaded: FaqArticleDraft = {
      title: row.title,
      slug: row.slug,
      categoryKey: category?.category_key ?? '',
      summary: row.summary ?? '',
      bodyMarkdown: row.body_markdown,
      searchKeywords: row.search_keywords,
      platforms: row.platforms,
      plans: row.plans,
      minAppVersion: row.min_app_version ?? '',
      maxAppVersion: row.max_app_version ?? '',
      sortOrder: row.sort_order,
      changeNote: '',
    };
    setDraft(loaded);
    setBaseline(JSON.stringify(loaded));
    setExpectedVersion(row.current_version);
  }, [article.isSuccess, article.data, categories.data]);

  const bounds = useMemo(() => scheduleBounds(), []);
  const violations = useMemo(
    () => findMarkdownViolations(draft.bodyMarkdown),
    [draft.bodyMarkdown],
  );
  const dirty = JSON.stringify(draft) !== baseline;

  // 未保存のまま離脱しようとしたら警告する。
  useEffect(() => {
    if (!dirty) return;
    const handler = (event: BeforeUnloadEvent) => {
      event.preventDefault();
      event.returnValue = '';
    };
    window.addEventListener('beforeunload', handler);
    return () => window.removeEventListener('beforeunload', handler);
  }, [dirty]);

  function update(patch: Partial<FaqArticleDraft>) {
    setDraft((current) => ({ ...current, ...patch }));
    setErrorCode(null);
    setNotice(null);
  }

  function toggleArrayValue<T extends string>(
    list: T[],
    value: T,
    fallback: T,
  ): T[] {
    // 「すべて」を選んだら単独に、個別を選んだら「すべて」を外す。
    if (value === fallback) return [fallback];
    const without = list.filter((v) => v !== fallback);
    const next = without.includes(value)
      ? without.filter((v) => v !== value)
      : [...without, value];
    return next.length === 0 ? [fallback] : next;
  }

  function validate(): boolean {
    const next: Record<string, string> = {};
    if (draft.title.trim().length === 0) next.title = 'タイトルを入力してください。';
    else if (draft.title.trim().length > MAX_TITLE_LENGTH) {
      next.title = `タイトルは${MAX_TITLE_LENGTH}文字以内で入力してください。`;
    }
    if (!SLUG_PATTERN.test(draft.slug.trim())) {
      next.slug = 'slug は半角英小文字・数字・ハイフンで 2〜80 文字です。';
    }
    if (draft.categoryKey.length === 0) {
      next.categoryKey = 'カテゴリを選択してください。';
    }
    if (draft.summary.trim().length > MAX_SUMMARY_LENGTH) {
      next.summary = `概要は${MAX_SUMMARY_LENGTH}文字以内で入力してください。`;
    }
    if (draft.bodyMarkdown.trim().length === 0) {
      next.bodyMarkdown = '本文を入力してください。';
    } else if (violations.length > 0) {
      next.bodyMarkdown = violations
        .map((v) => MARKDOWN_VIOLATION_MESSAGES[v])
        .join(' ');
    }
    if (draft.minAppVersion && !APP_VERSION_PATTERN.test(draft.minAppVersion)) {
      next.minAppVersion = 'バージョンの形式が正しくありません。';
    }
    if (draft.maxAppVersion && !APP_VERSION_PATTERN.test(draft.maxAppVersion)) {
      next.maxAppVersion = 'バージョンの形式が正しくありません。';
    }
    if (draft.changeNote.length > MAX_CHANGE_NOTE_LENGTH) {
      next.changeNote = `変更メモは${MAX_CHANGE_NOTE_LENGTH}文字以内で入力してください。`;
    }
    setErrors(next);
    return Object.keys(next).length === 0;
  }

  const save = useMutation({
    mutationFn: () =>
      saveFaqDraft({
        articleId: articleId ?? null,
        expectedVersion,
        draft,
      }),
    onSuccess: (result) => {
      setErrorCode(null);
      setNotice(`下書きを保存しました（v${result.currentVersion}）`);
      setExpectedVersion(result.currentVersion);
      setBaseline(JSON.stringify({ ...draft, changeNote: draft.changeNote }));
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
      if (isNew) navigate(`/faq/${result.articleId}`, { replace: true });
    },
    onError: (error) => {
      setNotice(null);
      setErrorCode(toFaqErrorCode(error));
    },
  });

  const statusChange = useMutation({
    mutationFn: async (kind: Exclude<DialogKind, null>) => {
      if (articleId === undefined || expectedVersion === null) {
        throw new Error('missing article');
      }
      if (kind === 'publish') {
        const result = await publishFaqArticle(articleId, expectedVersion);
        // 公開後は必ず Snapshot を作り直す（アプリへ届くのは Snapshot のみ）。
        await rebuildFaqSnapshot();
        return result;
      }
      if (kind === 'archive') {
        const result = await archiveFaqArticle(articleId, expectedVersion);
        await rebuildFaqSnapshot();
        return result;
      }
      const iso = new Date(scheduledLocal).toISOString();
      return scheduleFaqArticle(articleId, iso, expectedVersion);
    },
    onSuccess: (result) => {
      setDialog(null);
      setConfirmText('');
      setErrorCode(null);
      setNotice(
        `状態を「${FAQ_STATUS_LABELS[result.status]}」に変更しました。`,
      );
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
      void article.refetch();
    },
    onError: (error) => {
      setDialog(null);
      setConfirmText('');
      setNotice(null);
      setErrorCode(toFaqErrorCode(error));
    },
  });

  function openDialog(kind: Exclude<DialogKind, null>) {
    setConfirmText('');
    setDialog(kind);
  }

  const confirmWord =
    dialog === 'publish'
      ? PUBLISH_WORD
      : dialog === 'schedule'
        ? SCHEDULE_WORD
        : ARCHIVE_WORD;

  const canRunDialog =
    confirmText.trim() === confirmWord &&
    (dialog !== 'schedule' || scheduledLocal.trim().length > 0);

  if (!isNew && article.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (!isNew && article.isError) {
    return (
      <section className="page">
        <header className="page-header">
          <h1>FAQ記事</h1>
        </header>
        <div className="card">
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(article.error))}（
            {toFaqErrorCode(article.error)}）
          </p>
          <Link to="/faq">FAQ管理へ戻る</Link>
        </div>
      </section>
    );
  }

  const currentStatus = article.data?.status;

  return (
    <section className="page">
      <header className="page-header">
        <h1>{isNew ? 'FAQ記事の新規作成' : 'FAQ記事の編集'}</h1>
        {currentStatus && (
          <span className={`badge badge-faq-${currentStatus}`}>
            {FAQ_STATUS_LABELS[currentStatus]}
          </span>
        )}
        <Link to="/faq">一覧へ戻る</Link>
        {!isNew && <Link to={`/faq/${articleId}/versions`}>履歴</Link>}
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
        {dirty && (
          <p className="alert alert-warn" role="status">
            未保存の変更があります。
          </p>
        )}
      </div>

      <div className="card">
        <h2>基本情報</h2>
        <div className="form-field">
          <label htmlFor="faq-title">
            タイトル（{draft.title.trim().length} / {MAX_TITLE_LENGTH}）
          </label>
          <input
            id="faq-title"
            value={draft.title}
            maxLength={MAX_TITLE_LENGTH}
            aria-invalid={errors.title !== undefined}
            onChange={(event) => update({ title: event.target.value })}
          />
          {errors.title && <p className="field-error">{errors.title}</p>}
        </div>

        <div className="form-field">
          <label htmlFor="faq-slug">slug（URL に使う識別子・変更は慎重に）</label>
          <input
            id="faq-slug"
            value={draft.slug}
            aria-invalid={errors.slug !== undefined}
            onChange={(event) =>
              update({ slug: event.target.value.trim().toLowerCase() })
            }
          />
          {errors.slug && <p className="field-error">{errors.slug}</p>}
        </div>

        <div className="form-field">
          <label htmlFor="faq-category">カテゴリ</label>
          <select
            id="faq-category"
            value={draft.categoryKey}
            aria-invalid={errors.categoryKey !== undefined}
            onChange={(event) => update({ categoryKey: event.target.value })}
          >
            <option value="">選択してください</option>
            {(categories.data ?? []).map((category) => (
              <option key={category.id} value={category.category_key}>
                {category.name}
              </option>
            ))}
          </select>
          {errors.categoryKey && (
            <p className="field-error">{errors.categoryKey}</p>
          )}
        </div>

        <div className="form-field">
          <label htmlFor="faq-summary">
            概要（{draft.summary.trim().length} / {MAX_SUMMARY_LENGTH}）
          </label>
          <input
            id="faq-summary"
            value={draft.summary}
            maxLength={MAX_SUMMARY_LENGTH}
            aria-invalid={errors.summary !== undefined}
            onChange={(event) => update({ summary: event.target.value })}
          />
          {errors.summary && <p className="field-error">{errors.summary}</p>}
        </div>
      </div>

      <div className="card">
        <h2>本文（Markdown）</h2>
        <p className="muted">
          使えるのは 見出し / 段落 / 箇条書き / 番号付きリスト / 太字 /
          インラインコード / 区切り線 だけです。
          HTML・画像・外部リンクは保存できません。
        </p>
        <div className="form-field form-field-wide">
          <label htmlFor="faq-body">
            本文（{draft.bodyMarkdown.length} / {MAX_BODY_LENGTH}）
          </label>
          <textarea
            id="faq-body"
            rows={16}
            value={draft.bodyMarkdown}
            aria-invalid={errors.bodyMarkdown !== undefined}
            onChange={(event) => update({ bodyMarkdown: event.target.value })}
          />
          {errors.bodyMarkdown && (
            <p className="field-error">{errors.bodyMarkdown}</p>
          )}
          {violations.length > 0 && errors.bodyMarkdown === undefined && (
            <p className="field-error">
              {violations.map((v) => MARKDOWN_VIOLATION_MESSAGES[v]).join(' ')}
            </p>
          )}
        </div>

        <h3>プレビュー</h3>
        <MarkdownPreview source={draft.bodyMarkdown} />
      </div>

      <div className="card">
        <h2>検索キーワード（最大{MAX_KEYWORDS}件）</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="faq-keyword-input">キーワードを追加</label>
            <input
              id="faq-keyword-input"
              value={keywordInput}
              maxLength={MAX_KEYWORD_LENGTH}
              onChange={(event) => setKeywordInput(event.target.value)}
              onKeyDown={(event) => {
                if (event.key !== 'Enter') return;
                event.preventDefault();
                const value = keywordInput.trim();
                if (value.length === 0) return;
                if (draft.searchKeywords.length >= MAX_KEYWORDS) return;
                if (draft.searchKeywords.includes(value)) return;
                update({ searchKeywords: [...draft.searchKeywords, value] });
                setKeywordInput('');
              }}
            />
          </div>
        </div>
        <ul className="chip-list">
          {draft.searchKeywords.map((keyword) => (
            <li key={keyword} className="chip">
              {keyword}{' '}
              <button
                type="button"
                className="chip-remove"
                aria-label={`${keyword} を削除`}
                onClick={() =>
                  update({
                    searchKeywords: draft.searchKeywords.filter(
                      (k) => k !== keyword,
                    ),
                  })
                }
              >
                ×
              </button>
            </li>
          ))}
        </ul>
      </div>

      <div className="card">
        <h2>表示条件</h2>
        <fieldset className="fieldset">
          <legend>対象OS</legend>
          {FAQ_PLATFORMS.map((value) => (
            <label key={value} className="checkbox-label">
              <input
                type="checkbox"
                checked={draft.platforms.includes(value)}
                onChange={() =>
                  update({
                    platforms: toggleArrayValue<FaqPlatform>(
                      draft.platforms,
                      value,
                      'all',
                    ),
                  })
                }
              />
              {FAQ_PLATFORM_LABELS[value]}
            </label>
          ))}
        </fieldset>

        <fieldset className="fieldset">
          <legend>対象プラン</legend>
          {FAQ_PLANS.map((value) => (
            <label key={value} className="checkbox-label">
              <input
                type="checkbox"
                checked={draft.plans.includes(value)}
                onChange={() =>
                  update({
                    plans: toggleArrayValue<FaqPlan>(draft.plans, value, 'all'),
                  })
                }
              />
              {FAQ_PLAN_LABELS[value]}
            </label>
          ))}
        </fieldset>

        <div className="filter-row">
          <div>
            <label htmlFor="faq-min-version">最小アプリバージョン</label>
            <input
              id="faq-min-version"
              value={draft.minAppVersion}
              placeholder="指定なし"
              aria-invalid={errors.minAppVersion !== undefined}
              onChange={(event) =>
                update({ minAppVersion: event.target.value.trim() })
              }
            />
            {errors.minAppVersion && (
              <p className="field-error">{errors.minAppVersion}</p>
            )}
          </div>
          <div>
            <label htmlFor="faq-max-version">最大アプリバージョン</label>
            <input
              id="faq-max-version"
              value={draft.maxAppVersion}
              placeholder="指定なし"
              aria-invalid={errors.maxAppVersion !== undefined}
              onChange={(event) =>
                update({ maxAppVersion: event.target.value.trim() })
              }
            />
            {errors.maxAppVersion && (
              <p className="field-error">{errors.maxAppVersion}</p>
            )}
          </div>
          <div>
            <label htmlFor="faq-sort">並び順</label>
            <input
              id="faq-sort"
              type="number"
              value={draft.sortOrder}
              onChange={(event) =>
                update({ sortOrder: Number(event.target.value) || 0 })
              }
            />
          </div>
        </div>
      </div>

      <div className="card">
        <h2>保存</h2>
        <div className="form-field">
          <label htmlFor="faq-change-note">
            変更メモ（{draft.changeNote.length} / {MAX_CHANGE_NOTE_LENGTH}・履歴に残る）
          </label>
          <input
            id="faq-change-note"
            value={draft.changeNote}
            maxLength={MAX_CHANGE_NOTE_LENGTH}
            aria-invalid={errors.changeNote !== undefined}
            onChange={(event) => update({ changeNote: event.target.value })}
          />
          {errors.changeNote && (
            <p className="field-error">{errors.changeNote}</p>
          )}
        </div>

        <PermissionGate
          permission="faq.write"
          fallback={
            <p className="muted">
              編集には faq.write 権限が必要です（閲覧のみ可能）。
            </p>
          }
        >
          <div className="button-row">
            <button
              type="button"
              className="btn btn-primary"
              disabled={save.isPending}
              onClick={() => {
                if (!validate()) return;
                save.mutate();
              }}
            >
              {save.isPending ? '保存中…' : '下書き保存'}
            </button>

            {!isNew && (
              <>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={dirty || statusChange.isPending}
                  onClick={() => openDialog('publish')}
                >
                  公開する
                </button>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={dirty || statusChange.isPending}
                  onClick={() => openDialog('schedule')}
                >
                  公開を予約する
                </button>
                <button
                  type="button"
                  className="btn btn-danger"
                  disabled={dirty || statusChange.isPending}
                  onClick={() => openDialog('archive')}
                >
                  非公開にする
                </button>
              </>
            )}
          </div>
          {!isNew && dirty && (
            <p className="muted">
              公開・予約・非公開の前に、下書き保存を完了してください。
            </p>
          )}
        </PermissionGate>
      </div>

      {dialog !== null && (
        <div className="dialog-backdrop" role="presentation">
          <div
            className="dialog"
            role="dialog"
            aria-modal="true"
            aria-labelledby="faq-dialog-title"
          >
            <h2 id="faq-dialog-title">
              {dialog === 'publish'
                ? '記事を公開します'
                : dialog === 'schedule'
                  ? '公開を予約します'
                  : '記事を非公開にします'}
            </h2>
            <dl className="kv">
              <div>
                <dt>タイトル</dt>
                <dd>{draft.title}</dd>
              </div>
              <div>
                <dt>slug</dt>
                <dd className="mono">{draft.slug}</dd>
              </div>
              <div>
                <dt>対象</dt>
                <dd>
                  {draft.platforms.map((p) => FAQ_PLATFORM_LABELS[p]).join(' / ')}
                  {' / '}
                  {draft.plans.map((p) => FAQ_PLAN_LABELS[p]).join(' / ')}
                </dd>
              </div>
            </dl>

            {dialog === 'schedule' && (
              <div className="form-field">
                <label htmlFor="faq-scheduled">
                  公開日時（{localTimeZoneName()}）
                </label>
                <input
                  id="faq-scheduled"
                  type="datetime-local"
                  min={bounds.min}
                  value={scheduledLocal}
                  onChange={(event) => setScheduledLocal(event.target.value)}
                />
              </div>
            )}

            {dialog === 'publish' && (
              <p className="alert alert-warn" role="alert">
                公開すると、アプリが取得する公開データ（Snapshot）を作り直します。
              </p>
            )}
            {dialog === 'archive' && (
              <p className="alert alert-warn" role="alert">
                記事は削除されません。公開データから外れ、アプリに表示されなくなります。
              </p>
            )}

            <div className="form-field">
              <label htmlFor="faq-confirm">
                実行するには「{confirmWord}」と入力してください
              </label>
              <input
                id="faq-confirm"
                value={confirmText}
                onChange={(event) => setConfirmText(event.target.value)}
              />
            </div>

            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setDialog(null)}
                disabled={statusChange.isPending}
              >
                キャンセル
              </button>
              <button
                type="button"
                className={dialog === 'archive' ? 'btn btn-danger' : 'btn btn-primary'}
                disabled={!canRunDialog || statusChange.isPending}
                onClick={() => statusChange.mutate(dialog)}
              >
                {statusChange.isPending ? '実行中…' : '実行する'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
