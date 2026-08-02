import '../../../config/legal_config.dart';
import '../../models/ai_suggestion.dart';
import '../../models/credit_balance.dart';
import '../../models/notification_settings.dart';
import '../../models/purchase_memo.dart';
import '../../models/usage_limits.dart';
import '../../models/usage_summary.dart';
import '../../models/user_profile.dart';
import '../../models/wardrobe_item.dart';
import '../../models/weather_context.dart';
import '../../models/weather_forecast.dart';
import '../../models/wear_log.dart';

/// モックモード用のデータ（Supabase 未接続でも UI が成立するように）
///
/// アプリ実行中の追加・更新を反映できるよう、簡易インメモリストアにしている。
class MockData {
  MockData._();
  static final MockData instance = MockData._();

  // --- ユーザー ---
  UserProfile user = const UserProfile(
    id: 'mock-user',
    email: 'demo@closetta.app',
    displayName: 'ゲスト',
    plan: 'free',
    onboardingCompleted: true,
    defaultLocationId: 'mock-loc',
    stylePreferences: ['きれいめ', 'シンプル'],
    frequentScenes: ['通勤', '休日'],
  );

  CreditBalance credit = const CreditBalance(subscriptionCredits: 5);

  /// 通知設定（Phase PROD-4・既定はすべて OFF）。
  NotificationSettings notificationSettings = const NotificationSettings();

  /// 同意済みバージョン（Phase PROD-5 / 5.1・mock 検証用）。
  /// mock の既定ユーザーは「同意済みの既存ユーザー」とする（開発・テストで
  /// 毎回同意画面を挟まないため）。同意フローの検証時は null を設定する。
  String? consentedTermsVersion = LegalConfig.termsVersion;
  String? consentedPrivacyVersion = LegalConfig.privacyVersion;

  /// 管理者フラグ（Phase 5.29・モック/テスト用）。既定は一般ユーザー。
  bool isAdmin = false;

  /// AIクレジット消費/返却のモック台帳（Phase 5.30・冪等性の再現用）。
  /// requestId → 消費元バケット名。二重消費・二重返却の防止に使う。
  final Map<String, String> aiConsumedBuckets = {};
  final Set<String> aiRefundedRequests = {};

  /// 画像タグ付け補助の累計使用回数（Phase 5.32・クレジット非消費・監査用）。
  int imageTaggingUsed = 0;

  /// テスト用: AI入力補助の上限判定に使う「現在の登録アイテム数」を上書きする。
  /// null なら `items.length` を使う（Hotfix・アイテム数連動の上限判定を検証するため）。
  int? taggingItemCountOverride;

  // --- 天気（埼玉県 さいたま市＝県庁所在地）---
  WeatherForecast weather = const WeatherForecast(
    areaLabel: 'さいたま市',
    weatherLabel: 'くもり時々雨',
    temperature: 24,
    tempMax: 27,
    tempMin: 20,
    precipitationProbability: 60,
    humidity: 78,
    windSpeed: 5,
  );

  /// 実天気接続前のモック WeatherContext（Home 表示確認用）
  WeatherContext weatherContext = const WeatherContext(
    provider: 'mock',
    prefecture: '埼玉県',
    city: 'さいたま市',
    locationName: 'さいたま市',
    weatherLat: 35.904932,
    weatherLon: 139.654122,
    municipalityCode: '11100',
    tempC: 24,
    feelslikeC: 25,
    conditionText: 'くもり時々雨',
    conditionCode: 1063,
    humidity: 78,
    precipMm: 0.2,
    windKph: 9,
    uv: 4,
    isDay: true,
    maxTempC: 27,
    minTempC: 20,
    dailyChanceOfRain: 60,
    isFromCache: false,
  );

  // --- クローゼット（10点）---
  final List<WardrobeItem> _items = [
    _item('m1', '白ブラウス', 'トップス', 'シャツ', '白',
        price: 5900, wear: 8, commute: true),
    _item('m2', '黒パンツ', 'ボトムス', 'パンツ', '黒',
        price: 7900, wear: 12, commute: true),
    _item('m3', 'ベージュカーディガン', 'アウター', 'カーディガン', 'ベージュ',
        price: 6500, wear: 5, warm: true),
    _item('m4', 'ネイビージャケット', 'アウター', 'ジャケット', 'ネイビー',
        price: 14800, wear: 3, commute: true),
    _item('m5', '白スニーカー', '靴', 'スニーカー', '白', price: 8900, wear: 20),
    _item('m6', 'レインシューズ', '靴', 'レインシューズ', '黒',
        price: 6900, wear: 2, waterproof: true),
    _item('m7', '黒トートバッグ', 'バッグ', 'トート', '黒',
        price: 9800, wear: 30, commute: true),
    _item('m8', '折りたたみ傘', '雨具', '折りたたみ傘', 'グレー',
        price: 2500, wear: 6, waterproof: true),
    _item('m9', 'マフラー', '防寒具', 'マフラー', 'キャメル',
        price: 3900, wear: 0, warm: true),
    _item('m10', '日傘', '小物', '日傘', 'オフホワイト', price: 4200, wear: 4, uv: true),
  ];

