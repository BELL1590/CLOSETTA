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
  container.read(analyticsServiceProvider).log(AppEvents.appOpen);

  runApp(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
}
