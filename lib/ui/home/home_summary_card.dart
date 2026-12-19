/// 今日の進み具合の輪と、家事がまだないときの案内。
library;

import 'package:flutter/material.dart';

import '../../domain/agenda.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// 今日のすすみ具合。
class HomeSummaryCard extends StatelessWidget {
  const HomeSummaryCard({
    super.key,
    required this.today,
    required this.overdueCount,
  });
  final AgendaDay today;
  final int overdueCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final planned = today.items.where((o) => !o.isSkipped).toList();
    final total = planned.length;
    final done = planned.where((o) => o.isDone).length;
    final allDone = total > 0 && done == total;

    final background = allDone
        ? colors.celebrateContainer
        : scheme.primaryContainer;
    final foreground = allDone ? colors.onCelebrate : scheme.onPrimaryContainer;
    final accent = allDone ? colors.celebrate : scheme.primary;

    final String title;
    final String subtitle;
    if (total == 0) {
      title = '今日の予定はありません';
      subtitle = overdueCount > 0 ? 'やり忘れを片付けるチャンスです。' : 'ゆっくりすごしましょう。';
    } else if (allDone) {
      title = '今日のぶんは、ぜんぶ完了！';
      subtitle = '$total件おわりました。おつかれさまでした。';
    } else {
      title = 'のこり ${total - done}件';
      subtitle = done == 0 ? '今日は$total件あります。' : '$total件のうち、$done件おわりました。';
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: total == 0 ? 0 : done / total),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CircularProgressIndicator(
                    value: value,
                    strokeWidth: 7,
                    strokeCap: StrokeCap.round,
                    color: accent,
                    backgroundColor: foreground.withValues(alpha: 0.12),
                  ),
                ),
                Center(
                  child: allDone
                      ? Icon(Icons.celebration_rounded, color: accent, size: 28)
                      : Text(
                          total == 0 ? '0' : '$done/$total',
                          textScaler: TextScaler.noScaling,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: foreground,
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// まだ家事を1つも登録していないときの案内。
class HomeFirstStepsCard extends StatelessWidget {
  const HomeFirstStepsCard({super.key, required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: EmptyState(
          icon: Icons.checklist_rounded,
          title: 'まずは家事を登録しましょう',
          message:
              '「洗濯槽の掃除を毎月」「資源ゴミを第2・第4月曜」のように登録すると、'
              'やる日にここへ出てきます。',
          actions: [
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('家事を追加'),
            ),
          ],
        ),
      ),
    );
  }
}
