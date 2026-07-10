import '../../config/env.dart';
import '../models/usage_limits.dart';
import '../models/usage_summary.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// 使用状況（アイテム数・画像数・Storageバイト数）を取得する（Phase 5.17）。
/// wardrobe_items の保存済みバイト情報を使い、Storage を全件 list しない。
class UsageRepository {
  dynamic get _db => SupabaseClientProvider.client;
  String get _uid => SupabaseClientProvider.currentUserId!;

  Future<UsageSummary> fetchUsageSummary() async {
    if (Env.useMock) return MockData.instance.usageSummary;

    // プラン判定は plan を正とする（Phase 5.28 で一本化。is_premium は参照しない）
    final userRow = await _db
        .from('users')
        .select('plan')
        .eq('id', _uid)
        .maybeSingle();
    final plan = (userRow?['plan'] as String?) ?? 'free';
    final isPremium = plan == 'premium';

    // アイテム・画像・容量（DB側の保存済みバイト情報で集計）
    final rows = await _db
        .from('wardrobe_items')
        .select(
            'id, image_storage_path, image_size_bytes, thumbnail_size_bytes, is_archived')
        .eq('user_id', _uid);

    final list = (rows as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((r) => (r['is_archived'] as bool?) != true)
        .toList();

    final itemCount = list.length;
    final imageCount =
        list.where((r) => r['image_storage_path'] != null).length;
    final storageBytes = list.fold<int>(
      0,
      (sum, row) =>
          sum +
          ((row['image_size_bytes'] as num?)?.toInt() ?? 0) +
          ((row['thumbnail_size_bytes'] as num?)?.toInt() ?? 0),
    );

    // 購入予定メモ数（全ステータス・本人のみ。RLSで own のみ）
    final memoRows = await _db
        .from('purchase_memos')
        .select('id')
        .eq('user_id', _uid);
    final purchaseMemoCount = (memoRows as List).length;

    // Hotfix: AI入力補助の上限は「現在の登録アイテム数」で判定するため、
    // feature_usage_logs の累計回数は Settings 表示に使わない（クエリも行わない）。
    final limits = isPremium ? UsageLimits.premium : UsageLimits.free;
    return UsageSummary(
      itemCount: itemCount,
      imageCount: imageCount,
      storageBytes: storageBytes,
      maxItems: limits.maxItems,
      maxStorageBytes: limits.maxStorageBytes,
      isPremium: isPremium,
      plan: plan,
      purchaseMemoCount: purchaseMemoCount,
      maxPurchaseMemos: limits.maxPurchaseMemos,
      // AI入力補助は登録枠内で利用可（Free 30 / Premium 1000）。
      maxImageTagging: limits.maxItems,
    );
  }
}