  List<WardrobeItem> get items => List.unmodifiable(_items);

  int _seq = 0;

  void addItem(WardrobeItem item) {
    // 連番付きで一意なIDを保証（同一ms連続追加でも衝突しない）
    final id = 'm${DateTime.now().millisecondsSinceEpoch}_${_seq++}';
    _items.insert(
      0,
      WardrobeItem(
        id: id,
        userId: user.id,
        imageUrl: item.imageUrl,
        imageStoragePath: item.imageStoragePath,
        thumbnailStoragePath: item.thumbnailStoragePath,
        imageLocalPath: item.imageLocalPath,
        imageSizeBytes: item.imageSizeBytes,
        originalImageSizeBytes: item.originalImageSizeBytes,
        imageWidth: item.imageWidth,
        imageHeight: item.imageHeight,
        imageMimeType: item.imageMimeType,
        imageCompressed: item.imageCompressed,
        itemName: item.itemName,
        mainCategory: item.mainCategory,
        subCategory: item.subCategory,
        color: item.color,
        pattern: item.pattern,
        material: item.material,
        season: item.season,
        scene: item.scene,
        brand: item.brand,
        purchasePrice: item.purchasePrice,
        purchaseDate: item.purchaseDate,
        conditionStatus: item.conditionStatus,
        memo: item.memo,
        isWaterproof: item.isWaterproof,
        isWarm: item.isWarm,
        isBreathable: item.isBreathable,
        uvProtection: item.uvProtection,
        travelFriendly: item.travelFriendly,
        commuteFriendly: item.commuteFriendly,
      ),
    );
  }

  /// 使用状況（Phase 5.17）。mock はアイテム実数 + サンプル容量で構成。
  UsageSummary get usageSummary {
    final premium = user.isPremium;
    final limits = premium ? UsageLimits.premium : UsageLimits.free;
    final imageCount = _items.where((i) => i.imageStoragePath != null).length;
    final storageBytes = _items.fold<int>(
      0,
      (sum, i) => sum + (i.imageSizeBytes ?? 0) + (i.thumbnailSizeBytes ?? 0),
    );
    return UsageSummary(
      itemCount: _items.length,
      imageCount: imageCount,
      storageBytes: storageBytes,
      maxItems: limits.maxItems,
      maxStorageBytes: limits.maxStorageBytes,
      isPremium: premium,
      plan: user.plan,
      purchaseMemoCount: _memos.length,
      maxPurchaseMemos: limits.maxPurchaseMemos,
      imageTaggingCount: imageTaggingUsed,
      maxImageTagging: limits.maxItems,
    );
  }

  WardrobeItem? itemById(String id) {
    for (final it in _items) {
      if (it.id == id) return it;
    }
    return null;
  }

  /// 既存アイテムを差し替える（編集の反映）。
  void replaceItem(String id, WardrobeItem item) {
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _items[i] = item.copyWithImage(id: id);
  }

  /// アイテムを削除する。
  void removeItem(String id) => _items.removeWhere((e) => e.id == id);

  /// アイテムの画像情報だけをクリアする（画像のみ削除）。
  void clearItemImage(String id) {
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _items[i] = _items[i].clearImageFields();
  }

  // --- 着用記録（記録タブのモック表示・UI-1）---
  final List<WearLog> _wearLogs = [
    WearLog(
      id: 'wl1',
      userId: 'mock-user',
      wornDate: DateTime.now().subtract(const Duration(days: 1)),
      memo: '通勤。夕方から少し肌寒かった',
      itemIds: const ['m1', 'm2', 'm5'],
    ),
    WearLog(
      id: 'wl2',
      userId: 'mock-user',
      wornDate: DateTime.now().subtract(const Duration(days: 3)),
      itemIds: const ['m3', 'm2', 'm7'],
    ),
  ];

  List<WearLog> get wearLogs => List.unmodifiable(_wearLogs);

  /// モックでの着用記録追加（記録タブに即反映する）。
  void addWearLog(WearLog log) {
    _wearLogs.insert(
      0,
      WearLog(
        id: 'wl${DateTime.now().millisecondsSinceEpoch}',
        userId: user.id,
        outfitId: log.outfitId,
        wornDate: log.wornDate,
        memo: log.memo,
        itemIds: log.itemIds,
      ),
    );
  }

  // --- 購入予定メモ ---
  final List<PurchaseMemo> _memos = [
    const PurchaseMemo(
      id: 'pm1',
      userId: 'mock-user',
      itemName: '白スニーカー（追加検討）',
      category: '靴',
      color: '白',
      brand: 'デモブランド',
      expectedPrice: 8900,
      wantReason: '通勤用に履き回したい',
      intendedScene: '通勤',
      status: 'considering',
    ),
  ];

