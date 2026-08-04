import { useState, type FormEvent } from 'react';
import { Navigate } from 'react-router';

import { getSupabase } from '../../lib/supabase';
import { opsErrorMessage, toOpsErrorCode, type OpsErrorCode } from '../../lib/errors';
import { appEnvLabel, isSupabaseConfigured } from '../../lib/env';
import { useAdminSession } from './adminSession';

/// 管理者ログイン。
///
/// - 本番では、この画面に到達する前段に Cloudflare Access がある
///   （docs/ops/CLOUDFLARE_ACCESS_SETUP.md）。
/// - ここで管理者判定はしない。判定は get_current_admin_context()（サーバー）。
/// - エラーは固定文言 + コードのみ。例外本文・メールを画面へ出さない。
export function LoginPage() {
  const { state, refresh } = useAdminSession();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [errorCode, setErrorCode] = useState<OpsErrorCode | null>(null);

  if (state.status === 'admin') return <Navigate to="/dashboard" replace />;
  if (state.status === 'forbidden') return <Navigate to="/unauthorized" replace />;

  const configured = isSupabaseConfigured();

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (submitting) return;
    setErrorCode(null);

    const supabase = getSupabase();
    if (supabase === null) {
      setErrorCode('OPS_NOT_CONFIGURED');
      return;
    }

    setSubmitting(true);
    try {
      const { error } = await supabase.auth.signInWithPassword({
        email: email.trim(),
        password,
      });
      if (error) {
        // 「メールが存在しない」と「パスワードが違う」を区別しない。
        setErrorCode('OPS_AUTH_FAILED');
        return;
      }
      setPassword('');
      await refresh();
    } catch (error) {
      setErrorCode(toOpsErrorCode(error));
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <main className="auth-shell">
      <section className="auth-card">
        <p className="auth-eyebrow">CLOSETTA Ops</p>
        <h1>管理者ログイン</h1>
        <p className="auth-note">
          運用者専用の管理画面です。ログイン後に二要素認証（TOTP）が必要です。
        </p>

        {!configured && (
          <p className="alert alert-warn" role="status">
            {opsErrorMessage('OPS_NOT_CONFIGURED')}（OPS_NOT_CONFIGURED）
          </p>
        )}

        <form onSubmit={handleSubmit} noValidate>
          <label htmlFor="ops-email">メールアドレス</label>
          <input
            id="ops-email"
            type="email"
            autoComplete="username"
            value={email}
            onChange={(event) => setEmail(event.target.value)}
            required
          />

          <label htmlFor="ops-password">パスワード</label>
          <input
            id="ops-password"
            type="password"
            autoComplete="current-password"
            value={password}
            onChange={(event) => setPassword(event.target.value)}
            required
          />

          {errorCode !== null && (
            <p className="alert alert-error" role="alert">
              {opsErrorMessage(errorCode)}（{errorCode}）
            </p>
          )}

          <button type="submit" className="btn btn-primary" disabled={submitting}>
            {submitting ? 'ログイン中…' : 'ログイン'}
          </button>
        </form>

        <p className="auth-footer">環境: {appEnvLabel()}</p>
      </section>
    </main>
  );
}
