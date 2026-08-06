import { getSupabase } from '../../lib/supabase';

/// 管理者の「最終利用」記録（Phase OPS-8 §7）。
///
/// AppLayout から呼ぶため、**この 1 関数だけを別ファイルにしている**
/// （管理者管理の Schema / API をメイン Bundle へ引き込まないため）。
///
/// **Full URL / Query / 内部 ID / IP / User Agent / JWT を送らない。**
/// 送るのは粗い Route カテゴリだけで、書き込み頻度は DB 側が
/// 5 分に 1 回へ抑える。アクセスレビューの参考値であり、
/// 「いまオンライン」を意味しない。
export async function recordAdminActivity(
  routeCategory: string,
): Promise<void> {
  const supabase = getSupabase();
  if (supabase === null) return;
  // 失敗しても画面を壊さない。
  await supabase.rpc('record_ops_admin_activity', {
    p_route_category: routeCategory,
  });
}
