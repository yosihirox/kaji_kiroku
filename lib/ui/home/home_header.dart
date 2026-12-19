/// ホームのいちばん上（日付と使う人）と、日付えらび、さかのぼり中の帯。
library;

import 'package:flutter/material.dart';

import '../../domain/dates.dart';
import '../widgets/common.dart';
import '../widgets/store_scope.dart';

/// 日付と、この端末を使っている人の切り替え。日付をタップするとカレンダーが開く。
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.date, required this.onPickDate});
  final DateTime date;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final me = store.currentMember;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: 'カレンダーで日付をえらぶ',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onPickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_month_rounded,
                          size: 28,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            formatDateLong(date),
                            style: theme.textTheme.headlineMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Tooltip(
          message: '使う人を切り替える',
          child: Material(
            color: scheme.surface,
            shape: StadiumBorder(
              side: BorderSide(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _switchMember(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 5, 10, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MemberAvatar(me, size: 30),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Text(
                        me?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _switchMember(BuildContext context) {
    showAppSheet<void>(
      context,
      builder: (context) {
        final store = context.store;
        final theme = Theme.of(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('いま使っているのは？', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '丸をタップして完了したとき、この人がやったことになります。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final m in store.members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: MemberAvatar(m, size: 40),
                title: Text(m.name, style: theme.textTheme.titleMedium),
                trailing: m.id == store.currentMemberId
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: theme.colorScheme.primary,
                      )
                    : null,
                onTap: () {
                  store.setCurrentMember(m.id);
                  Navigator.pop(context);
                },
              ),
          ],
        );
      },
    );
  }
}

/// カレンダーで1日えらぶ。「決定」で決まり、外をタップすると何も変えずに閉じる。
Future<DateTime?> showDayPicker(
  BuildContext context, {
  required DateTime initial,
}) {
  final today = context.readStore.today;
  final first = DateTime(today.year - 3, 1, 1);
  final last = DateTime(today.year + 1, 12, 31);
  var selected = initial.isBefore(first) || initial.isAfter(last)
      ? today
      : initial;
  return showDialog<DateTime>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      return Dialog(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('見たい日をえらぶ', style: theme.textTheme.titleMedium),
                SizedBox(
                  width: 320,
                  child: CalendarDatePicker(
                    initialDate: selected,
                    firstDate: first,
                    lastDate: last,
                    currentDate: today,
                    onDateChanged: (d) => selected = d,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, selected),
                      child: const Text('決定'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 今日以外の日を見ているときの案内と「今日に戻る」。
class HomePastDayBanner extends StatelessWidget {
  const HomePastDayBanner({
    super.key,
    required this.date,
    required this.today,
    required this.onBack,
  });
  final DateTime date;
  final DateTime today;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, color: scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${formatDate(date)}の家事を見ています',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
          TextButton(onPressed: onBack, child: const Text('今日に戻る')),
        ],
      ),
    );
  }
}
