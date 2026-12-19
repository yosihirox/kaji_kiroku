/// 通知の設定から「今日どんな通知が届くか」を組み立てる。
///
/// 試作版では設定画面のプレビューに使う。スマホアプリ版では、同じ結果を
/// 端末の通知として予約する。
library;

import 'agenda.dart';
import 'dates.dart';
import 'models.dart';

enum NoticeKind { morning, beforeDue, overdue, message }

/// 届く予定の通知1件。
class PlannedNotice {
  const PlannedNotice({
    required this.minutes,
    required this.kind,
    required this.title,
    required this.body,
    required this.quiet,
  });

  /// 届く時刻（0:00 からの分）。
  final int minutes;
  final NoticeKind kind;
  final String title;
  final String body;

  /// おやすみ時間中なので、音を鳴らさずに届く。
  final bool quiet;
}

/// [memberId] の端末に今日届く通知を、時刻順に返す。
List<PlannedNotice> planNotices({
  required Agenda agenda,
  required NotificationSettings settings,
  required String? memberId,
  Iterable<FamilyMessage> messages = const [],
  List<Member> members = const [],
}) {
  bool audible(Occurrence o) =>
      !settings.mutedGenreIds.contains(o.chore.genreId);

  final today = agenda.todayItems.items
      .where((o) => !o.isUnplanned && !o.isSkipped && audible(o))
      .toList();
  final pendingToday = today.where((o) => o.isPending).toList();
  final overdue = agenda.overdue.where(audible).toList();
  final mineToday = pendingToday
      .where((o) => isMine(o.chore, memberId))
      .toList();
  final mineOverdue = overdue.where((o) => isMine(o.chore, memberId)).toList();

  final notices = <PlannedNotice>[];
  void add(int minutes, NoticeKind kind, String title, String body) {
    final m = minutes.clamp(0, 24 * 60 - 1);
    notices.add(
      PlannedNotice(
        minutes: m,
        kind: kind,
        title: title,
        body: body,
        quiet: settings.isQuiet(m),
      ),
    );
  }

  if (settings.morningSummary && (today.isNotEmpty || overdue.isNotEmpty)) {
    final mine = today.where((o) => isMine(o.chore, memberId)).length;
    final parts = <String>[
      if (today.isNotEmpty) '今日の家事は${today.length}件、うちあなたの担当は$mine件です。',
      if (overdue.isNotEmpty) 'やり忘れが${overdue.length}件あります。',
    ];
    add(settings.morningMinutes, NoticeKind.morning, '今日のやること', parts.join(''));
  }

  if (settings.beforeDue) {
    for (final o in mineToday) {
      final due = o.chore.dueMinutes;
      if (due == null) continue;
      add(
        due - settings.beforeDueMinutes,
        NoticeKind.beforeDue,
        'もうすぐ「${o.chore.name}」',
        '${formatMinutes(due)} までの予定です。',
      );
    }
  }

  if (settings.overdueReminder) {
    final left = [...mineOverdue, ...mineToday];
    if (left.isNotEmpty) {
      final names = left.take(3).map((o) => o.chore.name).join('、');
      final more = left.length > 3 ? ' ほか' : '';
      add(
        settings.overdueMinutes,
        NoticeKind.overdue,
        'まだ終わっていない家事が${left.length}件あります',
        '$names$more',
      );
    }
  }

  if (settings.messages && memberId != null) {
    final names = {for (final m in members) m.id: m.name};
    for (final m in messages) {
      if (m.toId != memberId || m.fromId == memberId) continue;
      if (!isSameDay(m.at, agenda.today)) continue;
      add(
        m.at.hour * 60 + m.at.minute,
        NoticeKind.message,
        '${names[m.fromId] ?? '家族'}さんからメッセージ',
        m.text,
      );
    }
  }

  notices.sort((a, b) => a.minutes.compareTo(b.minutes));
  return notices;
}

/// 日時まで決まった、予約する通知1件。
class ScheduledNotice {
  const ScheduledNotice({required this.at, required this.notice});

  /// 届く日時（端末の時刻）。
  final DateTime at;
  final PlannedNotice notice;
}

/// [now] より後に届く通知を、[agenda] に入っている日数分（今日から1週間）組み立てる。
///
/// 端末に予約するための一覧。家事を完了したり設定を変えたりするたびに作り直して、
/// 予約を入れ替える。明日以降の分は「その日の予定がまだ終わっていない」前提の内容に
/// なるので、アプリを開くたびに最新の内容に置き換わる。
///
/// メッセージは届いたその場で知らせるものなので、ここには入れない。
/// iOS は予約できる通知が 64 件までなので、[limit] 件で打ち切る（近い順）。
List<ScheduledNotice> planSchedule({
  required Agenda agenda,
  required NotificationSettings settings,
  required String? memberId,
  required DateTime now,
  int limit = 48,
}) {
  final result = <ScheduledNotice>[];
  for (var i = 0; i < agenda.days.length; i++) {
    final day = agenda.days[i];
    // 明日以降は、その日の予定だけを「今日」として組み立てる。
    final view = i == 0
        ? agenda
        : Agenda(today: day.date, overdue: const [], days: [day]);
    final notices = planNotices(
      agenda: view,
      settings: settings,
      memberId: memberId,
    );
    for (final n in notices) {
      final at = DateTime(
        day.date.year,
        day.date.month,
        day.date.day,
        n.minutes ~/ 60,
        n.minutes % 60,
      );
      if (at.isAfter(now)) result.add(ScheduledNotice(at: at, notice: n));
    }
  }
  result.sort((a, b) => a.at.compareTo(b.at));
  return result.length > limit ? result.sublist(0, limit) : result;
}
