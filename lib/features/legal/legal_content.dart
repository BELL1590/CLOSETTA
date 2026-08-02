import '../../config/legal_config.dart';

/// 法務ドキュメントの種類（Phase PROD-5）。
enum LegalDoc { terms, privacy, tokushoho }

extension LegalDocX on LegalDoc {
  String get title => switch (this) {
        LegalDoc.terms => '利用規約',
        LegalDoc.privacy => 'プライバシーポリシー',
        LegalDoc.tokushoho => '特定商取引法に基づく表記',
      };

  /// 外部公開URL（空ならアプリ内下書きを表示）。
  String get externalUrl => switch (this) {
        LegalDoc.terms => LegalConfig.termsUrl,
        LegalDoc.privacy => LegalConfig.privacyUrl,
        LegalDoc.tokushoho => LegalConfig.tokushohoUrl,
      };

  /// アプリ内に表示する下書き本文。
  /// **正式文面へ差し替えやすいよう、本文はこの1箇所に集約している。**
  /// 公開URL（externalUrl）を設定した場合はそちらが正となる。
  String get draftBody => switch (this) {
        LegalDoc.terms => LegalContent.termsDraft,
        LegalDoc.privacy => LegalContent.privacyDraft,
        LegalDoc.tokushoho => LegalContent.tokushohoDraft,
      };

  /// 外部公開URLがある場合にアプリ内へ出す短い案内（本文の代わり）。
  /// 古い下書きを正式本文のように並べないための要約（UI-7 §18.1）。
  String get externalSummary => switch (this) {
        LegalDoc.terms => LegalContent.termsSummary,
        LegalDoc.privacy => LegalContent.privacySummary,
        LegalDoc.tokushoho => LegalContent.tokushohoSummary,
      };

  /// アプリ内本文に未入力プレースホルダーが残っているか（リリース検証用）。
  bool get hasPlaceholder => LegalContent.hasPlaceholder(draftBody);
}

/// 法務本文（下書き）。正式版に差し替える際はこのクラスの文字列だけを更新する。
/// 公開URLを設定した場合はアプリ内では要約＋「ブラウザで開く」導線になる。
class LegalContent {
  static const String draftNotice = '※ これは公開前の下書きです。正式版の公開後に差し替えられます。';

  /// 外部公開URLがある場合の案内文（UI-7 §18.1）。
  static const String externalNotice = '最新版は公式ページで確認できます';

  /// 外部公開URLがある場合にアプリ内へ出す要約。
  /// **正式文面そのものではない**ため、断定的な条項は書かない。
  static const String termsSummary = 'CLOSETTA の利用条件を定めた文書です。'
      'アカウントの管理、禁止事項、登録データの取り扱い、AI提案の位置づけ、'
      '免責、規約の変更などを記載しています。';
  static const String privacySummary = '取得する情報とその利用目的、第三者提供、画像の取り扱い、'
      '広告・計測、データの保存と削除について記載しています。';
  static const String tokushohoSummary = '販売事業者・運営責任者・販売価格・支払方法・'
      '役務の提供時期・解約や返金の取り扱いについて記載しています。';

  /// 未入力のまま残してはいけないプレースホルダー（リリース検証用・§19）。
  static const List<String> placeholderMarkers = [
    '（正式名称を記載）',
    '（氏名を記載）',
    '（メールアドレスを記載）',
    'TODO',
  ];

  /// 本文にプレースホルダー・下書き表示が残っているか。
  static bool hasPlaceholder(String body) {
    if (body.contains(draftNotice)) return true;
    return placeholderMarkers.any(body.contains);
  }

  static const String termsDraft = '''
第1条（適用）
本規約は、CLOSETTA（以下「本アプリ」）の提供する一切のサービスの利用条件を定めるものです。ユーザーは本規約に同意のうえ本アプリを利用するものとします。

第2条（アカウント）
ユーザーは自己の責任においてアカウントを管理します。第三者による不正利用について運営者は責任を負いません。

第3条（禁止事項）
法令または公序良俗に違反する行為、本アプリの運営を妨害する行為、他者の権利を侵害する行為を禁止します。

第4条（データの取り扱い）
ユーザーが登録した服・画像・購入予定メモ等のデータは、本アプリの機能提供のために利用されます。詳細はプライバシーポリシーに従います。

第5条（AI提案について）
AIによるコーデ提案は登録済みアイテムのみを用いた参考情報であり、その正確性・有用性を保証するものではありません。

第6条（免責）
本アプリは現状有姿で提供され、特定目的への適合性等を保証しません。運営者は、ユーザーに生じた損害について、法令で認められる範囲で責任を負いません。

第7条（規約の変更）
運営者は必要に応じて本規約を変更できます。変更後の規約は本アプリ内に表示した時点で効力を生じます。

第8条（準拠法・裁判管轄）
本規約は日本法に準拠し、本アプリに関する紛争は運営者の所在地を管轄する裁判所を専属的合意管轄とします。
''';

  static const String privacyDraft = '''
1. 取得する情報
・アカウント情報（メールアドレス等）
・ユーザーが登録した服・画像・購入予定メモ・着用記録
・地域設定（市区町村・おおよその緯度経度）※ 正確な住所は保存しません
・利用状況の統計情報、端末のプッシュ通知トークン

2. 利用目的
・本アプリの機能提供（AIコーデ提案・天気連動・利用状況の可視化など）
・お知らせ・重要な通知の配信
・不正利用の防止、品質改善

3. 第三者提供
法令に基づく場合を除き、本人の同意なく個人データを第三者へ提供しません。AI処理はサーバー（Supabase Edge Functions 経由）で行い、APIキーは端末に保持しません。

4. 画像について
画像は服・小物の記録目的にのみ利用します。顔写真診断は行いません。位置情報（EXIF）は削除したうえで保存します。

5. 広告・計測
無料プランでは広告（AdMob）を表示する場合があります。広告のパーソナライズには同意（UMP / ATT）に従います。

6. データの保存と削除
ユーザーはアプリ内からアカウントを削除できます。削除するとアカウント・プロフィール・画像・関連データ・プッシュ通知トークンは削除されます。

7. お問い合わせ
本ポリシーに関するお問い合わせは、アプリ内の「お問い合わせ」からご連絡ください。
''';

  static const String tokushohoDraft = '''
販売事業者：（正式名称を記載）
運営責任者：（氏名を記載）
所在地：（請求があれば遅滞なく開示します）
連絡先：（メールアドレス／アプリ内お問い合わせ）

販売価格：各プランの購入画面に表示する価格（税込）
対価以外に必要な費用：通信料はユーザー負担
支払方法：Apple App Store / Google Play の課金
支払時期：購入手続完了時
役務の提供時期：決済完了後ただちに利用可能
サブスクリプションの自動更新：期間満了前に各ストアの設定から解約可能
解約・返金：各ストアのポリシーに従います
動作環境：iOS / Android の対応バージョン
''';
}
