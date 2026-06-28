import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 未ログイン時に AuthScreen が表示されることを検証するスモークテスト。
///
/// dotenv.testLoad で SUPABASE_URL を設定し Env.useMock=false にしたうえで、
/// authRepositoryProvider を「未ログイン」のフェイクで override する。
/// 実 Supabase には接続しない（フェイクが isLoggedIn=false を返すだけ）。
///
/// グローバル appRouter の状態汚染を避けるため、Home スモークとは別ファイル
/// （= 別 isolate）に分離している。
class _NotLoggedInAuthRepository extends AuthRepository {
  @override
  bool get isLoggedIn => false;

  @override
  String? get currentUserId => null;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();
}

void main() {
  setUp(() {
    // SUPABASE_URL を設定して useMock=false に（ただし初期化はしない）
    dotenv.testLoad(
      fileInput: 'SUPABASE_URL=https://test.supabase.co\n'
          'SUPABASE_ANON_KEY=test-anon-key\n'
          'APP_ENV=test',
    );
  });

  tearDown(() {
    // 後続に影響しないようリセット
    dotenv.testLoad(fileInput: '');
  });

  testWidgets('未ログインなら AuthScreen が表示される（例外なし）', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider
              .overrideWithValue(_NotLoggedInAuthRepository()),
        ],
        child: const ClosettaApp(),
      ),
    );

    // Splash → Auth へ遷移
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.byType(AuthScreen), findsOneWidget);
    // メールログインUIの要素
    expect(find.text('ログイン'), findsWidgets);

    expect(tester.takeException(), isNull);
  });
}