  List<PurchaseMemo> get memos => List.unmodifiable(_memos);

  int _memoSeq = 0;

  /// 新規メモを追加し、付与した id を返す（画像パス確定などに使う）。
  String addMemo(PurchaseMemo memo) {
    final id = 'pm${DateTime.now().millisecondsSinceEpoch}_${_memoSeq++}';
    _memos.insert(0, memo.copyWith(id: id));
    return id;
  }

  /// 既存メモを差し替える（編集の反映）。
  void replaceMemo(String id, PurchaseMemo memo) {
    final idx = _memos.indexWhere((m) => m.id == id);
    if (idx < 0) return;
    _memos[idx] = memo.copyWith(id: id);
  }

  /// メモを削除する。
  void removeMemo(String id) => _memos.removeWhere((m) => m.id == id);

  PurchaseMemo? memoById(String id) {
    for (final m in _memos) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// メモの画像情報だけをクリアする（画像のみ削除）。
  void clearMemoImage(String id) {
    final idx = _memos.indexWhere((m) => m.id == id);
    if (idx < 0) return;
    _memos[idx] = _memos[idx].clearImageFields();
  }

  void updateMemoStatus(String id, String status) {
    final idx = _memos.indexWhere((m) => m.id == id);
    if (idx < 0) return;
    final m = _memos[idx];
    _memos[idx] = PurchaseMemo(
      id: m.id,
      userId: m.userId,
      imageUrl: m.imageUrl,
      itemName: m.itemName,
      category: m.category,
      color: m.color,
      brand: m.brand,
      expectedPrice: m.expectedPrice,
      purchasePlaceMemo: m.purchasePlaceMemo,
      wantReason: m.wantReason,
      intendedScene: m.intendedScene,
      hesitationReason: m.hesitationReason,
      status: status,
      memo: m.memo,
    );
  }

  // --- AIコーデ（雨の日のきれいめ通勤コーデ）---
  AiOutfitResult get aiOutfit => const AiOutfitResult(
        outfitTitle: '雨の日のきれいめ通勤コーデ',
        weatherSummary: '今日は雨予報で、降水確率が60%あります。',
        items: [
          AiOutfitItem(
              itemId: 'm1', role: 'トップス', reason: '白で清潔感があり、通勤向けに使いやすいため'),
          AiOutfitItem(
              itemId: 'm2', role: 'ボトムス', reason: '黒できれいめにまとまり、汚れも目立ちにくいため'),
          AiOutfitItem(
              itemId: 'm4', role: 'アウター', reason: 'ネイビーで通勤らしく、きちんと感が出るため'),
          AiOutfitItem(
              itemId: 'm6', role: '靴', reason: '雨でも濡れにくいレインシューズを優先しました'),
          AiOutfitItem(itemId: 'm8', role: '雨具', reason: '折りたたみ傘で急な雨にも対応できます'),
          AiOutfitItem(itemId: 'm7', role: 'バッグ', reason: '黒トートで荷物が多い通勤日も安心です'),
        ],
        weatherPoint: '雨予報なので、濡れにくい靴と折りたたみ傘を優先しました。',
        styleComment: '白と黒・ネイビーを軸にしたきれいめな組み合わせです。',
        caution: '白い靴や裾の長いボトムスは汚れやすいので避けると安心です。',
        score: 84,
      );

  DiagnosisResult get diagnosis {
    final total = _items.length;
    final neverWorn = _items.where((i) => i.wearCount == 0).length;
    return DiagnosisResult(
      totalItems: total,
      topColors: const [
        (color: '白', count: 3),
        (color: '黒', count: 3),
        (color: 'ベージュ', count: 1),
      ],
      topCategories: const [
        (category: '靴', count: 2),
        (category: 'アウター', count: 2),
        (category: 'トップス', count: 1),
      ],
      neverWornCount: neverWorn,
      aiComment: '白・黒を中心にバランスよく揃っています。'
          '${neverWorn > 0 ? '未着用が$neverWorn点あるので、次のコーデに取り入れてみましょう。' : 'よく活用できています。'}',
    );
  }

  static WardrobeItem _item(
    String id,
    String name,
    String main,
    String sub,
    String color, {
    int? price,
    int wear = 0,
    bool waterproof = false,
    bool warm = false,
    bool uv = false,
    bool commute = false,
  }) {
    return WardrobeItem(
      id: id,
      userId: 'mock-user',
      itemName: name,
      mainCategory: main,
      subCategory: sub,
      color: color,
      purchasePrice: price,
      wearCount: wear,
      lastWornDate: wear > 0
          ? DateTime.now().subtract(Duration(days: (id.hashCode % 14) + 1))
          : null,
      isWaterproof: waterproof,
      isWarm: warm,
      uvProtection: uv,
      commuteFriendly: commute,
      season: const ['オールシーズン'],
    );
  }
}
