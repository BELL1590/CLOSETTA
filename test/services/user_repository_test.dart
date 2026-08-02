import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// モックモード（SUPABASE_URL 未設定 → Env.useMock=true）での UserRepository。
/// Supabase には接続しない。
void main() {
  setUp(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: false);
  });
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: true);
  });

  test('saveRegionAndComplete で onboarding_completed が true になる（mock）',
      () async {
    final repo = UserRepository();
    expect(MockData.instance.user.onboardingCompleted, isFalse);

    await repo.saveRegionAndComplete(prefecture: '東京都', city: '新宿区');

    expect(MockData.instance.user.onboardingCompleted, isTrue);
  });

  test('saveRegionAndComplete で地域カラムが保存される（mock）', () async {
    final repo = UserRepository();
    await repo.saveRegionAndComplete(prefecture: '埼玉県', city: '草加市');

    final u = MockData.instance.user;
    expect(u.prefecture, '埼玉県');
    expect(u.city, '草加市');
    expect(u.regionName, '埼玉県草加市');
    expect(u.weatherArea, '草加市');
  });

  test('updateRegion は地域を更新し onboarding_completed を変えない（mock）', () async {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: true);
    final repo = UserRepository();

    await repo.updateRegion(prefecture: '東京都', city: '渋谷区');

    final u = MockData.instance.user;
    expect(u.prefecture, '東京都');
    expect(u.city, '渋谷区');
    expect(u.regionName, '東京都渋谷区');
    expect(u.weatherArea, '渋谷区');
    // 代表点 lat/lon・コード・ソースが保存される（§5.16）
    expect(u.weatherLat, isNotNull);
    expect(u.weatherLon, isNotNull);
    expect(u.municipalityCode, '13113');
    expect(u.weatherLocationSource, 'municipality_office');
    // Onboarding 完了状態は変更しない（§12/§13）
    expect(u.onboardingCompleted, isTrue);
  });

  test('saveRegionAndComplete は weather_enabled を true にする（mock）', () async {
    MockData.instance.user =
        MockData.instance.user.copyWith(weatherEnabled: false);
    await UserRepository()
        .saveRegionAndComplete(prefecture: '埼玉県', city: '草加市');
    expect(MockData.instance.user.weatherEnabled, isTrue);
  });

  test('updateRegion は weather_enabled を true にする（mock）', () async {
    MockData.instance.user =
        MockData.instance.user.copyWith(weatherEnabled: false);
    await UserRepository().updateRegion(prefecture: '東京都', city: '渋谷区');
    expect(MockData.instance.user.weatherEnabled, isTrue);
  });

  test('fetchCurrentProfile は mock プロフィールを返す', () async {
    final profile = await UserRepository().fetchCurrentProfile();
    expect(profile, isNotNull);
    expect(profile!.id, MockData.instance.user.id);
  });
}
