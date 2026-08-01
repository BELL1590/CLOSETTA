import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'config/env.dart';
import 'config/firebase_options_env.dart';
import 'config/legal_config.dart';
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

  // Firebase 初期化（Push・PROD-4）。Android/iOS の生成 firebase_options を使う。
  // 初期化はここで1回だけ（Push サービスの初期化より前）。mock / 未対応・
  // 失敗時は安全にスキップし、Push は Noop へフォールバックする。
  if (!Env.useMock) {
    try {
      final options = resolveFirebaseOptions();
      if (options != null && Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
    } catch (_) {
      // 初期化失敗でも起動は継続（Token/JWT/メールはログに出さない）。
    }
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
  // 法務・問い合わせ設定の不備を起動時に検出してログに出す（PROD-5.1）。
  // アプリは落とさない（CI 側でもビルド前に検証する）。
  for (final issue in LegalConfig.releaseConfigIssues()) {
    debugPrint('[legal-config] $issue');
  }

  container.read(analyticsServiceProvider).log(AppEvents.appOpen);

  runApp(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
}
