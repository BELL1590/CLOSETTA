import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../item_form/widgets/item_form_parts.dart';

/// Phase UI-7 §4：設定画面の共通部品（固定ブランド）。
///
/// 白い大カードを大量に並べず「セクション見出し＋グループカード」で整理する。
/// 画面側で色を直接指定しない（すべて [ClosettaBrand] から導出する）。

/// セクション見出し＋グループカード。
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.description,
  });

  final String title;
  final String? description;

  /// グループカードの中身（[SettingsTile] などを並べる）。
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textSecondary,
                  ),
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: 2),
                Text(
                  description!,
                  style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: ClosettaBrand.textSecondary),
                ),
              ],
            ],
          ),
        ),
        SettingsGroupCard(children: children),
      ],
    );
  }
}

/// 複数のタイルを1枚にまとめるカード（間に細い区切り線を入れる）。
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(const Divider(
          height: 1,
          thickness: 1,
          color: ClosettaBrand.border,
          indent: 16,
          endIndent: 16,
        ));
      }
      rows.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        border: Border.all(color: ClosettaBrand.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }
}

/// 設定の1行（左アイコン・タイトル・説明・右ラベル・chevron）。
///
/// タップ領域は48px以上。長文は2行＋ellipsis。読み込み中は小さなspinner。
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.trailingLabel,
    this.onTap,
    this.loading = false,
    this.enabled = true,
    this.semanticsLabel,
    this.danger = false,
    this.badgeLabel,
  });

  final IconData icon;
  final String title;
  final String? description;

  /// 未読などの件数バッジ（Phase OPS-3.1）。
  /// 0 件・取得失敗のときは null を渡して**表示しない**。
  final String? badgeLabel;

  /// 右側の状態ラベル（例: 「オン」「未設定」）。
  final String? trailingLabel;
  final VoidCallback? onTap;

  /// 右側に spinner を出す（保存中・取得中）。
  final bool loading;
  final bool enabled;
  final String? semanticsLabel;

  /// 危険操作（アカウント削除など）。色だけでなくラベルでも示す。
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final tappable = enabled && !loading && onTap != null;
    final fg = danger ? ClosettaDangerButton.danger : ClosettaBrand.textPrimary;
    final iconColor =
        danger ? ClosettaDangerButton.danger : ClosettaBrand.primary;
    final iconBg = danger
        ? ClosettaDangerButton.danger.withValues(alpha: 0.08)
        : ClosettaBrand.primarySoft;

    return Semantics(
      button: onTap != null,
      enabled: tappable,
      label: semanticsLabel ??
          [
            title,
            // 色や丸バッジだけに頼らず、読み上げにも件数を出す。
            if (badgeLabel != null && badgeLabel!.isNotEmpty)
              '未読 $badgeLabel 件',
            if (trailingLabel != null) trailingLabel!,
          ].join('、'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: tappable ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.5,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius:
                          BorderRadius.circular(DesignTokens.smallRadius),
                    ),
                    child: Icon(icon, size: 20, color: iconColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                        if (description != null && description!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            description!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: ClosettaBrand.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (badgeLabel != null && badgeLabel!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: ClosettaBrand.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeLabel!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (trailingLabel != null && !loading) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        trailingLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ClosettaBrand.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  if (loading) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: ClosettaBrand.primary),
                    ),
                  ],
                  if (onTap != null && !loading) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right,
                        size: 20, color: ClosettaBrand.textSecondary),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// スイッチ付きの設定行（状態は Semantics へも渡す）。
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.description,
  });

  final IconData icon;
  final String title;
  final String? description;
  final bool value;

  /// null なら操作不可（Master OFF・保存中など）。値は保持したまま無効表示にする。
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      label: '$title、${value ? 'オン' : 'オフ'}',
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            // 行全体をタップ領域にする（スイッチだけを狙わせない）。
            onTap: enabled ? () => onChanged!(!value) : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ClosettaBrand.primarySoft,
                      borderRadius:
                          BorderRadius.circular(DesignTokens.smallRadius),
                    ),
                    child: Icon(icon, size: 20, color: ClosettaBrand.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            color: ClosettaBrand.textPrimary,
                          ),
                        ),
                        if (description != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            description!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: ClosettaBrand.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    value: value,
                    onChanged: onChanged,
                    activeThumbColor: Colors.white,
                    activeTrackColor: ClosettaBrand.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 設定トップ最上部のプロフィールカード。
class SettingsProfileCard extends StatelessWidget {
  const SettingsProfileCard({
    super.key,
    required this.displayName,
    required this.onTap,
    this.email,
    this.avatarUrl,
    this.isPremium = false,
    this.loading = false,
  });

  /// 未設定でも「あなた」で成立させる（呼び出し側で解決済みの値を渡す）。
  final String displayName;

  /// 取得できていないときは null（空文字を無理に出さない）。
  final String? email;
  final String? avatarUrl;
  final bool isPremium;
  final bool loading;
  final VoidCallback onTap;

  /// 頭文字（アバター未取得時のフォールバック）。
  static String initialOf(String name) {
    final t = name.trim();
    return t.isEmpty ? 'あ' : t.characters.first;
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      // 高さを固定してレイアウトのガタつきを防ぐ（§29）。
      return Container(
        height: 96,
        decoration: BoxDecoration(
          color: ClosettaBrand.surface,
          borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
          border: Border.all(color: ClosettaBrand.border),
        ),
        alignment: Alignment.center,
        child: const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
              strokeWidth: 2, color: ClosettaBrand.primary),
        ),
      );
    }

    return Semantics(
      button: true,
      label: [
        displayName,
        isPremium ? 'Premiumプラン' : '無料プラン',
        'プロフィールを編集',
      ].join('、'),
      child: Material(
        color: ClosettaBrand.surface,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius:
                  BorderRadius.circular(DesignTokens.brand.cardRadius),
              border: Border.all(color: ClosettaBrand.border),
            ),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _Avatar(url: avatarUrl, initial: initialOf(displayName)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      if (email != null && email!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          email!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: ClosettaBrand.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _PlanPill(isPremium: isPremium),
                          const SizedBox(width: 8),
                          const Flexible(
                            child: Text(
                              'プロフィールを編集',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: ClosettaBrand.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right,
                    size: 20, color: ClosettaBrand.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanPill extends StatelessWidget {
  const _PlanPill({required this.isPremium});

  final bool isPremium;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isPremium
            ? ClosettaBrand.primarySoft
            : ClosettaBrand.secondarySurface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isPremium ? 'Premium' : '無料',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color:
              isPremium ? ClosettaBrand.primary : ClosettaBrand.textSecondary,
        ),
      ),
    );
  }
}

/// アバター。URL が表示できない場合は頭文字へフォールバックする。
class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.initial});

  final String? url;
  final String initial;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 52,
      height: 52,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ClosettaBrand.primarySoft,
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: ClosettaBrand.primary,
        ),
      ),
    );

    final raw = url?.trim() ?? '';
    // https 以外（独自スキーム等）は読み込まない。
    final uri = Uri.tryParse(raw);
    if (raw.isEmpty || uri == null || !uri.isScheme('https')) return fallback;

    return ClipOval(
      child: Image.network(
        raw,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        // 取得失敗（403 / 期限切れ等）は頭文字へ静かにフォールバックする。
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

/// 危険操作の行（アカウント削除）。ログアウトとは視覚的に分ける。
class SettingsDangerTile extends StatelessWidget {
  const SettingsDangerTile({
    super.key,
    required this.title,
    required this.description,
    required this.onTap,
    this.loading = false,
  });

  final String title;
  final String description;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SettingsGroupCard(children: [
      SettingsTile(
        icon: Icons.delete_forever_outlined,
        title: title,
        description: description,
        onTap: onTap,
        loading: loading,
        danger: true,
        semanticsLabel: '$title、取り消せない危険な操作です',
      ),
    ]);
  }
}
