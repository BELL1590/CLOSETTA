import {
  MAX_BODY_LENGTH,
  MAX_SCHEDULE_DAYS_AHEAD,
  MAX_TITLE_LENGTH,
  type BroadcastDraft,
} from './notificationTypes';
import type { BroadcastInput } from './notificationSchemas';

/// 新規配信フォームの状態管理ヘルパー。
///
/// 「内容・対象・日時を変更したら dryRun とテスト送信の完了状態をリセットする」
/// （実装指示書 §9.6）を Hash 比較で実現する。

/// 下書きの内容を一意に表す文字列。内容が 1 文字でも変われば変化する。
export function draftHash(draft: BroadcastDraft): string {
  return JSON.stringify({
    title: draft.title.trim(),
    body: draft.body.trim(),
    deepLink: draft.deepLink,
    plan: draft.audience.plan,
    platform: draft.audience.platform,
    appVersion: draft.audience.appVersion,
    scheduledForLocal: draft.scheduledForLocal.trim(),
  });
}

export type ScheduleParse =
  | { ok: true; iso: string | null; isScheduled: boolean }
  | { ok: false; reason: 'invalid' | 'past' | 'too_far' };

/// `datetime-local`（管理者のローカル時刻）を UTC の ISO 8601 へ換算する。
/// 空なら「今すぐ」＝ null。UTC 換算は内部だけで行い、画面はローカル時刻で扱う。
export function parseScheduledFor(
  local: string,
  now: Date = new Date(),
): ScheduleParse {
  const trimmed = local.trim();
  if (trimmed.length === 0) return { ok: true, iso: null, isScheduled: false };

  const at = new Date(trimmed);
  const time = at.getTime();
  if (!Number.isFinite(time)) return { ok: false, reason: 'invalid' };
  // 入力粒度が分のため、1 分の余裕を持って「過去」を判定する。
  if (time < now.getTime() - 60_000) return { ok: false, reason: 'past' };
  const maxAhead =
    now.getTime() + MAX_SCHEDULE_DAYS_AHEAD * 24 * 60 * 60 * 1000;
  if (time > maxAhead) return { ok: false, reason: 'too_far' };
  return { ok: true, iso: at.toISOString(), isScheduled: true };
}

export type DraftValidation =
  | { ok: true; input: BroadcastInput; isScheduled: boolean }
  | { ok: false; errors: Record<string, string> };

/// 送信前のクライアント一次検証（最終判定は Edge Function）。
export function validateDraft(
  draft: BroadcastDraft,
  now: Date = new Date(),
): DraftValidation {
  const errors: Record<string, string> = {};
  const title = draft.title.trim();
  const body = draft.body.trim();

  if (title.length === 0) errors.title = 'タイトルを入力してください。';
  else if (title.length > MAX_TITLE_LENGTH) {
    errors.title = `タイトルは${MAX_TITLE_LENGTH}文字以内で入力してください。`;
  }

  if (body.length === 0) errors.body = '本文を入力してください。';
  else if (body.length > MAX_BODY_LENGTH) {
    errors.body = `本文は${MAX_BODY_LENGTH}文字以内で入力してください。`;
  }

  const appVersion = draft.audience.appVersion;
  if (appVersion !== null && !/^[0-9A-Za-z._+-]{1,20}$/.test(appVersion)) {
    errors.appVersion = 'アプリバージョンの形式が正しくありません。';
  }

  const schedule = parseScheduledFor(draft.scheduledForLocal, now);
  if (!schedule.ok) {
    errors.scheduledFor =
      schedule.reason === 'past'
        ? '過去の日時は指定できません。'
        : schedule.reason === 'too_far'
          ? `配信日時は${MAX_SCHEDULE_DAYS_AHEAD}日以内で指定してください。`
          : '配信日時の形式が正しくありません。';
  }

  if (Object.keys(errors).length > 0 || !schedule.ok) {
    return { ok: false, errors };
  }

  return {
    ok: true,
    isScheduled: schedule.isScheduled,
    input: {
      title,
      body,
      deepLink: draft.deepLink,
      audience: draft.audience,
      scheduledFor: schedule.iso,
    },
  };
}

/// 予約日時の表示（管理者のローカル時刻 + タイムゾーン名）。
export function formatLocalDateTime(iso: string | null): string {
  if (iso === null || iso.length === 0) return '-';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '-';
  return date.toLocaleString('ja-JP', { hour12: false });
}

/// 管理者ブラウザのタイムゾーン名（表示用）。
export function localTimeZoneName(): string {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'ローカル時刻';
  } catch {
    return 'ローカル時刻';
  }
}

/// `datetime-local` の最小値（現在時刻）と最大値（90日後）。
export function scheduleBounds(now: Date = new Date()): {
  min: string;
  max: string;
} {
  const toLocalInput = (date: Date): string => {
    const pad = (n: number) => String(n).padStart(2, '0');
    return (
      `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}` +
      `T${pad(date.getHours())}:${pad(date.getMinutes())}`
    );
  };
  const max = new Date(
    now.getTime() + MAX_SCHEDULE_DAYS_AHEAD * 24 * 60 * 60 * 1000,
  );
  return { min: toLocalInput(now), max: toLocalInput(max) };
}
