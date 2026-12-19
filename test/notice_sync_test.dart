// 通知の予約（いつ何を端末に予約するか）と、状態が変わったときの入れ替えのテスト。
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaji_kiroku/data/storage.dart';
import 'package:kaji_kiroku/domain/agenda.dart';
import 'package:kaji_kiroku/domain/models.dart';
import 'package:kaji_kiroku/domain/notifications.dart';
import 'package:kaji_kiroku/domain/recurrence.dart';
import 'package:kaji_kiroku/notify/notice_sync.dart';
import 'package:kaji_kiroku/notify/notifier.dart';
import 'package:kaji_kiroku/state/app_store.dart';

/// 呼ばれた内容を覚えておくだけの窓口。
class FakeNotifier implements Notifier {
  FakeNotifier({
    this.canSchedule = true,
    this.state = NotifyPermission.granted,
    this.afterRequest = NotifyPermission.granted,
  });

  @override
  final bool canSchedule;
  NotifyPermission state;
  final NotifyPermission afterRequest;

  int requests = 0;
  final schedules = <List<ScheduledNotice>>[];
  final shown = <PlannedNotice>[];
  final later = <(PlannedNotice, Duration)>[];

  @override
  Future<NotifyPermission> init() async => state;

  @override
  Future<NotifyPermission> permission() async => state;

  @override
  Future<NotifyPermission> request() async {
    requests++;
    return state = afterRequest;
  }

  @override
  Future<void> replaceSchedule(List<ScheduledNotice> notices) async =>
      schedules.add(notices);

  @override
  Future<void> show(PlannedNotice notice, {required int id}) async =>
      shown.add(notice);

  @override
  Future<void> showLater(PlannedNotice notice, Duration delay) async =>
      later.add((notice, delay));
}

