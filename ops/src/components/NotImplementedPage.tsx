/// 後続 Phase 用 Route の安全な「未実装」表示。
///
/// ダミーデータも実処理も置かない（実装指示書 §6）。
export function NotImplementedPage({
  title,
  phase,
  description,
}: {
  title: string;
  phase: string;
  description: string;
}) {
  return (
    <section className="page">
      <header className="page-header">
        <h1>{title}</h1>
        <span className="badge badge-pending">未実装</span>
      </header>
      <div className="card">
        <p>この画面は {phase} で実装予定です。</p>
        <p className="muted">{description}</p>
        <p className="muted">
          現時点ではデータの取得も更新も行いません（テスト用のダミーデータも
          表示しません）。
        </p>
      </div>
    </section>
  );
}
