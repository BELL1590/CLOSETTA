import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

import '../firebase_options.dart';

/// Firebase 初期化オプションの解決（Phase PROD-4）。
///
/// flutterfire configure が生成した `firebase_options.dart` の
/// `DefaultFirebaseOptions.currentPlatform` を使う。
/// - Android / iOS 以外、または生成物が未対応のプラットフォームでは null
/// - 例外時も null（呼び出し側が Noop へフォールバックする）
FirebaseOptions? resolveFirebaseOptions() {
  if (kIsWeb) return null; // v1 はモバイルのみ（Web Push は対象外）
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return null;
  }
  try {
    return DefaultFirebaseOptions.currentPlatform;
  } catch (_) {
    // 未設定・未対応時は Push を Noop にする（クラッシュさせない）。
    return null;
  }
}
