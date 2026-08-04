import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/support_ticket.dart';
import '../../../data/repositories/support_ticket_repository.dart';
import '../../../domain/services/faq_service.dart';
import '../../../domain/services/push/installation_id_store.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart' show ClosettaScreenHeader;
import '../providers/support_providers.dart';

/// アプリ内問い合わせの作成（Phase OPS-3 §13.3）。
///
/// 自動で送る情報はアプリVersion / OS / locale / installation_id / 認証状態のみ。
/// **Push Token・JWT・服画像・位置情報・登録アイテム・AI入力は送らない。**
class SupportTicketFormScreen extends ConsumerStatefulWidget {
  const SupportTicketFormScreen({super.key, this.isAuthenticated = true});

  final bool isAuthenticated;

  static const submitKey = Key('supportTicketSubmit');
  static const subjectKey = Key('supportTicketSubject');
  static const messageKey = Key('supportTicketMessage');
  static const emailKey = Key('supportTicketEmail');

  @override
  ConsumerState<SupportTicketFormScreen> createState() =>
      _SupportTicketFormScreenState();
}

class _SupportTicketFormScreenState
    extends ConsumerState<SupportTicketFormScreen> {
  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  final _emailController = TextEditingController();

  TicketCategory _category = TicketCategory.other;
  bool _submitting = false;
  String? _error;
  final Map<String, String> _fieldErrors = {};

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  bool _validate() {
    _fieldErrors.clear();
    final subject = _subjectController.text.trim();
    final message = _messageController.text.trim();
    final email = _emailController.text.trim();

    if (subject.isEmpty) {
      _fieldErrors['subject'] = '件名を入力してください。';
    } else if (subject.length > SupportTicketRepository.maxSubjectLength) {
      _fieldErrors['subject'] =
          '件名は${SupportTicketRepository.maxSubjectLength}文字以内で入力してください。';
    }
    if (message.isEmpty) {
      _fieldErrors['message'] = 'お問い合わせ内容を入力してください。';
    } else if (message.length > SupportTicketRepository.maxBodyLength) {
      _fieldErrors['message'] =
          '内容は${SupportTicketRepository.maxBodyLength}文字以内で入力してください。';
    }
    if (!widget.isAuthenticated) {
      if (email.isEmpty) {
        _fieldErrors['email'] = '返信先のメールアドレスを入力してください。';
      } else if (!RegExp(r'^[^@\s]{1,64}@[^@\s]{1,190}\.[A-Za-z]{2,}$')
          .hasMatch(email)) {
        _fieldErrors['email'] = 'メールアドレスの形式が正しくありません。';
      }
    }
    setState(() {});
    return _fieldErrors.isEmpty;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!_validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final installationId = await const InstallationIdStore().getOrCreate();
      final platform = FaqService.currentPlatform();
      final created = await ref.read(supportTicketRepositoryProvider).create(
            category: _category,
            subject: _subjectController.text,
            message: _messageController.text,
            installationId: installationId,
            contactEmail: _emailController.text.trim().isEmpty
                ? null
                : _emailController.text.trim(),
            platform:
                (platform == 'android' || platform == 'ios') ? platform : null,
            appVersion: AppConstants.appVersion,
          );
      if (!mounted) return;
      if (created == null) {
        // 失敗しても FAQ・メール導線は使える状態を保つ。
        setState(() => _error = '送信できませんでした。'
            'お手数ですが、メールでのお問い合わせもご利用ください。');
        return;
      }
      ref.invalidate(myTicketsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('受付番号 ${created.publicId} で受け付けました')),
      );
      context.pushReplacement(
        RouteNames.supportTicketDetail,
        extra: created.publicId,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: 'アプリ内で問い合わせる',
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
                  const _Label('お問い合わせの種類'),
                  DropdownButtonFormField<TicketCategory>(
                    initialValue: _category,
                    items: [
                      for (final category in TicketCategory.values)
                        DropdownMenuItem(
                          value: category,
                          child: Text(category.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                  const SizedBox(height: 16),
                  _Label(
                    '件名（${_subjectController.text.trim().length} / '
                    '${SupportTicketRepository.maxSubjectLength}）',
                  ),
                  TextField(
                    key: SupportTicketFormScreen.subjectKey,
                    controller: _subjectController,
                    maxLength: SupportTicketRepository.maxSubjectLength,
                    decoration: InputDecoration(
                      hintText: '例：アイテムを登録できません',
                      errorText: _fieldErrors['subject'],
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  _Label(
                    'お問い合わせ内容（${_messageController.text.trim().length} / '
                    '${SupportTicketRepository.maxBodyLength}）',
                  ),
                  TextField(
                    key: SupportTicketFormScreen.messageKey,
                    controller: _messageController,
                    maxLines: 8,
                    maxLength: SupportTicketRepository.maxBodyLength,
                    decoration: InputDecoration(
                      hintText: 'いつ・どの画面で・どのような操作をしたときに'
                          '起きたかをお書きください。',
                      errorText: _fieldErrors['message'],
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  if (!widget.isAuthenticated) ...[
                    const _Label('返信先メールアドレス'),
                    TextField(
                      key: SupportTicketFormScreen.emailKey,
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: 'example@example.com',
                        errorText: _fieldErrors['email'],
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 16),
                  ],
                  AppCard(
                    padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '一緒に送られる情報',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ClosettaBrand.textPrimary,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'アプリのバージョン・OS・言語設定・端末を識別するための'
                          'ランダムなIDを一緒に送ります。\n'
                          '登録した服の画像・アイテム一覧・位置情報は送信しません。',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.7,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'パスワードなどの秘密の情報は書かないでください。',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.7,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    AppCard(
                      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.7,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  ClosettaPrimaryButton(
                    key: SupportTicketFormScreen.submitKey,
                    label: _submitting ? '送信しています…' : '送信する',
                    icon: Icons.send_outlined,
                    onPressed: _submitting ? null : _submit,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => context.push(RouteNames.contact),
                    child: const Text('メールで問い合わせる'),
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

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: ClosettaBrand.textPrimary,
        ),
      ),
    );
  }
}
