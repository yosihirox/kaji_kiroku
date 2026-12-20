import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/agenda.dart';
import '../../domain/dates.dart';
import '../../domain/home_filter.dart';
import '../chores/add_chore_sheet.dart';
import '../widgets/common.dart';
import '../widgets/store_scope.dart';
import 'filter_sheet.dart';
import 'home_filter_banner.dart';
import 'home_header.dart';
import 'home_summary_card.dart';
import 'home_day_section.dart';
import 'home_cheer_card.dart';
import 'quick_record_sheet.dart';

/// ホーム: やり忘れ → 今日 → 明日 … と1週間分の「やること」を並べる。
///
/// 右下の「絞り込み」で条件をえらぶと、合うものだけを出す。条件は保存しないので、
/// アプリを閉じると何も絞り込んでいない状態に戻る。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _onlyMine = false;

  /// カレンダーでえらんだ日。null なら今日からの1週間を出す。
  DateTime? _date;

  /// 絞り込みの条件。
  HomeFilter _filter = HomeFilter.none;

  Future<void> _pickDate(DateTime today) async {
    final picked = await showDayPicker(context, initial: _date ?? today);
    if (picked == null || !mounted) return;
    setState(() {
      _date = isSameDay(picked, today) ? null : picked;
      // カレンダーで日をえらんだら、絞り込みの期間はやめてその日を出す。
      if (_filter.hasPeriod) _filter = _filter.copyWith(clearPeriod: true);
    });
  }

  Future<void> _openFilter() async {
    final result = await showFilterSheet(context, _filter);
    if (result == null || !mounted) return;
    setState(() {
      _filter = result;
      if (result.hasPeriod) _date = null;
    });
  }

  /// その日（やり忘れ）のまだの分を、まとめて完了にする。
  Future<void> _completeAll(String label, List<Occurrence> items) async {
    final pending = items.where((o) => o.isPending).toList();
    if (pending.isEmpty) return;
    final store = context.readStore;
    final ok = await confirm(
      context,
      title: '$labelの${pending.length}件を、まとめて完了にしますか？',
      message:
          '${store.currentMember?.name ?? 'いま使っている人'}さんが'
          '今日（${formatDate(store.today)}）やったことになります。',
      action: '一括完了',
    );
    if (!ok || !mounted) return;
    HapticFeedback.lightImpact();
    final records = store.completeAll(pending);
    showNotice(
      context,
      '${records.length}件を完了にしました。おつかれさま！',
      actionLabel: '取り消す',
      onAction: () => store.undoRecords(records.map((r) => r.id)),
    );
  }

  /// その日（やり忘れ）のまだの分を、まとめてスキップする。
  Future<void> _skipAll(String label, List<Occurrence> items) async {
    final pending = items.where((o) => o.isPending).toList();
    if (pending.isEmpty) return;
    final store = context.readStore;
    final ok = await confirm(
      context,
      title: '$labelの${pending.length}件を、まとめてスキップしますか？',
      message: '今回はやらなかったことになります。次の予定はそのまま残ります。',
      action: '一括スキップ',
    );
    if (!ok || !mounted) return;
    HapticFeedback.lightImpact();
    final records = store.skipAll(pending);
    showNotice(
      context,
      '${records.length}件をスキップしました',
      actionLabel: '取り消す',
      onAction: () => store.undoRecords(records.map((r) => r.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final agenda = store.agenda;
    final me = store.currentMemberId;
    final filter = _filter;
    final filtering = filter.isActive;

    bool visible(Occurrence o) =>
        (!_onlyMine || isMine(o.chore, me) || o.record?.doneById == me) &&
        filter.matches(
          o,
          today: agenda.today,
          genreName: (id) => store.genreById(id).name,
        );
    AgendaDay only(AgendaDay d) =>
        AgendaDay(d.date, d.items.where(visible).toList());

    final overdue = agenda.overdue.where(visible).toList();
    final days = [for (final d in agenda.days) only(d)];
    final today = days.first;
    final hasChores = store.chores.isNotEmpty;
    final picked = filter.hasPeriod ? null : _date;
    final pickedDay = picked == null ? null : only(store.dayItems(picked));

    void addOn(DateTime date) => showAddChoreSheet(context, date: date);

    /// 1日分の見出しとカード。絞り込み中は、合うものがない日は出さない。
    List<Widget> daySection(
      AgendaDay day, {
      required String title,
      String? subtitle,
      bool emphasized = false,
    }) {
      if (filtering && day.items.isEmpty) return const [];
      final pending = day.pendingCount;
      return [
        HomeDayHeader(
          title: title,
          subtitle: subtitle,
          emphasized: emphasized,
          compact: day.items.isEmpty,
          onAdd: () => addOn(day.date),
          trailing: day.items.isEmpty
              ? '予定なし'
              : pending == 0
              ? 'ぜんぶ完了'
              : 'のこり$pending件',
          onCompleteAll: pending == 0
              ? null
              : () => _completeAll(
                  relativeDayLabel(day.date, agenda.today),
                  day.items,
                ),
          onSkipAll: pending == 0
              ? null
              : () => _skipAll(
                  relativeDayLabel(day.date, agenda.today),
                  day.items,
                ),
        ),
        HomeItemsCard(items: day.items, onAdd: () => addOn(day.date)),
      ];
    }

    final List<Widget> lists;
    if (filter.hasPeriod) {
      final sections = [
        for (final d in filter.periodDays)
          ...daySection(
            only(store.dayForFilter(d)),
            title: relativeDayLabel(d, agenda.today),
            subtitle: daysBetween(agenda.today, d).abs() <= 2
                ? formatDate(d)
                : null,
            emphasized: isSameDay(d, agenda.today),
          ),
      ];
      lists = sections.isEmpty ? [const HomeNoMatchCard()] : sections;
    } else if (pickedDay != null) {
      lists = [
        ...daySection(
          pickedDay,
          title: relativeDayLabel(pickedDay.date, agenda.today),
          subtitle: formatDate(pickedDay.date),
          emphasized: true,
        ),
        if (filtering && pickedDay.items.isEmpty) const HomeNoMatchCard(),
      ];
    } else if (!filtering &&
        !hasChores &&
        today.items.isEmpty &&
        overdue.isEmpty) {
      lists = [HomeFirstStepsCard(onAdd: () => showAddChoreSheet(context))];
    } else {
      final sections = [
        if (overdue.isNotEmpty) ...[
          HomeDayHeader(
            title: 'やり忘れ',
            icon: Icons.notification_important_rounded,
            color: scheme.error,
            trailing: '${overdue.length}件',
            onCompleteAll: () => _completeAll('やり忘れ', overdue),
            onSkipAll: () => _skipAll('やり忘れ', overdue),
          ),
          HomeItemsCard(
            items: overdue,
            borderColor: scheme.error.withValues(alpha: 0.45),
          ),
        ],
        ...daySection(
          today,
          title: '今日',
          subtitle: formatDate(today.date),
          emphasized: true,
        ),
        for (final day in days.skip(1))
          ...daySection(
            day,
            title: relativeDayLabel(day.date, agenda.today),
            subtitle: daysBetween(agenda.today, day.date) <= 2
                ? formatDate(day.date)
                : null,
          ),
      ];
      lists = sections.isEmpty ? [const HomeNoMatchCard()] : sections;
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 176),
          children: [
            HomeHeader(
              date: picked ?? agenda.today,
              onPickDate: () => _pickDate(agenda.today),
            ),
            const SizedBox(height: 14),
            if (store.showHomeCheer) ...[
              const HomeCheerCard(),
              const SizedBox(height: 12),
            ],
            if (filtering)
              HomeFilterBanner(
                filter: filter,
                onEdit: _openFilter,
                onClear: () => setState(() => _filter = HomeFilter.none),
              ),
            if (pickedDay == null && !filter.hasPeriod) ...[
              if (!filtering) ...[
                HomeSummaryCard(today: today, overdueCount: overdue.length),
                const SizedBox(height: 12),
              ],
            ] else if (pickedDay != null)
              HomePastDayBanner(
                date: pickedDay.date,
                today: agenda.today,
                onBack: () => setState(() => _date = null),
              ),
            // せまい画面や大きい文字では、2段に折り返す。
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ChoiceChip(
                      label: const Text('みんな'),
                      selected: !_onlyMine,
                      onSelected: (_) => setState(() => _onlyMine = false),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('自分の担当'),
                      selected: _onlyMine,
                      onSelected: (_) => setState(() => _onlyMine = true),
                    ),
                  ],
                ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () => showQuickRecordSheet(context),
                      icon: const Icon(Icons.bolt_rounded, size: 20),
                      label: const Text('やったことを記録'),
                    ),
                  ],
                ),
              ],
            ),
            ...lists,
          ],
        ),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'home-filter',
            onPressed: _openFilter,
            backgroundColor: filtering
                ? scheme.tertiaryContainer
                : scheme.secondaryContainer,
            foregroundColor: filtering
                ? scheme.onTertiaryContainer
                : scheme.onSecondaryContainer,
            icon: Badge(
              isLabelVisible: filtering,
              label: Text('${filter.conditionCount}'),
              child: const Icon(Icons.search_rounded),
            ),
            label: const Text('絞り込み'),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'home-add',
            onPressed: () => showAddChoreSheet(context, date: _date),
            icon: const Icon(Icons.add_rounded),
            label: const Text('家事を追加'),
          ),
        ],
      ),
    );
  }
}
