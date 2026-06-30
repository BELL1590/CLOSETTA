import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_design_theme.dart';
import 'package:closetta/core/theme/design_tokens.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24：designThemeProvider / designTokensProvider。
void main() {
  test('既定（mock user）は standard', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(designThemeProvider), AppDesignTheme.standard);
    expect(c.read(designTokensProvider), same(DesignTokens.standard));
  });

  test('currentProfile の designTheme=soft を反映', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', designTheme: 'soft')),
    ]);
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(designThemeProvider), AppDesignTheme.soft);
    expect(c.read(designTokensProvider), same(DesignTokens.soft));
  });

  test('未知の designTheme は standard 扱い', () async {
    final c = ProviderContainer(overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', designTheme: 'weird')),
    ]);
    addTearDown(c.dispose);
    await c.read(currentProfileProvider.future);

    expect(c.read(designThemeProvider), AppDesignTheme.standard);
  });
}
