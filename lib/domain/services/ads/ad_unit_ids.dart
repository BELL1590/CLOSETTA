/// AdMob Ad Unit ID の解決・検証（Phase PROD-3・純粋ロジック）。
///
/// - Debug（useTestIds=true）では Google 公式テストIDを使う
/// - Release では「テストID・空文字・placeholder・形式不正」を拒否して
///   null（＝広告をロードしない）を返す。クラッシュさせない。
library;

/// Google 公式テストID（公開値・秘密情報ではない）。
/// https://developers.google.com/admob/flutter/test-ads
class AdmobTestIds {
  static const androidBanner = 'ca-app-pub-3940256099942544/6300978111';
  static const iosBanner = 'ca-app-pub-3940256099942544/2934735716';
  static const androidRewarded = 'ca-app-pub-3940256099942544/5224354917';
  static const iosRewarded = 'ca-app-pub-3940256099942544/1712485313';

  /// Google のサンプル/テスト用 publisher ID。
  static const testPublisher = '3940256099942544';

  static const all = <String>{
    androidBanner,
    iosBanner,
    androidRewarded,
    iosRewarded,
  };
}

/// AdMob 本番 Ad Unit ID（Android / iOS・公開値）。
///
/// dart-define（Env）で明示指定があればそちらを優先し、未指定なら
/// これらを既定として使う（Release で実広告が出るように）。
/// Android の広告ユニットを iOS に流用しない（その逆も同様）。
class AdmobProdIds {
  /// App ID（AndroidManifest / gradle・Info.plist 側で使用）。
  static const androidAppId = 'ca-app-pub-5380554229603507~9611663064';
  static const iosAppId = 'ca-app-pub-5380554229603507~1840984250';

  static const androidBanner = 'ca-app-pub-5380554229603507/6576250271';
  static const androidRewarded = 'ca-app-pub-5380554229603507/7584265529';
  static const iosBanner = 'ca-app-pub-5380554229603507/6687930919';
  static const iosRewarded = 'ca-app-pub-5380554229603507/5235248445';
}

/// Ad Unit ID を解決する。
/// [configured] … Env から注入された本番ID（未設定なら空）
/// [testId] … その枠の Google 公式テストID
/// [isRelease] … Release ビルドか
/// [useTestIds] … Debug でテストIDを使うか（Release では無視される）
///
/// 返り値 null は「広告をロードしない」（エラーにしない）。
String? resolveAdUnitId({
  required String configured,
  required String testId,
  required bool isRelease,
  required bool useTestIds,
}) {
  if (!isRelease && useTestIds) return testId;

  final id = configured.trim();
  if (id.isEmpty) return null;
  // 形式検証（ca-app-pub-<数字>~/<数字> 形式以外は placeholder とみなす）
  final valid = RegExp(r'^ca-app-pub-\d{16}/\d+$').hasMatch(id);
  if (!valid) return null;
  if (isRelease) {
    // Release では Google テストID / テストpublisher を拒否する
    if (AdmobTestIds.all.contains(id)) return null;
    if (id.contains(AdmobTestIds.testPublisher)) return null;
  }
  return id;
}
