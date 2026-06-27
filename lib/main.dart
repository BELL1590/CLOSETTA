import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/providers.dart';
import 'data/datasources/supabase/supabase_client_provider.dart';
import 'domain/services/analytics_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseClientProvider.initialize();

  final container = ProviderContainer();
  // 起動イベント
  container.read(analyticsServiceProvider).log(AppEvents.appOpen);

  runApp(UncontrolledProviderScope(container: container, child: const ClosettaApp()));
}
