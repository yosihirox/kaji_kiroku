/// アプリの状態が変わるたびに、端末の通知の予約を合わせ直す。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../domain/notifications.dart';
import '../state/app_store.dart';
import 'notifier.dart';

class NoticeSync extends ChangeNotifier {
  /// [initial] は [start] を呼ぶまでの許可の状態（画面の見本を作るときに使う）。
  NoticeSync(
    this.store,
    this.notifier, {
    NotifyPermission initial = NotifyPermission.unsupported,
  }) : _permission = initial;

  final AppStore store;
  final Notifier notifier;

  /// 続けて操作したときに、予約の入れ替えをまとめるための待ち時間。
  static const _debounce = Duration(milliseconds: 800);

  /// テスト通知が届くまでの時間。
  static const testDelay = Duration(seconds: 5);

  NotifyPermission _permission;
  bool _started = false;
  bool _asked = false;
  Timer? _pending;
  Timer? _next;
  Future<void> _working = Future.value();

  NotifyPermission get permission => _permission;

  /// アプリを閉じていても届くか（ブラウザ版は開いている間だけ）。
  bool get deliversInBackground => notifier.canSchedule;

  /// 準備をして、状態の変化を追いかけ始める。
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _setPermission(await notifier.init());
    store.addListener(_onStoreChanged);
    await _askIfNeeded();
    await sync();
  }

  @override
  void dispose() {
    if (_started) store.removeListener(_onStoreChanged);
    _pending?.cancel();
    _next?.cancel();
    super.dispose();
  }

  void _setPermission(NotifyPermission value) {
    if (_permission == value) return;
    _permission = value;
    notifyListeners();
  }

  /// スマホアプリ版では、はじめての設定が済んだら一度だけ許可を求める。
  /// ブラウザは、ボタンを押したとき以外に求めると以後ずっと断られることがあるので、
  /// 設定画面のボタンからだけにする。
  Future<void> _askIfNeeded() async {
    if (_asked || !notifier.canSchedule || !store.onboarded) return;
    if (_permission != NotifyPermission.notGranted) return;
    _asked = true;
    _setPermission(await notifier.request());
  }

  void _onStoreChanged() {
    if (_permission == NotifyPermission.unsupported) return;
    _pending?.cancel();
    _pending = Timer(_debounce, () async {
      await _askIfNeeded();
      await sync();
    });
  }

  /// 設定画面の「通知を許可する」から呼ぶ。
  Future<NotifyPermission> requestPermission() async {
    _asked = true;
    _setPermission(await notifier.request());
    await sync();
    return _permission;
  }

  /// アプリに戻ってきたとき。端末の設定で許可が変わっているかもしれないので読み直す。
  Future<void> refresh() async {
    if (!_started || _permission == NotifyPermission.unsupported) return;
    _setPermission(await notifier.permission());
    await sync();
  }

  /// これから届く通知。
  List<ScheduledNotice> get upcoming => planSchedule(
    agenda: store.agenda,
    settings: store.notifications,
    memberId: store.currentMemberId,
    now: store.now,
  );

  /// 予約を、いまの状態に合わせて入れ替える。
  Future<void> sync() {
    return _working = _working.then((_) async {
      _next?.cancel();
      _next = null;
      if (_permission != NotifyPermission.granted || !store.onboarded) return;
      final list = upcoming;
      try {
        if (notifier.canSchedule) {
          await notifier.replaceSchedule(list);
        } else if (list.isNotEmpty) {
          // 予約ができない環境（ブラウザ）では、開いている間だけ自分で時刻を待つ。
          final first = list.first;
          _next = Timer(first.at.difference(store.now), () async {
            try {
              await notifier.show(
                first.notice,
                id: first.at.hour * 60 + first.at.minute,
              );
            } catch (_) {}
            await sync();
          });
        }
      } catch (_) {
        // 通知の予約に失敗しても、アプリの操作は続けられるようにする。
      }
    });
  }

  /// テスト通知に出す内容。今日届く予定のものがあればその1件目、なければ見本。
  PlannedNotice get testNotice {
    final planned = store.plannedNotices.where(
      (n) => n.kind != NoticeKind.message,
    );
    if (planned.isNotEmpty) {
      final n = planned.first;
      return PlannedNotice(
        minutes: n.minutes,
        kind: n.kind,
        title: n.title,
        body: n.body,
        quiet: false,
      );
    }
    return const PlannedNotice(
      minutes: 0,
      kind: NoticeKind.morning,
      title: '今日のやること',
      body: '今日の家事は3件、うちあなたの担当は1件です。',
      quiet: false,
    );
  }

  /// テスト通知を [testDelay] 後に出す。
  Future<bool> sendTest() async {
    if (_permission != NotifyPermission.granted) return false;
    try {
      await notifier.showLater(testNotice, testDelay);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// 画面から [NoticeSync] を取り出せるようにする。
class NoticeScope extends InheritedNotifier<NoticeSync> {
  const NoticeScope({super.key, required NoticeSync sync, required super.child})
    : super(notifier: sync);

  static NoticeSync of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NoticeScope>()!.notifier!;

  static NoticeSync read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NoticeScope>()!.notifier!;
}
