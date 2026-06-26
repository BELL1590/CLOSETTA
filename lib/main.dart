import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/datasources/supabase/supabase_client.dart';
import 'core/constants/analytics_events.dart';
import 'domain/services/analytics_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseService.initialize();

  // 起動イベント
  AnalyticsService.log(AnalyticsEvents.appOpen);

  runApp(const ProviderScope(child: ClosettaApp()));
}
