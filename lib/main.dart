import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/providers.dart';
import 'data/datasources/supabase/supabase_client_provider.dart';
import 'domain/services/analytics_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // .env 読み込み（無い/空でも mock モードで起動継続）
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // .env が無い場合はモックモード
  }

  // Supabase 初期化（未設定なら内部でスキップ＝モックモード）
  await SupabaseClientProvider.initialize();

  final container = ProviderContainer();
  // 前回のテーマカラーを起動画面に反映（プロフィール取得前のフォールバック）。
  try {
    final last =
        await container.read(themeColorCacheProvider).readLastThemeColor();
    container.read(cachedThemeColorProvider.notifier).state = last;
  } catch (_) {
    // 補助キャッシュのため、失敗しても標準色で起動継続。
  }
  // 前回のデザインスキンも同様に反映（認証前の画面を前回スキンで表示・UI-7A）。
  try {
    final lastSkin =
        await container.read(designThemeCacheProvider).readLastDesignTheme();
    container.read(cachedDesignThemeProvider.notifier).state = lastSkin;
  } catch (_) {
    // 補助キャッシュのため、失敗しても標準スキンで起動継続。
  }
  container.read(analyticsServiceProvider).log(AppEvents.appOpen);

  runApp(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
}