void main() {
  final today = DateTime(2026, 11, 11);

  Chore chore(
    String name, {
    String? assignee,
    int? due,
    DateTime? start,
    Repeat repeat = const Repeat.daily(),
  }) => Chore(
    id: name,
    name: name,
    genreId: 'cleaning',
    start: start ?? today,
    repeat: repeat,
    assigneeId: assignee,
    dueMinutes: due,
  );

  group('planSchedule', () {
    List<ScheduledNotice> plan(
      List<Chore> chores, {
      required DateTime now,
      NotificationSettings settings = const NotificationSettings(),
      List<Record> records = const [],
      int limit = 48,
    }) => planSchedule(
      agenda: buildAgenda(chores: chores, records: records, today: today),
      settings: settings,
      memberId: 'me',
      now: now,
      limit: limit,
    );

    test('今日のすぎた時刻は入れず、1週間先まで日時つきで並ぶ', () {
      final list = plan([
        chore('燃えるゴミ出し', assignee: 'me', due: 8 * 60),
      ], now: DateTime(2026, 11, 11, 12));
      // 今日は 7:00 と 7:30 がすぎているので、20:00 のやり忘れだけ。
      expect(list.first.at, DateTime(2026, 11, 11, 20));
      expect(list.first.notice.kind, NoticeKind.overdue);
      // 明日からの6日は、朝のまとめ・期限の前・やり忘れの3件ずつ。
      expect(list.length, 1 + 6 * 3);
      expect(list[1].at, DateTime(2026, 11, 12, 7));
      expect(list[1].notice.kind, NoticeKind.morning);
      expect(list[2].at, DateTime(2026, 11, 12, 7, 30));
      expect(list[2].notice.title, 'もうすぐ「燃えるゴミ出し」');
      expect(list.last.at, DateTime(2026, 11, 17, 20));
      for (var i = 1; i < list.length; i++) {
        expect(list[i].at.isBefore(list[i - 1].at), isFalse);
      }
    });

    test('明日以降の分に、今日のやり忘れは数えない', () {
      final list = plan([
        chore('食器洗い', assignee: 'me'),
        chore(
          '粗大ゴミの申し込み',
          repeat: const Repeat.none(),
          start: DateTime(2026, 11, 9),
        ),
      ], now: DateTime(2026, 11, 11, 6));
      final todayMorning = list.first;
      expect(todayMorning.notice.body, contains('やり忘れが1件あります。'));
      final tomorrowMorning = list.firstWhere(
        (n) => n.at == DateTime(2026, 11, 12, 7),
      );
      expect(tomorrowMorning.notice.body, '今日の家事は1件、うちあなたの担当は1件です。');
    });

    test('おやすみ時間に届く分は、音なしの印がつく', () {
      final list = plan(
        [chore('朝ごはん', assignee: 'me', due: 6 * 60 + 30)],
        now: DateTime(2026, 11, 11, 0, 1),
        settings: const NotificationSettings(overdueReminder: false),
      );
      final before = list.first;
      expect(before.at, DateTime(2026, 11, 11, 6));
      expect(before.notice.quiet, isTrue);
      expect(list[1].at, DateTime(2026, 11, 11, 7));
      expect(list[1].notice.quiet, isFalse);
    });

    test('件数の上限で、近い順に打ち切る', () {
      final list = plan(
        [chore('燃えるゴミ出し', assignee: 'me', due: 8 * 60)],
        now: DateTime(2026, 11, 11, 0, 1),
        limit: 5,
      );
      expect(list.length, 5);
      expect(list.last.at, DateTime(2026, 11, 12, 7, 30));
    });

    test('やることがなければ何も予約しない', () {
      expect(plan([], now: DateTime(2026, 11, 11, 6)), isEmpty);
    });
  });

  group('NoticeSync', () {
    var now = DateTime(2026, 11, 11, 12);

    AppStore readyStore() {
      final store = AppStore(MemoryStorage(), clock: () => now);
      store.completeOnboarding(
        myName: 'なな',
        familyNames: ['しろくま'],
        templates: const [],
      );
      return store;
    }

    Chore daily(AppStore store, String name, {int? due}) => Chore(
      id: name,
      name: name,
      genreId: 'cleaning',
      start: now,
      repeat: const Repeat.daily(),
      assigneeId: store.currentMemberId,
      dueMinutes: due,
    );

    setUp(() => now = DateTime(2026, 11, 11, 12));

    test('はじめに予約し、家事が変わったらまとめて入れ替える', () {
      fakeAsync((async) {
        final store = readyStore();
        store.saveChore(daily(store, 'お風呂掃除'));
        final fake = FakeNotifier();
        final sync = NoticeSync(store, fake);
        sync.start();
        async.flushMicrotasks();
        expect(fake.schedules, hasLength(1));
        expect(fake.schedules.last.first.at, DateTime(2026, 11, 11, 20));

        // 続けて2回変えても、入れ替えは1回。
        store.saveChore(daily(store, '洗濯', due: 18 * 60));
        store.saveChore(daily(store, '食器洗い'));
        async.elapse(const Duration(seconds: 1));
        expect(fake.schedules, hasLength(2));
        expect(fake.schedules.last.first.notice.title, 'もうすぐ「洗濯」');

        // 今日の分をすべて終えると、今日のやり忘れリマインドは消える。
        store.completeAll(store.agenda.todayItems.items);
        async.elapse(const Duration(seconds: 1));
        expect(fake.schedules.last.where((n) => n.at.day == 11), isEmpty);
        sync.dispose();
      });
    });

    test('スマホでは、はじめての設定のあとに一度だけ許可を求める', () {
      fakeAsync((async) {
        final store = AppStore(MemoryStorage(), clock: () => now);
        final fake = FakeNotifier(state: NotifyPermission.notGranted);
        final sync = NoticeSync(store, fake);
        sync.start();
        async.flushMicrotasks();
        expect(fake.requests, 0);

        store.completeOnboarding(
          myName: 'なな',
          familyNames: const [],
          templates: const [],
        );
        async.elapse(const Duration(seconds: 1));
        expect(fake.requests, 1);
        expect(sync.permission, NotifyPermission.granted);

        store.saveChore(daily(store, 'お風呂掃除'));
        async.elapse(const Duration(seconds: 1));
        expect(fake.requests, 1);
        expect(fake.schedules.last, isNotEmpty);
        sync.dispose();
      });
    });

    test('断られたら予約しない', () {
      fakeAsync((async) {
        final store = readyStore();
        store.saveChore(daily(store, 'お風呂掃除'));
        final fake = FakeNotifier(
          state: NotifyPermission.notGranted,
          afterRequest: NotifyPermission.notGranted,
        );
        final sync = NoticeSync(store, fake);
        sync.start();
        async.flushMicrotasks();
        expect(fake.requests, 1);
        expect(fake.schedules, isEmpty);
        sync.dispose();
      });
    });

    test('ブラウザでは勝手に許可を求めず、開いている間は時刻になったら出す', () {
      fakeAsync((async) {
        final store = readyStore();
        store.saveChore(daily(store, 'お風呂掃除'));
        final fake = FakeNotifier(
          canSchedule: false,
          state: NotifyPermission.notGranted,
        );
        final sync = NoticeSync(store, fake);
        sync.start();
        async.flushMicrotasks();
        expect(fake.requests, 0);

        sync.requestPermission();
        async.flushMicrotasks();
        expect(fake.requests, 1);
        expect(fake.schedules, isEmpty);
        expect(fake.shown, isEmpty);

        // 20:00 のやり忘れリマインドまで進める。
        now = DateTime(2026, 11, 11, 20);
        async.elapse(const Duration(hours: 8));
        expect(fake.shown.single.kind, NoticeKind.overdue);
        sync.dispose();
      });
    });

    test('テスト通知は、今日届く1件目の内容を音ありで出す', () {
      fakeAsync((async) {
        now = DateTime(2026, 11, 11, 23);
        final store = readyStore();
        store.saveChore(daily(store, 'お風呂掃除'));
        final fake = FakeNotifier();
        final sync = NoticeSync(store, fake);
        sync.start();
        async.flushMicrotasks();
        bool? ok;
        sync.sendTest().then((v) => ok = v);
        async.flushMicrotasks();
        expect(ok, isTrue);
        final (notice, delay) = fake.later.single;
        expect(notice.title, '今日のやること');
        expect(notice.quiet, isFalse);
        expect(delay, NoticeSync.testDelay);
        sync.dispose();
      });
    });
  });
}
