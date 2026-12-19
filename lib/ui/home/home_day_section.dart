/// 日ごとの見出し（＋・のこり件数・一括完了）と、家事の並ぶ枠。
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

  /// 「のこり○件」の右の「一括完了」。
  final VoidCallback? onCompleteAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleColor =
        color ?? (compact ? scheme.onSurfaceVariant : scheme.onSurface);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        onAdd == null ? 6 : 0,
        compact ? 12 : 18,
        2,
        compact ? 4 : 6,
      ),
      child: Row(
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
          if (onCompleteAll != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'まだの家事をまとめて完了にする',
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                  foregroundColor: color ?? scheme.primary,
                  side: BorderSide(
                    color: (color ?? scheme.primary).withValues(alpha: 0.5),
                  ),
                  textStyle: theme.textTheme.labelMedium,
                ),
                onPressed: onCompleteAll,
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: const Text('一括完了'),
              ),
            ),
          ],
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
