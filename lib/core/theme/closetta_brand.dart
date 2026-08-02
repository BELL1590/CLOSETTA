import 'package:flutter/material.dart';

/// CLOSETTA 固定ブランドカラー（Phase UI-1 §2）。
///
/// デザインは1種類に固定する。ユーザーによるテーマ・アクセントカラーの
/// 変更は行わない（選択UI・端末保存・ライト/ダーク切替は持たない）。
///
/// コンセプト（§1）: 上品／柔らかい／甘すぎない／温かみのあるオフホワイト／
/// くすみローズのアクセント／大きな角丸／カード中心／広い余白。
class ClosettaBrand {
  const ClosettaBrand._();

  /// 画面全体の背景（温かみのあるオフホワイト）。
  static const Color background = Color(0xFFFAF7F5);

  /// カード・シートなどの面。
  static const Color surface = Color(0xFFFFFFFF);

  /// アクセント（くすみローズ）。CTA・選択状態に使う。
  static const Color primary = Color(0xFFBD6D7D);

  /// アクセントの淡色面（バッジ・選択背景など）。
  static const Color primarySoft = Color(0xFFF8E9EC);

  /// 補助的な面（画像プレースホルダ・タグ背景など）。
  static const Color secondarySurface = Color(0xFFF3EAE6);

  /// 主要テキスト。
  static const Color textPrimary = Color(0xFF2D2320);

  /// 補助テキスト・キャプション。
  static const Color textSecondary = Color(0xFF8B7B75);

  /// 罫線・カード枠。
  static const Color border = Color(0xFFEEDFDA);

  /// 無効状態。
  static const Color disabled = Color(0xFFD8CFCA);

  /// 天気表示のアクセント（晴れ・気温など）。
  static const Color weatherAccent = Color(0xFFD2A95F);
}
