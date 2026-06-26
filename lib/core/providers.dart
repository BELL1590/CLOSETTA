import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/models/app_user.dart';
import '../data/models/credit_balance.dart';
import '../data/models/wardrobe_item.dart';
import '../data/repositories/ai_repository.dart';
import '../data/repositories/outfit_repository.dart';
import '../data/repositories/purchase_memo_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/wardrobe_repository.dart';
import '../data/repositories/wear_log_repository.dart';

// --- リポジトリ ---
final userRepositoryProvider = Provider((_) => UserRepository());
final wardrobeRepositoryProvider = Provider((_) => WardrobeRepository());
final aiRepositoryProvider = Provider((_) => AiRepository());
final wearLogRepositoryProvider = Provider((_) => WearLogRepository());
final outfitRepositoryProvider = Provider((_) => OutfitRepository());
final purchaseMemoRepositoryProvider = Provider((_) => PurchaseMemoRepository());

// --- 現在のユーザー（プロフィール） ---
final currentUserProvider = FutureProvider<AppUser?>((ref) async {
  return ref.read(userRepositoryProvider).fetchCurrentUser();
});

// --- クレジット残高 ---
final creditBalanceProvider = FutureProvider<CreditBalance>((ref) async {
  return ref.read(userRepositoryProvider).fetchCreditBalance();
});

// --- クローゼット一覧（カテゴリでフィルタ） ---
final selectedCategoryProvider = StateProvider<String?>((_) => null);

final wardrobeItemsProvider =
    FutureProvider<List<WardrobeItem>>((ref) async {
  final category = ref.watch(selectedCategoryProvider);
  return ref.read(wardrobeRepositoryProvider).fetchItems(mainCategory: category);
});

/// カテゴリフィルタに依存しない全アイテム
/// （ホーム統計・着用記録・AI結果表示・診断で使用）
final allWardrobeItemsProvider =
    FutureProvider<List<WardrobeItem>>((ref) async {
  return ref.read(wardrobeRepositoryProvider).fetchItems();
});

// --- アイテム数 ---
final itemCountProvider = FutureProvider<int>((ref) async {
  return ref.read(wardrobeRepositoryProvider).countItems();
});
