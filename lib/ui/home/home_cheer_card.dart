/// 「がんばり」枠。
library;

import 'package:flutter/material.dart';

import '../../domain/report.dart';
import '../messages/messages.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/store_scope.dart';

/// ホームの「がんばり」枠: 今日家事をした人、この1週間で1番がんばった人、メッセージ。
class HomeCheerCard extends StatelessWidget {
  const HomeCheerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final today = store.todayDoneCounts;
    final week = store.weekDoneCounts;
    final top = week.isEmpty
        ? const <MemberCount>[]
        : week.where((c) => c.count == week.first.count).toList();

    Widget countRow(MemberCount c, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          MemberAvatar(c.member, size: strong ? 28 : 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${c.member.name}さん',
              style: strong
                  ? theme.textTheme.titleMedium
                  : theme.textTheme.bodyLarge,
            ),
          ),
          Text(
            '${c.count}件',
            style:
                (strong
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.labelLarge)
                    ?.copyWith(color: strong ? colors.celebrate : null),
          ),
        ],
      ),
    );

    final expanded = store.homeCheerExpanded;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 見出しの行をタップすると、開いたり折りたたんだりできる。
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: () => store.setHomeCheerExpanded(!expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.volunteer_activism_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('がんばり', style: theme.textTheme.titleMedium),
                    ),
                    if (!expanded && today.isNotEmpty) ...[
                      for (final c in today.take(4))
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: MemberAvatar(c.member, size: 22),
                        ),
                      const SizedBox(width: 6),
                    ],
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.expand_more_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !expanded
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '今日',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        if (today.isEmpty)
                          Text(
                            '今日はまだ記録がありません。',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          )
                        else
                          for (final c in today) countRow(c),
                        if (top.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'この1週間で1番家事をがんばった人',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          for (final c in top) countRow(c, strong: true),
                          const SizedBox(height: 4),
                          Text(
                            'がんばりました！おつかれさま！ありがとう！',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.celebrate,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.tonalIcon(
                            onPressed: () => showSendMessageSheet(context),
                            icon: const Icon(Icons.mail_rounded, size: 18),
                            label: const Text('メッセージを送る'),
                          ),
                        ),
                        if (store.recentMessages.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const RecentMessages(),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
