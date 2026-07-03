/// 管理ダッシュボード集計（Phase 5.29）。
/// admin-dashboard-summary Edge Function の出力 JSON に対応する。
/// 欠損キーは 0 / 空で埋め、パースで落ちないことを優先する。
class AdminDashboardSummary {
  // 概要
  final int totalUsers;
  final int newUsersToday;
  final int newUsers7d;
  final int freeUsers;
  final int premiumUsers;

  // ユーザー
  final int onboardingCompleted;
  final int onboardingNotCompleted;
  final int weatherEnabled;

  // 利用状況
  final int wardrobeItems;
  final int purchaseMemos;
  final int outfits;
  final int wearLogs;

  // クレジット
  final int totalRemainingCredits;
  final int rewardCreditsGrantedToday;
  final int rewardCreditsGranted7d;
  final int usersWithCredits;

  // アカウント
  final int deletedUsers7d;
  final bool deleteAccountFunctionAvailable;

  // システム
  final String generatedAt;
  final String environment;
  final List<String> notes;

  const AdminDashboardSummary({
    this.totalUsers = 0,
    this.newUsersToday = 0,
    this.newUsers7d = 0,
    this.freeUsers = 0,
    this.premiumUsers = 0,
    this.onboardingCompleted = 0,
    this.onboardingNotCompleted = 0,
    this.weatherEnabled = 0,
    this.wardrobeItems = 0,
    this.purchaseMemos = 0,
    this.outfits = 0,
    this.wearLogs = 0,
    this.totalRemainingCredits = 0,
    this.rewardCreditsGrantedToday = 0,
    this.rewardCreditsGranted7d = 0,
    this.usersWithCredits = 0,
    this.deletedUsers7d = 0,
    this.deleteAccountFunctionAvailable = false,
    this.generatedAt = '',
    this.environment = '',
    this.notes = const [],
  });

  /// 1ユーザーあたり平均アイテム数（ユーザー0なら0）。
  double get avgItemsPerUser =>
      totalUsers == 0 ? 0 : wardrobeItems / totalUsers;

  /// 1ユーザーあたり平均購入予定メモ数（ユーザー0なら0）。
  double get avgMemosPerUser =>
      totalUsers == 0 ? 0 : purchaseMemos / totalUsers;

  static int _i(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return 0;
  }

  static Map<String, dynamic> _section(Map<String, dynamic> map, String key) {
    final v = map[key];
    if (v is Map) return Map<String, dynamic>.from(v);
    return const <String, dynamic>{};
  }

  factory AdminDashboardSummary.fromMap(Map<String, dynamic> map) {
    final overview = _section(map, 'overview');
    final users = _section(map, 'users');
    final usage = _section(map, 'usage');
    final credits = _section(map, 'credits');
    final account = _section(map, 'account');
    final system = _section(map, 'system');
    return AdminDashboardSummary(
      totalUsers: _i(overview, 'totalUsers'),
      newUsersToday: _i(overview, 'newUsersToday'),
      newUsers7d: _i(overview, 'newUsers7d'),
      freeUsers: _i(overview, 'freeUsers'),
      premiumUsers: _i(overview, 'premiumUsers'),
      onboardingCompleted: _i(users, 'onboardingCompleted'),
      onboardingNotCompleted: _i(users, 'onboardingNotCompleted'),
      weatherEnabled: _i(users, 'weatherEnabled'),
      wardrobeItems: _i(usage, 'wardrobeItems'),
      purchaseMemos: _i(usage, 'purchaseMemos'),
      outfits: _i(usage, 'outfits'),
      wearLogs: _i(usage, 'wearLogs'),
      totalRemainingCredits: _i(credits, 'totalRemainingCredits'),
      rewardCreditsGrantedToday: _i(credits, 'rewardCreditsGrantedToday'),
      rewardCreditsGranted7d: _i(credits, 'rewardCreditsGranted7d'),
      usersWithCredits: _i(credits, 'usersWithCredits'),
      deletedUsers7d: _i(account, 'deletedUsers7d'),
      deleteAccountFunctionAvailable:
          account['deleteAccountFunctionAvailable'] == true,
      generatedAt: (system['generatedAt'] as String?) ?? '',
      environment: (system['environment'] as String?) ?? '',
      notes: (system['notes'] is List)
          ? (system['notes'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }
}
