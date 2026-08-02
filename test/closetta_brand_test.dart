import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-1 §2：固定ブランドカラーの値を固定する（意図しない変更の検知）。
void main() {
  test('固定パレットの値が仕様どおり', () {
    expect(ClosettaBrand.background, const Color(0xFFFAF7F5));
    expect(ClosettaBrand.surface, const Color(0xFFFFFFFF));
    expect(ClosettaBrand.primary, const Color(0xFFBD6D7D));
    expect(ClosettaBrand.primarySoft, const Color(0xFFF8E9EC));
    expect(ClosettaBrand.secondarySurface, const Color(0xFFF3EAE6));
    expect(ClosettaBrand.textPrimary, const Color(0xFF2D2320));
    expect(ClosettaBrand.textSecondary, const Color(0xFF8B7B75));
    expect(ClosettaBrand.border, const Color(0xFFEEDFDA));
    expect(ClosettaBrand.disabled, const Color(0xFFD8CFCA));
    expect(ClosettaBrand.weatherAccent, const Color(0xFFD2A95F));
  });

  test('本文テキストは背景に対して十分なコントラストがある', () {
    // 可読性（情報の見やすさを優先・§1）の最低限の担保。
    double luminanceRatio(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    // 主要テキスト：WCAG AA（通常テキスト 4.5:1）を満たす
    expect(
        luminanceRatio(ClosettaBrand.textPrimary, ClosettaBrand.background),
        greaterThan(4.5));
    // CTA 上の白文字が読める
    expect(luminanceRatio(Colors.white, ClosettaBrand.primary),
        greaterThan(3.0));
  });
}
