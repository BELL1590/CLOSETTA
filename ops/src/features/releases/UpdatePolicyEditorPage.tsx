import { useState } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import { Link, useNavigate } from 'react-router';

import {
  createUpdatePolicy,
  fetchReleases,
  releaseErrorMessage,
  toReleaseErrorCode,
  type ReleaseErrorCode,
} from './releaseApi';
import {
  CONTENT_VIOLATION_LABELS,
  RELEASE_PLATFORMS,
  RELEASE_PLATFORM_LABELS,
  REQUIRED_UPDATE_REQUIREMENTS,
  UPDATE_POLICY_MODES,
  UPDATE_POLICY_MODE_LABELS,
  ZERO_GRACE_REASONS,
  ZERO_GRACE_REASON_LABELS,
  findContentViolations,
  isValidBuildNumber,
  type ReleasePlatform,
  type UpdatePolicyMode,
  type ZeroGraceReason,
} from './releaseTypes';

const MAX_TITLE = 60;
const MAX_MESSAGE = 400;

/// 更新ポリシーの新規作成（実装指示書 §7 / §15）。
///
/// - **Store URL の入力欄を作らない。** アプリは Platform 固定設定から解決する
/// - 必須更新は minimum Build Number / 適用開始 / 猶予期限 / 対象 Release が必須
/// - 文面に HTML / 画像 / 外部 URL を入れさせない
/// - 作成しただけでは有効化されない（承認と有効化操作が別に必要）
export function UpdatePolicyEditorPage() {
  const navigate = useNavigate();

  const [platform, setPlatform] = useState<ReleasePlatform>('android');
  const [mode, setMode] = useState<UpdatePolicyMode>('recommended');
  const [title, setTitle] = useState('');
  const [message, setMessage] = useState('');
  const [minimumBuild, setMinimumBuild] = useState('');
  const [recommendedBuild, setRecommendedBuild] = useState('');
  const [targetReleaseId, setTargetReleaseId] = useState('');
  const [effectiveAt, setEffectiveAt] = useState('');
  const [expiresAt, setExpiresAt] = useState('');
  const [graceUntil, setGraceUntil] = useState('');
  const [zeroGraceReason, setZeroGraceReason] = useState('');
  const [errorCode, setErrorCode] = useState<ReleaseErrorCode | null>(null);

  // 対象 Release は「ストア承認済み／公開中」のものだけを選ばせる。
  const storeApproved = useQuery({
    queryKey: ['ops', 'releases', 'policy-targets', platform, 'store_approved'],
    queryFn: () =>
      fetchReleases({
        page: 0,
        pageSize: 50,
        platform,
        status: 'store_approved',
      }),
    retry: false,
  });
  const live = useQuery({
    queryKey: ['ops', 'releases', 'policy-targets', platform, 'live'],
    queryFn: () =>
      fetchReleases({ page: 0, pageSize: 50, platform, status: 'live' }),
    retry: false,
  });

  const targets = [
    ...(storeApproved.data?.rows ?? []),
    ...(live.data?.rows ?? []),
  ];

  const titleViolations = findContentViolations(title);
  const messageViolations = findContentViolations(message);
  const minBuildValue = Number(minimumBuild);
  const recBuildValue = Number(recommendedBuild);

  const requiredReady =
    mode !== 'required' ||
    (minimumBuild !== '' &&
      isValidBuildNumber(minBuildValue) &&
      targetReleaseId !== '' &&
      effectiveAt !== '' &&
      graceUntil !== '');

  const recommendedReady =
    mode !== 'recommended' ||
    (recommendedBuild !== '' && isValidBuildNumber(recBuildValue));

  const canSubmit =
    title.trim().length > 0 &&
    message.trim().length > 0 &&
    titleViolations.length === 0 &&
    messageViolations.length === 0 &&
    requiredReady &&
    recommendedReady;

  const mutation = useMutation({
    mutationFn: () =>
      createUpdatePolicy({
        platform,
        mode,
        title: title.trim().slice(0, MAX_TITLE),
        message: message.trim().slice(0, MAX_MESSAGE),
        minimumVersionName: null,
        minimumBuildNumber:
          minimumBuild === '' ? null : Number(minimumBuild),
        recommendedVersionName: null,
        recommendedBuildNumber:
          recommendedBuild === '' ? null : Number(recommendedBuild),
        targetReleaseId: targetReleaseId === '' ? null : targetReleaseId,
        effectiveAt:
          effectiveAt === '' ? null : new Date(effectiveAt).toISOString(),
        expiresAt: expiresAt === '' ? null : new Date(expiresAt).toISOString(),
        graceUntil:
          graceUntil === '' ? null : new Date(graceUntil).toISOString(),
        zeroGraceReasonCode:
          zeroGraceReason === '' ? null : (zeroGraceReason as ZeroGraceReason),
      }),
    onSuccess: (result) => {
      void navigate(`/releases/policies/${result.id}`);
    },
    onError: (error) => setErrorCode(toReleaseErrorCode(error)),
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>更新ポリシーを作成</h1>
        <Link className="btn btn-secondary btn-inline" to="/releases/policies">
          一覧へ戻る
        </Link>
      </header>

      <p className="hint">{REQUIRED_UPDATE_REQUIREMENTS}</p>
      <p className="hint">
        ストアの URL はアプリ側の固定設定から解決します。ここでは入力しません。
        文面に外部 URL・HTML・画像は入力できません。
      </p>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {releaseErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}

      <div className="card">
        <h2>対象</h2>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="upd-platform">プラットフォーム</label>
            <select
              id="upd-platform"
              value={platform}
              onChange={(e) => {
                setPlatform(e.target.value as ReleasePlatform);
                setTargetReleaseId('');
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
            <label htmlFor="upd-mode">種別</label>
            <select
              id="upd-mode"
              value={mode}
              onChange={(e) => setMode(e.target.value as UpdatePolicyMode)}
            >
              {UPDATE_POLICY_MODES.map((value) => (
                <option key={value} value={value}>
                  {UPDATE_POLICY_MODE_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
        </div>

        <div className="field">
          <label htmlFor="upd-target">
            対象 Release（ストア承認済み／公開中のみ）
          </label>
          <select
            id="upd-target"
            value={targetReleaseId}
            onChange={(e) => setTargetReleaseId(e.target.value)}
          >
            <option value="">選択してください</option>
            {targets.map((row) => (
              <option key={row.id} value={row.id}>
                {row.publicId} / v{row.versionName} ({row.buildNumber})
                {row.storeAvailableAt === null ? ' ※ストア未確認' : ''}
              </option>
            ))}
          </select>
          {mode === 'required' && targets.length === 0 && (
            <p className="alert alert-warn" role="alert">
              必須更新の対象にできる Release がありません。
              先にリリースをストア承認済み／公開中にし、ストア公開確認を
              記録してください。
            </p>
          )}
        </div>
      </div>

      <div className="card">
        <h2>Build Number</h2>
        <p className="hint">
          更新判定は **Build Number（整数）** で行います。
          バージョン文字列の辞書順比較はしません。
        </p>
        {mode === 'required' && (
          <div className="field">
            <label htmlFor="upd-min-build">最低 Build Number（必須）</label>
            <input
              id="upd-min-build"
              type="number"
              min={1}
              value={minimumBuild}
              onChange={(e) => setMinimumBuild(e.target.value)}
            />
          </div>
        )}
        {mode === 'recommended' && (
          <div className="field">
            <label htmlFor="upd-rec-build">推奨 Build Number（必須）</label>
            <input
              id="upd-rec-build"
              type="number"
              min={1}
              value={recommendedBuild}
              onChange={(e) => setRecommendedBuild(e.target.value)}
            />
          </div>
        )}
      </div>

      {mode === 'required' && (
        <div className="card">
          <h2>適用時期と猶予</h2>
          <p className="hint">
            猶予は原則 24 時間以上です。24 時間未満にする場合は固定理由を選び、
            オーナーの承認を受けてください。
          </p>
          <div className="field">
            <label htmlFor="upd-effective">適用開始日時（必須）</label>
            <input
              id="upd-effective"
              type="datetime-local"
              value={effectiveAt}
              onChange={(e) => setEffectiveAt(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="upd-grace">猶予期限（必須）</label>
            <input
              id="upd-grace"
              type="datetime-local"
              value={graceUntil}
              onChange={(e) => setGraceUntil(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="upd-expires">終了日時（任意）</label>
            <input
              id="upd-expires"
              type="datetime-local"
              value={expiresAt}
              onChange={(e) => setExpiresAt(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="upd-zero-grace">
              猶予を 24 時間未満にする理由（任意）
            </label>
            <select
              id="upd-zero-grace"
              value={zeroGraceReason}
              onChange={(e) => setZeroGraceReason(e.target.value)}
            >
              <option value="">設定しない（24 時間以上）</option>
              {ZERO_GRACE_REASONS.map((value) => (
                <option key={value} value={value}>
                  {ZERO_GRACE_REASON_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
        </div>
      )}

      <div className="card">
        <h2>利用者へ表示する文面</h2>
        <div className="field">
          <label htmlFor="upd-title">
            タイトル（{title.length} / {MAX_TITLE}）
          </label>
          <input
            id="upd-title"
            type="text"
            maxLength={MAX_TITLE}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
          />
          {titleViolations.map((violation) => (
            <p key={violation} className="alert alert-error" role="alert">
              {CONTENT_VIOLATION_LABELS[violation]}
            </p>
          ))}
        </div>
        <div className="field">
          <label htmlFor="upd-message">
            本文（{message.length} / {MAX_MESSAGE}）
          </label>
          <textarea
            id="upd-message"
            rows={4}
            maxLength={MAX_MESSAGE}
            value={message}
            onChange={(e) => setMessage(e.target.value)}
          />
          {messageViolations.map((violation) => (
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
        下書きとして作成する
      </button>
      <p className="hint">
        作成しただけでは利用者へ配信されません。
        ストア公開確認 → 承認依頼 → 別管理者の承認 → 有効化の順に進めてください。
      </p>
    </section>
  );
}
