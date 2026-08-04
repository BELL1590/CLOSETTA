import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/legal_config.dart';
import '../../../config/legal_env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../core/router/route_names.dart';
import '../../../domain/services/faq_service.dart';
import '../../faq/providers/faq_providers.dart';
import '../../item_form/widgets/item_form_parts.dart';

/// お問い合わせ導線（Phase PROD-5 / 固定ブランド化は Phase UI-7 §22 /
/// アプリ内問い合わせとの併用は Phase OPS-3 §13.2）。
///
/// - まず FAQ の候補を出し、解決できる場合は問い合わせ前に解決してもらう
/// - アプリ内問い合わせ（OPS-3）へ進める
/// - **メール導線は残す**。Backend 未設定・通信失敗でも必ず使える最終手段
/// - 本文へ自動で入れるのはアプリ名・バージョン・OS のみ
///   （user ID・メール・Token・端末識別子は付与しない。送信前に編集できる）
/// - WebView は使わず OS の標準アプリ（メール / ブラウザ）で開く
class ContactScreen extends ConsumerStatefulWidget {
  const ContactScreen({super.key});

  static const mailButtonKey = Key('contactMailButton');
  static const formButtonKey = Key('contactFormButton');
  static const copyEmailKey = Key('contactCopyEmail');

  /// アプリ内問い合わせ（OPS-3）への導線。
  static const inAppButtonKey = Key('contactInAppButton');
  static const historyButtonKey = Key('contactHistoryButton');
  static const faqSearchKey = Key('contactFaqSearch');

  /// mailto の本文（返信に役立つ最小情報のみ）。
  static String mailBody(String platform) => '\n\n----------\n'
      'アプリ: ${AppConstants.appName} v${AppConstants.appVersion}\n'
      'OS: $platform\n'
      '（お問い合わせ内容を上に記入してください）';

  static const String mailSubject = 'CLOSETTA お問い合わせ';

