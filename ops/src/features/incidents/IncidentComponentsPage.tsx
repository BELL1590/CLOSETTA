import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  fetchServiceComponents,
  incidentErrorMessage,
  saveServiceComponent,
  toIncidentErrorCode,
  type IncidentErrorCode,
} from './incidentApi';
import {
  COMPONENT_IMPACT_LABELS,
  CONTENT_VIOLATION_LABELS,
  findContentViolations,
} from './incidentTypes';

/// 構成要素の管理（実装指示書 §11.8）。
///
/// - Key は新規作成時のみ指定でき、あとから変更できない
/// - 進行中の障害で使われている構成要素は無効化できない（DB 側でも拒否）
export function IncidentComponentsPage() {
  const queryClient = useQueryClient();
  const [errorCode, setErrorCode] = useState<IncidentErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [newKey, setNewKey] = useState('');
  const [newName, setNewName] = useState('');
  const [newDescription, setNewDescription] = useState('');
  const [newSortOrder, setNewSortOrder] = useState('0');

  const components = useQuery({
    queryKey: ['ops', 'incidents', 'components'],
    queryFn: fetchServiceComponents,
    retry: false,
  });

  const save = useMutation({
    mutationFn: saveServiceComponent,
    onSuccess: () => {
      setErrorCode(null);
      setNotice('構成要素を保存しました。');
      void queryClient.invalidateQueries({ queryKey: ['ops', 'incidents'] });
    },
    onError: (error) => {
      setNotice(null);
      setErrorCode(toIncidentErrorCode(error));
    },
  });

  const keyValid = /^[a-z][a-z0-9_]{1,39}$/.test(newKey);
  const nameViolations = findContentViolations(newName);
  const descriptionViolations = findContentViolations(newDescription);

  return (
    <section className="page">
      <header className="page-header">
        <h1>構成要素</h1>
        <Link className="btn btn-secondary btn-inline" to="/incidents">
          障害一覧へ戻る
        </Link>
      </header>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {incidentErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}
      {notice !== null && (
        <p className="alert alert-info" role="status">
          {notice}
        </p>
      )}

      <div className="card">
        <h2>一覧</h2>
        <p className="hint">
          内部 Key は利用者の画面には表示しません（表示名だけを出します）。
          Key はあとから変更できません。
        </p>
        {components.isPending && <p role="status">読み込み中…</p>}
        {components.isError && (
          <p className="alert alert-error" role="alert">
            {incidentErrorMessage(toIncidentErrorCode(components.error))}（
            {toIncidentErrorCode(components.error)}）
          </p>
        )}
        {components.isSuccess && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">内部Key</th>
                  <th scope="col">表示名</th>
                  <th scope="col">説明</th>
                  <th scope="col">並び順</th>
                  <th scope="col">現在の状態</th>
                  <th scope="col">使用数</th>
                  <th scope="col">有効</th>
                  <th scope="col">操作</th>
                </tr>
              </thead>
              <tbody>
                {components.data.map((component) => (
                  <tr key={component.id}>
                    <td className="mono">{component.componentKey}</td>
                    <td>{component.name}</td>
                    <td>{component.description ?? '-'}</td>
                    <td>{component.sortOrder}</td>
                    <td>{COMPONENT_IMPACT_LABELS[component.impact]}</td>
                    <td>{component.usageCount}</td>
                    <td>{component.isActive ? '有効' : '無効'}</td>
                    <td>
                      <PermissionGate permission="incident.write">
                        <button
                          type="button"
                          className="btn btn-secondary btn-inline"
                          disabled={save.isPending}
                          onClick={() =>
                            save.mutate({
                              componentId: component.id,
                              componentKey: null,
                              name: component.name,
                              description: component.description,
                              sortOrder: component.sortOrder,
                              isActive: !component.isActive,
                            })
                          }
                        >
                          {component.isActive ? '無効にする' : '有効にする'}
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

      <PermissionGate permission="incident.write">
        <div className="card">
          <h2>新規追加</h2>
          <div className="filter-grid">
            <div className="field">
              <label htmlFor="comp-key">内部Key（変更不可）</label>
              <input
                id="comp-key"
                type="text"
                value={newKey}
                onChange={(e) => setNewKey(e.target.value)}
                placeholder="share_card"
              />
              {newKey.length > 0 && !keyValid && (
                <p className="alert alert-error" role="alert">
                  英小文字・数字・アンダースコアで 2〜40 文字にしてください。
                </p>
              )}
            </div>
            <div className="field">
              <label htmlFor="comp-name">表示名</label>
              <input
                id="comp-name"
                type="text"
                value={newName}
                maxLength={40}
                onChange={(e) => setNewName(e.target.value)}
              />
              {nameViolations.map((violation) => (
                <p key={violation} className="alert alert-error" role="alert">
                  {CONTENT_VIOLATION_LABELS[violation]}
                </p>
              ))}
            </div>
            <div className="field">
              <label htmlFor="comp-description">説明</label>
              <input
                id="comp-description"
                type="text"
                value={newDescription}
                maxLength={200}
                onChange={(e) => setNewDescription(e.target.value)}
              />
              {descriptionViolations.map((violation) => (
                <p key={violation} className="alert alert-error" role="alert">
                  {CONTENT_VIOLATION_LABELS[violation]}
                </p>
              ))}
            </div>
            <div className="field">
              <label htmlFor="comp-sort">並び順</label>
              <input
                id="comp-sort"
                type="number"
                value={newSortOrder}
                onChange={(e) => setNewSortOrder(e.target.value)}
              />
            </div>
          </div>
          <button
            type="button"
            className="btn btn-primary"
            disabled={
              !keyValid ||
              newName.trim().length === 0 ||
              nameViolations.length > 0 ||
              descriptionViolations.length > 0 ||
              save.isPending
            }
            onClick={() => {
              save.mutate({
                componentId: null,
                componentKey: newKey,
                name: newName.trim(),
                description:
                  newDescription.trim().length > 0
                    ? newDescription.trim()
                    : null,
                sortOrder: Number(newSortOrder) || 0,
                isActive: true,
              });
              setNewKey('');
              setNewName('');
              setNewDescription('');
            }}
          >
            追加
          </button>
        </div>
      </PermissionGate>
    </section>
  );
}
