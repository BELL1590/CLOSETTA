import { useState } from 'react';
import { useMutation } from '@tanstack/react-query';
import { Link, useNavigate } from 'react-router';

import {
  createRelease,
  releaseErrorMessage,
  toReleaseErrorCode,
  type ReleaseErrorCode,
} from './releaseApi';
import {
  CONTENT_VIOLATION_LABELS,
  EVIDENCE_DISCLAIMER,
  NO_AUTOMATION_NOTICE,
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_CHANNEL_LABELS,
  RELEASE_PLATFORMS,
  RELEASE_PLATFORM_LABELS,
  channelsFor,
  findContentViolations,
  isValidBuildNumber,
  isValidCommitSha,
  isValidVersionName,
  type ReleaseChannel,
  type ReleasePlatform,
} from './releaseTypes';

const MAX_TITLE = 120;
const MAX_SUMMARY = 2000;
const MAX_NOTES = 2000;

/// リリースの新規作成（実装指示書 §15）。
///
/// - **Secret / 証明書 / Private Key / Provisioning Profile /
///   Store Credential / 任意 URL の入力欄を作らない**
/// - Version Name は SemVer 互換、Build Number は 1 以上の整数
/// - 公開 Release Notes に HTML / 画像 / 外部 URL を入れさせない
/// - 作成しただけではストアへ何も送られない
export function ReleaseEditorPage() {
  const navigate = useNavigate();

  const [platform, setPlatform] = useState<ReleasePlatform>('android');
  const [channel, setChannel] = useState<ReleaseChannel>('internal');
  const [versionName, setVersionName] = useState('');
  const [buildNumber, setBuildNumber] = useState('');
  const [releaseTitle, setReleaseTitle] = useState('');
  const [internalSummary, setInternalSummary] = useState('');
  const [publicNotes, setPublicNotes] = useState('');
  const [commitSha, setCommitSha] = useState('');
  const [branch, setBranch] = useState('');
  const [buildProvider, setBuildProvider] = useState('');
  const [plannedAt, setPlannedAt] = useState('');
  const [errorCode, setErrorCode] = useState<ReleaseErrorCode | null>(null);

  const notesViolations = findContentViolations(publicNotes);
  const versionValid = versionName === '' || isValidVersionName(versionName);
  const buildValue = Number(buildNumber);
  const buildValid = buildNumber !== '' && isValidBuildNumber(buildValue);
  const shaValid = commitSha === '' || isValidCommitSha(commitSha);

  const canSubmit =
    releaseTitle.trim().length > 0 &&
    versionName.trim().length > 0 &&
    versionValid &&
    buildValid &&
    shaValid &&
    notesViolations.length === 0;

  const mutation = useMutation({
    mutationFn: () =>
      createRelease({
        platform,
        versionName: versionName.trim(),
        buildNumber: buildValue,
        channel,
        releaseTitle: releaseTitle.trim().slice(0, MAX_TITLE),
        internalSummary:
          internalSummary.trim() === ''
            ? null
            : internalSummary.trim().slice(0, MAX_SUMMARY),
        publicReleaseNotes:
          publicNotes.trim() === ''
            ? null
            : publicNotes.trim().slice(0, MAX_NOTES),
        sourceCommitSha:
          commitSha.trim() === '' ? null : commitSha.trim().toLowerCase(),
        sourceBranch: branch.trim() === '' ? null : branch.trim(),
        buildProvider: buildProvider === '' ? null : buildProvider,
        plannedAt: plannedAt === '' ? null : new Date(plannedAt).toISOString(),
      }),
    onSuccess: (result) => {
      void navigate(`/releases/${result.id}`);
    },
    onError: (error) => setErrorCode(toReleaseErrorCode(error)),
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>リリースを作成</h1>
        <Link className="btn btn-secondary btn-inline" to="/releases">
          一覧へ戻る
        </Link>
      </header>

      <p className="hint">{OPS_NOT_STORE_DISCLAIMER}</p>
      <p className="hint">{NO_AUTOMATION_NOTICE}</p>
      <p className="hint">{EVIDENCE_DISCLAIMER}</p>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {releaseErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}

      <div className="card">
        <h2>基本情報</h2>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="rel-new-platform">プラットフォーム</label>
            <select
              id="rel-new-platform"
              value={platform}
              onChange={(e) => {
                const next = e.target.value as ReleasePlatform;
                setPlatform(next);
                // Platform を変えたら選べないチャネルを外す。
                const allowed = channelsFor(next);
                if (!allowed.includes(channel)) {
                  setChannel(allowed[0] ?? 'internal');
                }
              }}
            >
              {RELEASE_PLATFORMS.map((value) => (
                <option key={value} value={value}>
                  {RELEASE_PLATFORM_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="rel-new-channel">チャネル</label>
            <select
              id="rel-new-channel"
              value={channel}
              onChange={(e) => setChannel(e.target.value as ReleaseChannel)}
            >
              {channelsFor(platform).map((value) => (
                <option key={value} value={value}>
                  {RELEASE_CHANNEL_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
        </div>

        <div className="field">
          <label htmlFor="rel-new-version">Version Name（SemVer）</label>
          <input
            id="rel-new-version"
            type="text"
            value={versionName}
            placeholder="1.0.0"
            onChange={(e) => setVersionName(e.target.value)}
          />
          {!versionValid && (
            <p className="alert alert-error" role="alert">
              SemVer 形式（例: 1.0.0）で入力してください。
            </p>
          )}
        </div>

        <div className="field">
          <label htmlFor="rel-new-build">Build Number（1 以上の整数）</label>
          <input
            id="rel-new-build"
            type="number"
            min={1}
            value={buildNumber}
            onChange={(e) => setBuildNumber(e.target.value)}
          />
          {buildNumber !== '' && !buildValid && (
            <p className="alert alert-error" role="alert">
              Build Number は 1 以上の整数で入力してください。
              更新判定はこの数値で行います（バージョン文字列では比較しません）。
            </p>
          )}
        </div>

        <div className="field">
          <label htmlFor="rel-new-title">
            タイトル（{releaseTitle.length} / {MAX_TITLE}）
          </label>
          <input
            id="rel-new-title"
            type="text"
            maxLength={MAX_TITLE}
            value={releaseTitle}
            onChange={(e) => setReleaseTitle(e.target.value)}
          />
        </div>

        <div className="field">
          <label htmlFor="rel-new-planned">公開予定日時（任意）</label>
          <input
            id="rel-new-planned"
            type="datetime-local"
            value={plannedAt}
            onChange={(e) => setPlannedAt(e.target.value)}
          />
        </div>
      </div>

      <div className="card">
        <h2>ソース情報</h2>
        <p className="hint">
          Commit SHA は 7〜40 桁の hex のみです。URL・ログ全文は入力できません。
        </p>
        <div className="field">
          <label htmlFor="rel-new-sha">Commit SHA（任意）</label>
          <input
            id="rel-new-sha"
            type="text"
            value={commitSha}
            placeholder="0a3c2e0"
            onChange={(e) => setCommitSha(e.target.value)}
          />
          {!shaValid && (
            <p className="alert alert-error" role="alert">
              Commit SHA は 7〜40 桁の hex で入力してください。
            </p>
          )}
        </div>
        <div className="field">
          <label htmlFor="rel-new-branch">ブランチ（任意）</label>
          <input
            id="rel-new-branch"
            type="text"
            value={branch}
            onChange={(e) => setBranch(e.target.value)}
          />
        </div>
        <div className="field">
          <label htmlFor="rel-new-provider">ビルド元（任意）</label>
          <select
            id="rel-new-provider"
            value={buildProvider}
            onChange={(e) => setBuildProvider(e.target.value)}
          >
            <option value="">未設定</option>
            <option value="codemagic">Codemagic</option>
            <option value="local">ローカル</option>
            <option value="xcode_cloud">Xcode Cloud</option>
            <option value="github_actions">GitHub Actions</option>
            <option value="other">その他</option>
          </select>
        </div>
      </div>

      <div className="card">
        <h2>説明</h2>
        <div className="field">
          <label htmlFor="rel-new-internal">
            社内向けメモ（{internalSummary.length} / {MAX_SUMMARY}）
          </label>
          <textarea
            id="rel-new-internal"
            rows={4}
            maxLength={MAX_SUMMARY}
            value={internalSummary}
            onChange={(e) => setInternalSummary(e.target.value)}
          />
          <p className="hint">
            社内向けメモは利用者へ公開されません。
            Secret・証明書・認証情報は書かないでください。
          </p>
        </div>
        <div className="field">
          <label htmlFor="rel-new-notes">
            公開 Release Notes（{publicNotes.length} / {MAX_NOTES}）
          </label>
          <textarea
            id="rel-new-notes"
            rows={6}
            maxLength={MAX_NOTES}
            value={publicNotes}
            onChange={(e) => setPublicNotes(e.target.value)}
          />
          {notesViolations.map((violation) => (
            <p key={violation} className="alert alert-error" role="alert">
              {CONTENT_VIOLATION_LABELS[violation]}
            </p>
          ))}
        </div>
      </div>

      <button
        type="button"
        className="btn btn-primary"
        disabled={!canSubmit || mutation.isPending}
        onClick={() => {
          setErrorCode(null);
          mutation.mutate();
        }}
      >
        リリースを作成する
      </button>
    </section>
  );
}
