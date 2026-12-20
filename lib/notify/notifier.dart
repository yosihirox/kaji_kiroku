/// 端末に通知を出す窓口。
///
/// 画面や状態管理は、この抽象クラスだけを知っていればよい。実際に端末へ出すのは
/// `local_notifier.dart`、テストや通知を出せない環境では [NoNotifier] を使う。
library;

import '../domain/notifications.dart';

/// 通知を出してよいか。
enum NotifyPermission {
  /// この端末・ブラウザでは通知を出せない。
  unsupported,

  /// まだ許可されていない（聞いていない、または断られた）。
  notGranted,

  /// 許可されている。
  granted,
}

abstract class Notifier {
  /// アプリを閉じていても届くように、端末に予約できるか。
  ///
  /// ブラウザ版は予約ができないので false。ページを開いている間だけ届く。
  bool get canSchedule;

  /// 準備をして、いまの許可の状態を返す。
  Future<NotifyPermission> init();

  /// いまの許可の状態。
  Future<NotifyPermission> permission();

  /// 許可を求める。ブラウザでは、ボタンを押したときにだけ呼ぶこと。
  Future<NotifyPermission> request();

  /// 予約してある通知を、[notices] にすべて入れ替える。
  Future<void> replaceSchedule(List<ScheduledNotice> notices);

  /// いますぐ通知を出す。
  Future<void> show(PlannedNotice notice, {required int id});

  /// [delay] のあとに通知を1件出す（設定画面の「テスト通知」用）。
  Future<void> showLater(PlannedNotice notice, Duration delay);
}

/// 何もしない窓口。
class NoNotifier implements Notifier {
  const NoNotifier();

  @override
  bool get canSchedule => false;

  @override
  Future<NotifyPermission> init() async => NotifyPermission.unsupported;

  @override
  Future<NotifyPermission> permission() async => NotifyPermission.unsupported;

  @override
  Future<NotifyPermission> request() async => NotifyPermission.unsupported;

  @override
  Future<void> replaceSchedule(List<ScheduledNotice> notices) async {}

  @override
  Future<void> show(PlannedNotice notice, {required int id}) async {}

  @override
  Future<void> showLater(PlannedNotice notice, Duration delay) async {}
}
