import 'package:flutter/material.dart';
import 'app_colors.dart';

/// 共通テキストスタイル
class AppTextStyles {
  static const TextStyle logo = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w800,
    color: AppColors.primaryDark,
    letterSpacing: 2,
  );

  static const TextStyle heading = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: AppColors.textMain,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.textMain,
  );

  static const TextStyle cardTitle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: AppColors.textMain,
  );

  static const TextStyle body = TextStyle(
    fontSize: 14,
    height: 1.5,
    color: AppColors.textMain,
  );

  static const TextStyle sub = TextStyle(
    fontSize: 12,
    color: AppColors.textSub,
  );

  static const TextStyle stat = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
    color: AppColors.textMain,
  );

  static const TextStyle price = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: AppColors.primaryDark,
  );
}
