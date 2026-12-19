/// 日ごとの見出し（＋・のこり件数・一括完了・一括スキップ）と、家事の並ぶ枠。
library;

import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import 'occurrence_tile.dart';

class HomeDayHeader extends StatelessWidget {
  const HomeDayHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.icon,
    this.color,
    this.emphasized = false,
    this.compact = false,
    this.onAdd,
    this.onCompleteAll,
    this.onSkipAll,
  });

  final String title;
  final String? subtitle;
  final String? trailing;
  final IconData? icon;
  final Color? color;
  final bool emphasized;

  /// 予定のない日は、行間を詰めて控えめに出す。
  final bool compact;

  /// 日付の左の「＋」（その日を指定して家事を追加）。
  final VoidCallback? onAdd;

  /// 見出しの下の行の「一括完了」。
  final VoidCallback? onCompleteAll;

  /// 「一括完了」の右の「一括スキップ」。
  final VoidCallback? onSkipAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleColor =
        color ?? (compact ? scheme.onSurfaceVariant : scheme.onSurface);
    Widget bulkButton({
      required String label,
      required String tooltip,
      required IconData icon,
      required VoidCallback onPressed,
      required Color tint,
    }) => Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 36),
          foregroundColor: tint,
          side: BorderSide(color: tint.withValues(alpha: 0.5)),
          textStyle: theme.textTheme.labelMedium,
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
      ),
    );

    final heading = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (onAdd != null) ...[
          IconButton.filledTonal(
            tooltip: 'この日に家事を追加',
            visualDensity: VisualDensity.compact,
            iconSize: 20,
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 4),
        ],
        if (icon != null) ...[
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text.rich(
            TextSpan(
              text: title,
              style:
                  (emphasized
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.titleMedium)
                      ?.copyWith(color: titleColor),
              children: [
                if (subtitle != null)
                  TextSpan(
                    text: '  $subtitle',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Text(
            trailing!,
            style: theme.textTheme.labelMedium?.copyWith(
              color: color ?? scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        onAdd == null ? 6 : 0,
        compact ? 12 : 18,
        2,
        compact ? 4 : 6,
      ),
      child: onCompleteAll == null && onSkipAll == null
          ? heading
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                const SizedBox(height: 2),
                // 2つ並べると見出しの行に入りきらないので、ボタンは下の行に右寄せで置く。
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (onCompleteAll != null)
                      bulkButton(
                        label: '一括完了',
                        tooltip: 'まだの家事をまとめて完了にする',
                        icon: Icons.done_all_rounded,
                        onPressed: onCompleteAll!,
                        tint: color ?? scheme.primary,
                      ),
                    if (onSkipAll != null)
                      bulkButton(
                        label: '一括スキップ',
                        tooltip: 'まだの家事をまとめてスキップする',
                        icon: Icons.redo_rounded,
                        onPressed: onSkipAll!,
                        tint: scheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// 1日分のやることをまとめたカード。[onAdd] があれば、いちばん下に「家事を追加」。
class HomeItemsCard extends StatelessWidget {
  const HomeItemsCard({
    super.key,
    required this.items,
    this.borderColor,
    this.onAdd,
  });
  final List<Occurrence> items;
  final Color? borderColor;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderColor ?? scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(indent: 96),
            OccurrenceTile(items[i], key: ValueKey(items[i].key)),
          ],
          if (onAdd != null) ...[
            if (items.isNotEmpty) const Divider(),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                child: TextButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('家事を追加'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
