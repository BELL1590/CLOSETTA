import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/credit_balance.dart';
import '../data/models/outfit.dart';
import '../data/models/purchase_memo.dart';
import '../data/models/user_profile.dart';
import '../data/models/wardrobe_item.dart';
import '../data/models/weather_forecast.dart';
import '../data/repositories/ai_repository.dart';
import '../data/repositories/analytics_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/billing_repository.dart';
import '../data/repositories/outfit_repository.dart';
import '../data/repositories/purchase_memo_repository.dart';
import '../data/repositories/share_card_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/wardrobe_repository.dart';
import '../data/repositories/weather_repository.dart';
import '../domain/services/ai_outfit_service.dart';
import '../domain/services/analytics_service.dart';
import '../domain/services/auth_controller.dart';
import '../domain/services/billing_limit_service.dart';
import '../domain/services/closet_diagnosis_service.dart';
import '../domain/services/cost_analysis_service.dart';
import '../domain/services/credit_service.dart';
import '../domain/services/reward_unlock_service.dart';
import '../domain/services/share_card_render_service.dart';
import '../domain/services/weather_service.dart';
import '../shared/services/image_pick_service.dart';

// ---------------- リポジトリ ----------------
final authRepositoryProvider = Provider((_) => AuthRepository());
final userRepositoryProvider = Provider((_) => UserRepository());
final wardrobeRepositoryProvider = Provider((_) => WardrobeRepository());
final outfitRepositoryProvider = Provider((_) => OutfitRepository());
final weatherRepositoryProvider = Provider((_) => WeatherRepository());
final aiRepositoryProvider = Provider((_) => AiRepository());
final purchaseMemoRepositoryProvider = Provider((_) => PurchaseMemoRepository());
final shareCardRepositoryProvider = Provider((_) => ShareCardRepository());
final billingRepositoryProvider = Provider((_) => BillingRepository());
final analyticsRepositoryProvider = Provider((_) => AnalyticsRepository());

// ---------------- サービス ----------------
final analyticsServiceProvider =
    Provider((ref) => AnalyticsService(ref.read(analyticsRepositoryProvider)));
final weatherServiceProvider =
    Provider((ref) => WeatherService(ref.read(weatherRepositoryProvider)));
final aiOutfitServiceProvider =
    Provider((ref) => AiOutfitService(ref.read(aiRepositoryProvider)));
final creditServiceProvider =
    Provider((ref) => CreditService(ref.read(billingRepositoryProvider)));
final billingLimitServiceProvider = Provider((_) => BillingLimitService());
final imagePickServiceProvider = Provider((_) => ImagePickService());
final authControllerProvider =
    NotifierProvider<AuthController, AppAuthState>(AuthController.new);
final costAnalysisServiceProvider = Provider((_) => CostAnalysisService());
final closetDiagnosisServiceProvider = Provider((_) => ClosetDiagnosisService());
final shareCardRenderServiceProvider = Provider((_) => ShareCardRenderService());
final rewardUnlockServiceProvider = Provider((ref) => RewardUnlockService(
      ref.read(analyticsServiceProvider),
      ref.read(analyticsRepositoryProvider),
      ref.read(creditServiceProvider),
    ));

// ---------------- 状態・データ ----------------
final currentProfileProvider = FutureProvider<UserProfile?>((ref) async {
  return ref.read(userRepositoryProvider).fetchCurrentProfile();
});

final creditBalanceProvider = FutureProvider<CreditBalance>((ref) async {
  return ref.read(creditServiceProvider).balance();
});

final todayWeatherProvider = FutureProvider<WeatherForecast>((ref) async {
  final user = await ref.watch(currentProfileProvider.future);
  return ref.read(weatherServiceProvider).todayWeather(user);
});

/// クローゼットのカテゴリフィルタ
final selectedCategoryProvider = StateProvider<String?>((_) => null);

/// クローゼット一覧（カテゴリでフィルタ）
final closetItemsProvider = FutureProvider<List<WardrobeItem>>((ref) async {
  final category = ref.watch(selectedCategoryProvider);
  return ref.read(wardrobeRepositoryProvider).fetchItems(mainCategory: category);
});

/// フィルタに依存しない全アイテム（Home統計・着用記録・AI結果・診断で使用）
final allItemsProvider = FutureProvider<List<WardrobeItem>>((ref) async {
  return ref.read(wardrobeRepositoryProvider).fetchItems();
});

/// コーデ一覧（aiGenerated で絞り込み）
final outfitsProvider =
    FutureProvider.family<List<Outfit>, bool?>((ref, ai) async {
  return ref.read(outfitRepositoryProvider).fetchOutfits(aiGenerated: ai);
});

/// 購入予定メモ一覧
final purchaseMemosProvider = FutureProvider<List<PurchaseMemo>>((ref) async {
  return ref.read(purchaseMemoRepositoryProvider).fetchMemos();
});

/// アイテム画像の signed URL（private bucket）。
/// 失敗時は null を返し、呼び出し側は placeholder を表示する（クラッシュさせない）。
final wardrobeSignedUrlProvider =
    FutureProvider.family<String?, String>((ref, storagePath) async {
  return ref.read(wardrobeRepositoryProvider).signedImageUrl(storagePath);
});

/// 全データ再読込のヘルパ
void invalidateWardrobe(WidgetRef ref) {
  ref.invalidate(closetItemsProvider);
  ref.invalidate(allItemsProvider);
}