  @override
  ConsumerState<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends ConsumerState<ContactScreen> {
  final _faqQueryController = TextEditingController();
  String _faqQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(faqControllerProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _faqQueryController.dispose();
    super.dispose();
  }

  Future<void> _sendMail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final email = LegalConfig.contactEmail;
    // 不正・未設定のアドレスでは mailto を実行しない（§22）。
    if (!LegalEnv.isValidContactEmail(email)) {
      messenger
          .showSnackBar(const SnackBar(content: Text('お問い合わせ先が設定されていません')));
      return;
    }
    final platform =
        Theme.of(context).platform == TargetPlatform.iOS ? 'iOS' : 'Android';
    final uri = Uri(
      scheme: 'mailto',
      path: email,
      // subject / body は Uri が安全にエンコードする。
      queryParameters: {
        'subject': ContactScreen.mailSubject,
        'body': ContactScreen.mailBody(platform),
      },
    );
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger
            .showSnackBar(const SnackBar(content: Text('メールアプリを開けませんでした')));
      }
    } catch (e) {
      debugPrint('[contact] mailto failed type=${e.runtimeType}');
      messenger.showSnackBar(const SnackBar(content: Text('メールアプリを開けませんでした')));
    }
  }

  Future<void> _openForm(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(LegalConfig.contactFormUrl);
    // https のみ（LegalEnv 側で検証済みだが二重に守る）。
    if (uri == null || !uri.isScheme('https')) {
      messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
      }
    } catch (e) {
      debugPrint('[contact] open form failed type=${e.runtimeType}');
      messenger.showSnackBar(const SnackBar(content: Text('ページを開けませんでした')));
    }
  }

  Future<void> _copyEmail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: LegalConfig.contactEmail));
    messenger.showSnackBar(const SnackBar(content: Text('送信先をコピーしました')));
  }

  /// 入力キーワードに合う FAQ を最大3件だけ出す。
  /// 取得できていなくても（同梱 FAQ すら無くても）問い合わせ導線は残る。
  List<Widget> _faqSuggestions() {
    final query = _faqQuery.trim();
    if (query.isEmpty) return const [];
    final snapshot = ref.watch(faqControllerProvider).snapshot;
    final visible = FaqService.visibleArticles(
      snapshot,
      platform: FaqService.currentPlatform(),
      plan: 'free',
      appVersion: AppConstants.appVersion,
    );
    final matches = FaqService.search(visible, query).take(3).toList();
    if (matches.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '該当する質問が見つかりませんでした。',
            style: TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary),
          ),
        ),
      ];
    }
    return [
      for (final article in matches)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => context.push(
                RouteNames.faqDetail,
                extra: article,
              ),
              child: Text(
                article.title,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hasForm = LegalConfig.contactFormUrl.isNotEmpty;
    final email = LegalConfig.contactEmail;
    final platform =
        Theme.of(context).platform == TargetPlatform.iOS ? 'iOS' : 'Android';

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'お問い合わせ',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  8,
                  DesignTokens.brand.screenPadding,
                  32,
                ),
                children: [
                  // 1) まず FAQ を検索して自己解決できるようにする（OPS-3 §13.2）。
                  ItemFormSection(
                    title: 'まずFAQを検索',
                    description: 'よくある質問で解決できる場合があります。',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: ContactScreen.faqSearchKey,
                          controller: _faqQueryController,
                          textInputAction: TextInputAction.search,
                          decoration: const InputDecoration(
                            hintText: 'キーワードで検索',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (value) =>
                              setState(() => _faqQuery = value),
                        ),
                        const SizedBox(height: 8),
                        ..._faqSuggestions(),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => context.push(RouteNames.faq),
                            child: const Text('よくある質問をすべて見る'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2) アプリ内問い合わせ（OPS-3）。
                  AppCard(
                    padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                    child: const Text(
                      '解決しない場合は、アプリ内から、またはメールでご連絡ください。',
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.7,
                          color: ClosettaBrand.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ClosettaPrimaryButton(
                    key: ContactScreen.inAppButtonKey,
                    label: 'アプリ内で問い合わせる',
                    icon: Icons.chat_bubble_outline,
                    onPressed: () => context.push(RouteNames.supportTicketNew),
                  ),
                  const SizedBox(height: 12),
                  ClosettaSecondaryButton(
                    key: ContactScreen.historyButtonKey,
                    label: 'お問い合わせ履歴を見る',
                    icon: Icons.history,
                    onPressed: () => context.push(RouteNames.supportTickets),
                  ),
                  const SizedBox(height: 24),

                  // 3) メール導線（最終手段）。Backend 未設定・通信失敗でも使える。
                  ClosettaPrimaryButton(
                    key: ContactScreen.mailButtonKey,
                    label: 'メールで問い合わせる',
                    icon: Icons.mail_outline,
                    onPressed: () => _sendMail(context),
                  ),
                  const SizedBox(height: 12),
                  // メールアプリを開けない場合のために送信先を明示し、コピーできるようにする。
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('送信先',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: ClosettaBrand.textSecondary)),
                              const SizedBox(height: 2),
                              SelectableText(
                                email,
                                style: const TextStyle(
                                    fontSize: 13,
                                    color: ClosettaBrand.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: ContactScreen.copyEmailKey,
                          onPressed: () => _copyEmail(context),
                          icon: const Icon(Icons.copy_outlined, size: 20),
                          color: ClosettaBrand.textSecondary,
                          tooltip: '送信先をコピー',
                        ),
                      ],
                    ),
                  ),
                  if (hasForm) ...[
                    const SizedBox(height: 12),
                    ClosettaSecondaryButton(
                      key: ContactScreen.formButtonKey,
                      label: '問い合わせフォームを開く',
                      icon: Icons.open_in_new,
                      onPressed: () => _openForm(context),
                    ),
                  ],
                  const SizedBox(height: 24),
                  ItemFormSection(
                    title: '送信時に含まれる情報',
                    description: 'メール本文の雛形に、以下だけを記載します。送信前に編集できます。',
                    child: AppCard(
                      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                      child: Text(
                        'アプリ: ${AppConstants.appName} '
                        'v${AppConstants.appVersion}\nOS: $platform',
                        style: const TextStyle(
                            fontSize: 13,
                            height: 1.7,
                            color: ClosettaBrand.textPrimary),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '※ アカウントやデータに関するお問い合わせの際は、'
                    'ご登録のメールアドレスからお送りいただくとスムーズです。',
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.7,
                        color: ClosettaBrand.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
