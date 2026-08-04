import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  fetchTicketMacros,
  saveTicketMacro,
  ticketErrorMessage,
  toTicketErrorCode,
  type TicketErrorCode,
} from './ticketApi';
import {
  MAX_MACRO_BODY_LENGTH,
  TICKET_CATEGORIES,
  TICKET_CATEGORY_LABELS,
} from './ticketTypes';
import { formatLocalDateTime } from '../notifications/draftState';

type EditState = {
  macroId: string | null;
  name: string;
  category: string;
  subjectTemplate: string;
  bodyTemplate: string;
  isActive: boolean;
};

const EMPTY: EditState = {
  macroId: null,
  name: '',
  category: '',
  subjectTemplate: '',
  bodyTemplate: '',
  isActive: true,
};

/// 定型文（Macro）の管理（実装指示書 §12.9）。
///
/// 差し込みは固定キー（{{public_id}} / {{app_name}}）のみ。
/// 氏名・メール・User ID を自動で挿入しない。
export function TicketMacrosPage() {
  const queryClient = useQueryClient();
  const [edit, setEdit] = useState<EditState>(EMPTY);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [errorCode, setErrorCode] = useState<TicketErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const macros = useQuery({
    queryKey: ['ops', 'tickets', 'macros'],
    queryFn: fetchTicketMacros,
    retry: false,
  });

  const save = useMutation({
    mutationFn: () =>
      saveTicketMacro({
        macroId: edit.macroId,
        name: edit.name.trim(),
        category: edit.category,
        subjectTemplate: edit.subjectTemplate.trim(),
        bodyTemplate: edit.bodyTemplate,
        isActive: edit.isActive,
      }),
    onSuccess: () => {
      setErrorCode(null);
      setNotice(
        edit.macroId === null ? '定型文を作成しました。' : '定型文を更新しました。',
      );
      setEdit(EMPTY);
      void queryClient.invalidateQueries({ queryKey: ['ops', 'tickets'] });
    },
    onError: (error) => {
      setNotice(null);
      setErrorCode(toTicketErrorCode(error));
    },
  });

  function validate(): boolean {
    const next: Record<string, string> = {};
    if (edit.name.trim().length === 0) next.name = '名前を入力してください。';
    else if (edit.name.trim().length > 60) {
      next.name = '名前は60文字以内で入力してください。';
    }
    if (edit.bodyTemplate.trim().length === 0) {
      next.bodyTemplate = '本文を入力してください。';
    } else if (edit.bodyTemplate.length > MAX_MACRO_BODY_LENGTH) {
      next.bodyTemplate = `本文は${MAX_MACRO_BODY_LENGTH}文字以内で入力してください。`;
    }
    setErrors(next);
    return Object.keys(next).length === 0;
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>問い合わせ定型文</h1>
        <Link to="/tickets">問い合わせ一覧へ戻る</Link>
      </header>

      <div aria-live="polite">
        {errorCode !== null && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(errorCode)}（{errorCode}）
          </p>
        )}
        {notice !== null && (
          <p className="alert alert-warn" role="status">
            {notice}
          </p>
        )}
      </div>

      <div className="card">
        <h2>一覧</h2>
        {macros.isPending && <p role="status">読み込み中…</p>}
        {macros.isError && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(toTicketErrorCode(macros.error))}（
            {toTicketErrorCode(macros.error)}）
          </p>
        )}
        {macros.isSuccess && macros.data.length === 0 && (
          <p role="status">定型文はまだありません。</p>
        )}
        {macros.isSuccess && macros.data.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">名前</th>
                  <th scope="col">カテゴリ</th>
                  <th scope="col">状態</th>
                  <th scope="col">更新日時</th>
                  <th scope="col"> </th>
                </tr>
              </thead>
              <tbody>
                {macros.data.map((macro) => (
                  <tr key={macro.id}>
                    <td>{macro.name}</td>
                    <td>
                      {macro.category === null
                        ? '共通'
                        : (TICKET_CATEGORY_LABELS[
                            macro.category as keyof typeof TICKET_CATEGORY_LABELS
                          ] ?? macro.category)}
                    </td>
                    <td>
                      <span
                        className={
                          macro.is_active
                            ? 'badge badge-tk-open'
                            : 'badge badge-tk-closed'
                        }
                      >
                        {macro.is_active ? '有効' : '無効'}
                      </span>
                    </td>
                    <td>{formatLocalDateTime(macro.updated_at)}</td>
                    <td>
                      <PermissionGate permission="ticket.macro.manage">
                        <button
                          type="button"
                          className="btn btn-secondary btn-inline"
                          onClick={() => {
                            setEdit({
                              macroId: macro.id,
                              name: macro.name,
                              category: macro.category ?? '',
                              subjectTemplate: macro.subject_template ?? '',
                              bodyTemplate: macro.body_template,
                              isActive: macro.is_active,
                            });
                            setErrors({});
                          }}
                        >
                          編集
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
        permission="ticket.macro.manage"
        fallback={
          <div className="card">
            <p className="muted">
              定型文の作成・編集には ticket.macro.manage 権限が必要です
              （閲覧と利用は ticket.reply で可能）。
            </p>
          </div>
        }
      >
        <div className="card">
          <h2>{edit.macroId === null ? '定型文を作成' : '定型文を編集'}</h2>

          <div className="form-field">
            <label htmlFor="mc-name">名前</label>
            <input
              id="mc-name"
              value={edit.name}
              maxLength={60}
              aria-invalid={errors.name !== undefined}
              onChange={(e) => setEdit((c) => ({ ...c, name: e.target.value }))}
            />
            {errors.name && <p className="field-error">{errors.name}</p>}
          </div>

          <div className="form-field">
            <label htmlFor="mc-category">カテゴリ（任意）</label>
            <select
              id="mc-category"
              value={edit.category}
              onChange={(e) =>
                setEdit((c) => ({ ...c, category: e.target.value }))
              }
            >
              <option value="">共通</option>
              {TICKET_CATEGORIES.map((v) => (
                <option key={v} value={v}>
                  {TICKET_CATEGORY_LABELS[v]}
                </option>
              ))}
            </select>
          </div>

          <div className="form-field form-field-wide">
            <label htmlFor="mc-body">
              本文（{edit.bodyTemplate.length} / {MAX_MACRO_BODY_LENGTH}）
            </label>
            <textarea
              id="mc-body"
              rows={8}
              maxLength={MAX_MACRO_BODY_LENGTH}
              value={edit.bodyTemplate}
              aria-invalid={errors.bodyTemplate !== undefined}
              onChange={(e) =>
                setEdit((c) => ({ ...c, bodyTemplate: e.target.value }))
              }
            />
            {errors.bodyTemplate && (
              <p className="field-error">{errors.bodyTemplate}</p>
            )}
            <p className="muted">
              差し込みは <code>{'{{public_id}}'}</code> と{' '}
              <code>{'{{app_name}}'}</code> のみです。
              氏名・メール・User ID は自動で挿入されません。
            </p>
          </div>

          <label className="checkbox-label" htmlFor="mc-active">
            <input
              id="mc-active"
              type="checkbox"
              checked={edit.isActive}
              onChange={(e) =>
                setEdit((c) => ({ ...c, isActive: e.target.checked }))
              }
            />
            有効にする
          </label>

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
            {edit.macroId !== null && (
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
    </section>
  );
}
