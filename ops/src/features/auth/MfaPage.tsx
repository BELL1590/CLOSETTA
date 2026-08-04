import { useCallback, useEffect, useState } from 'react';
import { Navigate } from 'react-router';

import { getSupabase } from '../../lib/supabase';
import { opsErrorMessage, toOpsErrorCode, type OpsErrorCode } from '../../lib/errors';
import { logAdminAudit } from '../../lib/adminApi';
import { useAdminSession } from './adminSession';

type EnrollInfo = { factorId: string; qrSvg: string; secret: string };

type Phase =
  | { kind: 'loading' }
  | { kind: 'enroll'; enroll: EnrollInfo }
  | { kind: 'challenge'; factorId: string }
  | { kind: 'error'; code: OpsErrorCode };

/// MFA 登録 / Challenge 画面。
///
/// Supabase の TOTP MFA を使う。verify に成功するとセッションが aal2 へ昇格し、
/// get_current_admin_context() が permissions を返すようになる。
///
/// Secret / QR は登録直後の一度だけ表示し、監査ログにも保存しない。
export function MfaPage() {
  const { state, refresh } = useAdminSession();
  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [code, setCode] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [errorCode, setErrorCode] = useState<OpsErrorCode | null>(null);

  const prepare = useCallback(async () => {
    const supabase = getSupabase();
    if (supabase === null) {
      setPhase({ kind: 'error', code: 'OPS_NOT_CONFIGURED' });
      return;
    }
    try {
      const { data, error } = await supabase.auth.mfa.listFactors();
      if (error) {
        setPhase({ kind: 'error', code: toOpsErrorCode(error) });
        return;
      }
      const verified = (data?.totp ?? []).find(
        (factor) => factor.status === 'verified',
      );
      if (verified) {
        setPhase({ kind: 'challenge', factorId: verified.id });
        return;
      }
      const enrolled = await supabase.auth.mfa.enroll({ factorType: 'totp' });
      if (enrolled.error || !enrolled.data) {
        setPhase({ kind: 'error', code: toOpsErrorCode(enrolled.error) });
        return;
      }
      setPhase({
        kind: 'enroll',
        enroll: {
          factorId: enrolled.data.id,
          qrSvg: enrolled.data.totp.qr_code,
          secret: enrolled.data.totp.secret,
        },
      });
    } catch (error) {
      setPhase({ kind: 'error', code: toOpsErrorCode(error) });
    }
  }, []);

  useEffect(() => {
    void prepare();
  }, [prepare]);

  if (state.status === 'signed_out') return <Navigate to="/login" replace />;
  if (state.status === 'forbidden') return <Navigate to="/unauthorized" replace />;
  if (state.status === 'admin' && !state.context.mfaRequired) {
    return <Navigate to="/dashboard" replace />;
  }

  async function handleVerify() {
    if (submitting) return;
    const supabase = getSupabase();
    if (supabase === null) return;
    const factorId =
      phase.kind === 'enroll'
        ? phase.enroll.factorId
        : phase.kind === 'challenge'
          ? phase.factorId
          : null;
    if (factorId === null) return;

    setSubmitting(true);
    setErrorCode(null);
    try {
      const challenge = await supabase.auth.mfa.challenge({ factorId });
      if (challenge.error || !challenge.data) {
        setErrorCode(toOpsErrorCode(challenge.error));
        return;
      }
      const verified = await supabase.auth.mfa.verify({
        factorId,
        challengeId: challenge.data.id,
        code: code.trim(),
      });
      if (verified.error) {
        setErrorCode('OPS_MFA_REQUIRED');
        // 失敗も監査対象。コード値そのものは記録しない。
        await logAdminAudit({
          action: 'ops.mfa.verify',
          result: 'failure',
        }).catch(() => undefined);
        return;
      }
      setCode('');
      await refresh();
      await logAdminAudit({ action: 'ops.mfa.verify', result: 'success' }).catch(
        () => undefined,
      );
    } catch (error) {
      setErrorCode(toOpsErrorCode(error));
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <main className="auth-shell">
      <section className="auth-card auth-card-wide">
        <p className="auth-eyebrow">CLOSETTA Ops</p>
        <h1>二要素認証</h1>

        {phase.kind === 'loading' && <p role="status">確認しています…</p>}

        {phase.kind === 'error' && (
          <p className="alert alert-error" role="alert">
            {opsErrorMessage(phase.code)}（{phase.code}）
          </p>
        )}

        {phase.kind === 'enroll' && (
          <>
            <p className="alert alert-warn" role="status">
              二要素認証が未登録です。認証アプリで下のQRコードを読み取ってください。
            </p>
            <div
              className="mfa-qr"
              aria-label="TOTP登録用QRコード"
              // Supabase が返す QR は data URI ではなく SVG 文字列。
              dangerouslySetInnerHTML={{ __html: phase.enroll.qrSvg }}
            />
            <details className="mfa-secret">
              <summary>QRコードを読み取れない場合</summary>
              <p>
                認証アプリに次のキーを手入力してください。この画面を離れると
                再表示できません。
              </p>
              <code>{phase.enroll.secret}</code>
            </details>
            <p className="auth-note">
              復旧用コードは発行されません。**認証アプリを2台以上の端末に登録**
              してください。すべて失った場合は Supabase 管理者による factor 削除
              （Break-glass）が必要です。
            </p>
          </>
        )}

        {phase.kind === 'challenge' && (
          <p className="auth-note">
            認証アプリに表示されている6桁のコードを入力してください。
          </p>
        )}

        {(phase.kind === 'enroll' || phase.kind === 'challenge') && (
          <div className="mfa-verify">
            <label htmlFor="ops-totp">認証コード</label>
            <input
              id="ops-totp"
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={6}
              value={code}
              onChange={(event) =>
                setCode(event.target.value.replace(/[^0-9]/g, ''))
              }
            />
            {errorCode !== null && (
              <p className="alert alert-error" role="alert">
                {opsErrorMessage(errorCode)}（{errorCode}）
              </p>
            )}
            <button
              type="button"
              className="btn btn-primary"
              onClick={() => void handleVerify()}
              disabled={submitting || code.length < 6}
            >
              {submitting ? '確認中…' : '確認する'}
            </button>
          </div>
        )}
      </section>
    </main>
  );
}
