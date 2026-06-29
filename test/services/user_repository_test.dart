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

  test('saveRegionAndComplete で onboarding_completed が true になる（mock）', () async {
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

  test('fetchCurrentProfile は mock プロフィールを返す', () async {
    final profile = await UserRepository().fetchCurrentProfile();
    expect(profile, isNotNull);
    expect(profile!.id, MockData.instance.user.id);
  });
}
