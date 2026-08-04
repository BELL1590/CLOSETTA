import { useAdminSession } from './adminSession';

/// 管理者でない / 無効化されている / 権限が足りない場合の共通画面。
///
/// - どの権限が足りないかを詳細に出さない（内部構造を漏らさない）。
/// - Supabase Auth のセッション自体は残るため、ログアウト導線を必ず置く。
export function UnauthorizedPage() {
  const { signOut } = useAdminSession();

  return (
    <main className="auth-shell">
      <section className="auth-card">
        <p className="auth-eyebrow">CLOSETTA Ops</p>
        <h1>アクセスできません</h1>
        <p className="alert alert-error" role="alert">
          このアカウントには管理画面の利用権限がありません。（OPS_FORBIDDEN）
        </p>
        <p className="auth-note">
          権限が必要な場合は運用責任者へ連絡してください。権限の付与は
          この画面からは行えません。
        </p>
        <button
          type="button"
          className="btn btn-secondary"
          onClick={() => void signOut()}
        >
          ログアウト
        </button>
      </section>
    </main>
  );
}
