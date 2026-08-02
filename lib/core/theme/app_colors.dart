import 'package:flutter/material.dart';

import 'closetta_brand.dart';

/// 旧APIの配色エイリアス（Phase UI-9 §17）。
///
/// **値はすべて [ClosettaBrand] の固定パレットから導出する。**
/// 新規実装では `ClosettaBrand` / `ColorTokens.brand` を直接使うこと。
/// ここは既存の参照箇所を一括で固定ブランドへ揃えるための互換レイヤーで、
/// 独自の配色を持たない（テーマ・アクセントカラーの変更は行わない）。
class AppColors {
  static const Color background = ClosettaBrand.background;
  static const Color surface = ClosettaBrand.surface;
  static const Color primary = ClosettaBrand.primary;

  /// 濃いローズ（[ColorTokens.brand] の primaryDark と同値）。
  static const Color primaryDark = Color(0xFF9E566A);
  static const Color accent = ClosettaBrand.weatherAccent;
  static const Color textMain = ClosettaBrand.textPrimary;
  static const Color textSub = ClosettaBrand.textSecondary;
  static const Color border = ClosettaBrand.border;

  /// エラー・危険操作（[ClosettaDangerButton.danger] と同値）。
  static const Color warning = Color(0xFFB3261E);

  /// 達成・完了（ブランドに馴染む落ち着いたグリーン）。
  static const Color success = Color(0xFF6E8F7B);
}
