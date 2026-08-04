import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  deleteFaqCategory,
  faqErrorMessage,
  fetchFaqCategories,
  saveFaqCategory,
  toFaqErrorCode,
  type FaqErrorCode,
} from './faqApi';
import { CATEGORY_KEY_PATTERN } from './faqTypes';
import type { FaqCategory } from './faqSchemas';

type EditState = {
  categoryId: string | null;
  categoryKey: string;
  name: string;
  description: string;
  sortOrder: number;
  isActive: boolean;
};

const EMPTY: EditState = {
  categoryId: null,
  categoryKey: '',
  name: '',
  description: '',
  sortOrder: 0,
  isActive: true,
};

/// カテゴリ管理（実装指示書 §8.8）。
/// category_key は作成後に変更できない。記事があるカテゴリは削除できない
/// （サーバー側でも 23503 で拒否される）。
export function FaqCategoriesPage() {
  const queryClient = useQueryClient();
  const [edit, setEdit] = useState<EditState>(EMPTY);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [errorCode, setErrorCode] = useState<FaqErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [deleteTarget, setDeleteTarget] = useState<FaqCategory | null>(null);

  const categories = useQuery({
    queryKey: ['ops', 'faq', 'categories'],
    queryFn: fetchFaqCategories,
    retry: false,
  });

  const save = useMutation({
    mutationFn: () =>
      saveFaqCategory({
        categoryId: edit.categoryId,
        categoryKey: edit.categoryKey,
        name: edit.name.trim(),
        description: edit.description.trim(),
        sortOrder: edit.sortOrder,
        isActive: edit.isActive,
      }),
    onSuccess: () => {
      setErrorCode(null);
      setNotice(edit.categoryId === null ? 'カテゴリを作成しました。' : 'カテゴリを更新しました。');
      setEdit(EMPTY);
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
    },
    onError: (error) => {
      setNotice(null);
      setErrorCode(toFaqErrorCode(error));
    },
  });

  const remove = useMutation({
    mutationFn: (categoryId: string) => deleteFaqCategory(categoryId),
    onSuccess: () => {
      setDeleteTarget(null);
      setErrorCode(null);
      setNotice('カテゴリを削除しました。');
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
    },
    onError: (error) => {
      setDeleteTarget(null);
      setNotice(null);
      setErrorCode(toFaqErrorCode(error));
    },
  });

  function validate(): boolean {
    const next: Record<string, string> = {};
    if (edit.categoryId === null && !CATEGORY_KEY_PATTERN.test(edit.categoryKey)) {
      next.categoryKey =
        'キーは半角英小文字・数字・ハイフン・アンダースコアで 2〜40 文字です。';
    }
    if (edit.name.trim().length === 0) next.name = '表示名を入力してください。';
    else if (edit.name.trim().length > 60) {
      next.name = '表示名は60文字以内で入力してください。';
    }
    if (edit.description.trim().length > 200) {
      next.description = '説明は200文字以内で入力してください。';
    }
    setErrors(next);
    return Object.keys(next).length === 0;
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>FAQカテゴリ</h1>
        <Link to="/faq">FAQ管理へ戻る</Link>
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
        <h2>カテゴリ一覧</h2>
        {categories.isPending && <p role="status">読み込み中…</p>}
        {categories.isError && (
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(categories.error))}（
            {toFaqErrorCode(categories.error)}）
          </p>
        )}
        {categories.isSuccess && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">並び順</th>
                  <th scope="col">キー</th>
                  <th scope="col">表示名</th>
                  <th scope="col">説明</th>
                  <th scope="col">表示</th>
                  <th scope="col"> </th>
                </tr>
              </thead>
              <tbody>
                {categories.data.map((category) => (
                  <tr key={category.id}>
                    <td>{category.sort_order}</td>
                    <td className="mono">{category.category_key}</td>
                    <td>{category.name}</td>
                    <td>{category.description ?? '-'}</td>
                    <td>
                      <span
                        className={
                          category.is_active
                            ? 'badge badge-faq-published'
                            : 'badge badge-faq-archived'
                        }
                      >
                        {category.is_active ? '表示中' : '非表示'}
                      </span>
                    </td>
                    <td>
                      <PermissionGate permission="faq.write">
                        <button
                          type="button"
                          className="btn btn-secondary btn-inline"
                          onClick={() => {
                            setEdit({
                              categoryId: category.id,
                              categoryKey: category.category_key,
                              name: category.name,
                              description: category.description ?? '',
                              sortOrder: category.sort_order,
                              isActive: category.is_active,
                            });
                            setErrors({});
                          }}
                        >
                          編集
                        </button>{' '}
                        <button
                          type="button"
                          className="btn btn-danger btn-inline"
                          onClick={() => setDeleteTarget(category)}
                        >
                          削除
                        </button>
                      </PermissionGate>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <PermissionGate
        permission="faq.write"
        fallback={
          <div className="card">
            <p className="muted">
              カテゴリの編集には faq.write 権限が必要です（閲覧のみ可能）。
            </p>
          </div>
        }
      >
        <div className="card">
          <h2>{edit.categoryId === null ? 'カテゴリを作成' : 'カテゴリを編集'}</h2>

          <div className="form-field">
            <label htmlFor="cat-key">
              キー（作成後は変更できません）
            </label>
            <input
              id="cat-key"
              value={edit.categoryKey}
              disabled={edit.categoryId !== null}
              aria-invalid={errors.categoryKey !== undefined}
              onChange={(event) =>
                setEdit((c) => ({
                  ...c,
                  categoryKey: event.target.value.trim().toLowerCase(),
                }))
              }
            />
            {errors.categoryKey && (
              <p className="field-error">{errors.categoryKey}</p>
            )}
          </div>

          <div className="form-field">
            <label htmlFor="cat-name">表示名</label>
            <input
              id="cat-name"
              value={edit.name}
              maxLength={60}
              aria-invalid={errors.name !== undefined}
              onChange={(event) =>
                setEdit((c) => ({ ...c, name: event.target.value }))
              }
            />
            {errors.name && <p className="field-error">{errors.name}</p>}
          </div>

          <div className="form-field">
            <label htmlFor="cat-desc">説明</label>
            <input
              id="cat-desc"
              value={edit.description}
              maxLength={200}
              aria-invalid={errors.description !== undefined}
              onChange={(event) =>
                setEdit((c) => ({ ...c, description: event.target.value }))
              }
            />
            {errors.description && (
              <p className="field-error">{errors.description}</p>
            )}
          </div>

          <div className="filter-row">
            <div>
              <label htmlFor="cat-sort">並び順</label>
              <input
                id="cat-sort"
                type="number"
                value={edit.sortOrder}
                onChange={(event) =>
                  setEdit((c) => ({
                    ...c,
                    sortOrder: Number(event.target.value) || 0,
                  }))
                }
              />
            </div>
            <div>
              <label className="checkbox-label" htmlFor="cat-active">
                <input
                  id="cat-active"
                  type="checkbox"
                  checked={edit.isActive}
                  onChange={(event) =>
                    setEdit((c) => ({ ...c, isActive: event.target.checked }))
                  }
                />
                アプリに表示する
              </label>
            </div>
          </div>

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
              {save.isPending ? '保存中…' : '保存'}
            </button>
            {edit.categoryId !== null && (
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => {
                  setEdit(EMPTY);
                  setErrors({});
                }}
              >
                新規作成に切り替え
              </button>
            )}
          </div>
        </div>
      </PermissionGate>

      {deleteTarget !== null && (
        <div className="dialog-backdrop" role="presentation">
          <div
            className="dialog"
            role="dialog"
            aria-modal="true"
            aria-labelledby="cat-delete-title"
          >
            <h2 id="cat-delete-title">カテゴリを削除します</h2>
            <p className="alert alert-warn" role="alert">
              「{deleteTarget.name}」を削除します。記事が 1 件でも残っている場合は
              削除できません（サーバー側で拒否されます）。
            </p>
            <div className="dialog-actions">
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setDeleteTarget(null)}
                disabled={remove.isPending}
              >
                キャンセル
              </button>
              <button
                type="button"
                className="btn btn-danger"
                onClick={() => remove.mutate(deleteTarget.id)}
                disabled={remove.isPending}
              >
                {remove.isPending ? '削除中…' : '削除する'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
