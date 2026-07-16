import 'package:flutter/widgets.dart';

/// リワード広告表示の結果（Phase PROD-3）。
enum RewardedAdOutcome {
  /// ユーザーが視聴完了（reward earned callback）。
  /// DB付与はサーバー（SSV）確定後 — この時点で付与済み扱いにしない。
  earned,

  /// 途中で閉じた（reward なし）。エラー扱いしない。
  dismissed,

  /// 読み込み・表示に失敗。
  failed,

  /// 広告が利用できない（未初期化・ID未設定・同意なし等）。
  unavailable,
}

/// AdMob 連携の抽象化（UI から SDK を直接叩かない・テスト可能にする）。
///
/// 実装:
///  - [AdmobAdsService]（本番・google_mobile_ads / UMP / ATT）
///  - [NoopAdsService]（mock / 未対応プラットフォーム / ID未設定）
abstract class AdsService {
  /// 広告が利用可能か（対応プラットフォーム・SDK初期化済み・同意OK）。
  bool get isAvailable;

  /// UMP Privacy Options が必要か（設定画面の導線表示に使う）。
  Future<bool> isPrivacyOptionsRequired();

  /// SDK 初期化＋UMP 同意フロー（1回だけ。build 内で呼ばない）。
  /// 同意拒否でもアプリ利用は妨げない。失敗してもクラッシュしない。
  Future<void> initialize();

  /// iOS ATT を必要時のみ要求する（notDetermined のときだけ）。
  /// オンボーディング完了後・UMP 完了後に呼ぶ。
  Future<void> requestAttIfNeeded();

  /// UMP Privacy Options フォームを開く。
  Future<void> showPrivacyOptionsForm();

  /// バナー広告を作成する（利用不可なら null）。
  /// 返却 Widget の dispose は呼び出し側の State が行う想定で、
  /// 実装は AdBannerController 経由で管理する。
  Future<Widget?> createBanner({required double width});

  /// リワード広告を表示する。
  /// [sessionId] は create-ad-reward-session の opaque ID
  /// （SSV custom_data に載せる。user_id・メールは載せない）。
  Future<RewardedAdOutcome> showRewarded({required String sessionId});

  /// ロード済み広告をすべて破棄する（Premium化・logout・account switch 時）。
  Future<void> disposeAllAds();
}

/// mock / 未対応 / ID未設定時の安全な No-op 実装。
class NoopAdsService implements AdsService {
  const NoopAdsService();

  @override
  bool get isAvailable => false;

  @override
  Future<bool> isPrivacyOptionsRequired() async => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> requestAttIfNeeded() async {}

  @override
  Future<void> showPrivacyOptionsForm() async {}

  @override
  Future<Widget?> createBanner({required double width}) async => null;

  @override
  Future<RewardedAdOutcome> showRewarded({required String sessionId}) async =>
      RewardedAdOutcome.unavailable;

  @override
  Future<void> disposeAllAds() async {}
}
