import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

class ClosettaApp extends ConsumerWidget {
  const ClosettaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // テーマカラーを ThemeData 全体へ反映（Phase 5.24.2）。
    final colors = ref.watch(colorTokensProvider);
    return MaterialApp.router(
      title: 'CLOSETTA',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.fromTokens(colors),
      routerConfig: router,
    );
  }
}
