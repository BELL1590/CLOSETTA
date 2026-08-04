import { createContext, useContext } from 'react';

import type { AdminContext } from '../../types/admin';
import type { OpsErrorCode } from '../../lib/errors';

export type AdminSessionState =
  /// 判定中。この間は画面を出さない（一瞬でも Dashboard を見せない）。
  | { status: 'loading' }
  /// Supabase Auth 未ログイン。
  | { status: 'signed_out' }
  /// ログイン済みだが管理者ではない / 無効化されている。
  | { status: 'forbidden' }
  /// 管理者。AAL1 の場合は context.mfaRequired が true で permissions は空。
  | { status: 'admin'; context: AdminContext }
  /// 接続設定不足・通信失敗など。
  | { status: 'error'; code: OpsErrorCode };

export type AdminSession = {
  state: AdminSessionState;
  /// 管理者コンテキストを取り直す（MFA 昇格後などに呼ぶ）。
  refresh: () => Promise<void>;
  /// ログアウト。Supabase セッション破棄 + 全キャッシュ破棄。
  signOut: () => Promise<void>;
  /// セッション開始時刻（ISO）。表示専用。
  sessionStartedAt: string | null;
  /// コンテキストを最後に取得した時刻（ISO）。表示専用。
  lastRefreshedAt: string | null;
};

export const AdminSessionContext = createContext<AdminSession | null>(null);

export function useAdminSession(): AdminSession {
  const value = useContext(AdminSessionContext);
  if (value === null) {
    throw new Error('useAdminSession must be used within AdminSessionProvider');
  }
  return value;
}

/// 状態から現在の管理者コンテキストを取り出す（無ければ null）。
export function contextOf(state: AdminSessionState): AdminContext | null {
  return state.status === 'admin' ? state.context : null;
}
