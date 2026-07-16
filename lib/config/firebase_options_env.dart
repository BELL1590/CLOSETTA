import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'env.dart';

/// Firebase 初期化オプション（Phase PROD-4）。
///
/// google-services.json / GoogleService-Info.plist に依存せず、
/// .env / --dart-define の値から Dart 側で組み立てる
/// （Env の他キーと同じ注入パターン・架空IDの既定値は置かない）。
///
/// 未設定（null）の場合は Push を Noop にし、Firebase を初期化しない。
FirebaseOptions? firebaseOptionsFromEnv() {
  if (!Env.isFirebaseConfigured) return null;
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      if (Env.firebaseAndroidApiKey.isEmpty ||
          Env.firebaseAndroidAppId.isEmpty) {
        return null;
      }
      return FirebaseOptions(
        apiKey: Env.firebaseAndroidApiKey,
        appId: Env.firebaseAndroidAppId,
        messagingSenderId: Env.firebaseMessagingSenderId,
        projectId: Env.firebaseProjectId,
      );
    case TargetPlatform.iOS:
      if (Env.firebaseIosApiKey.isEmpty || Env.firebaseIosAppId.isEmpty) {
        return null;
      }
      return FirebaseOptions(
        apiKey: Env.firebaseIosApiKey,
        appId: Env.firebaseIosAppId,
        messagingSenderId: Env.firebaseMessagingSenderId,
        projectId: Env.firebaseProjectId,
        iosBundleId: 'jp.closetta.app',
      );
    default:
      // v1 は iOS / Android のみ（Web Push は対象外・§2）
      return null;
  }
}
