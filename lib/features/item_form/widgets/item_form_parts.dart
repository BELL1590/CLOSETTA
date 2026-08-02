import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';

/// Phase UI-3：登録・編集フォームの共通パーツ（固定ブランド）。

/// セクション見出し（タイトル＋任意の補足）とその中身。
///
/// 長いフォームでも現在位置が分かるよう、見出しと余白を明確にする。
class ItemFormSection extends StatelessWidget {
  const ItemFormSection({
    super.key,
    required this.title,
    required this.child,
    this.description,
  });

  final String title;
  final String? description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: ClosettaBrand.textPrimary,
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: 4),
          Text(
            description!,
            style: const TextStyle(
                fontSize: 12, height: 1.4, color: ClosettaBrand.textSecondary),
          ),
        ],
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

/// ピル型の選択チップ（選択状態を Semantics へ含める・タップ領域44px以上）。
class ClosettaOptionChip extends StatelessWidget {
  const ClosettaOptionChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? ClosettaBrand.primary : ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : ClosettaBrand.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 折り返しの選択チップ群（複数選択・単一選択の両方に使う）。
class ClosettaOptionChips extends StatelessWidget {
  const ClosettaOptionChips({
    super.key,
    required this.options,
    required this.isSelected,
    required this.onTap,
  });

  final List<String> options;
  final bool Function(String option) isSelected;
  final void Function(String option) onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          ClosettaOptionChip(
            label: o,
            selected: isSelected(o),
            onTap: () => onTap(o),
          ),
      ],
    );
  }
}

/// ラベル付きテキスト入力（角丸16・白背景は ThemeData 側で統一済み）。
class ItemFormField extends StatelessWidget {
  const ItemFormField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.prefixText,
    this.textInputAction,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? prefixText;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        TextField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textInputAction: textInputAction,
          style: const TextStyle(color: ClosettaBrand.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefixText,
          ),
        ),
      ],
    );
  }
}

/// 画面下部に固定する保存エリア（SafeArea・キーボードを避ける）。
class ClosettaFormBottomBar extends StatelessWidget {
  const ClosettaFormBottomBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.stageMessage,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  /// 保存段階の表示（保存中のみ）。
  final String? stageMessage;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final stage = stageMessage;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ClosettaBrand.surface,
        border: Border(top: BorderSide(color: ClosettaBrand.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          // キーボード表示時も保存ボタンが隠れないようにする。
          padding: EdgeInsets.fromLTRB(
              20, 12, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading && stage != null && stage.isNotEmpty) ...[
                Text(
                  stage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12, color: ClosettaBrand.textSecondary),
                ),
                const SizedBox(height: 8),
              ],
              Semantics(
                button: true,
                label: semanticsLabel ?? label,
                child: FilledButton(
                  onPressed: loading ? null : onPressed,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: const StadiumBorder(),
                  ),
                  child: loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(label,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// フォーム・詳細で共通のシンプルなヘッダー（背景と地続き・影なし）。
class ClosettaScreenHeader extends StatelessWidget {
  const ClosettaScreenHeader({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
            color: ClosettaBrand.textPrimary,
            tooltip: '戻る',
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ClosettaBrand.textPrimary,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 危険操作（削除）用のボタン。
class ClosettaDangerButton extends StatelessWidget {
  const ClosettaDangerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.semanticsLabel,
  });

  static const Color danger = Color(0xFFB3261E);

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: danger,
          side: const BorderSide(color: danger),
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius:
                BorderRadius.circular(DesignTokens.brand.buttonRadius),
          ),
        ),
        child: loading
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: danger),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(label,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
      ),
    );
  }
}
