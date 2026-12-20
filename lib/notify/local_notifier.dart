/// flutter_local_notifications を使って、端末（またはブラウザ）に通知を出す。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/notifications.dart';
import 'notifier.dart';

/// この環境に合った窓口を返す。
Notifier createNotifier() {
  if (kIsWeb) return LocalNotifier();
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => LocalNotifier(),
    _ => const NoNotifier(),
  };
}

class LocalNotifier implements Notifier {
  LocalNotifier([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  /// テスト通知に使う番号。予約の番号（0 から）と重ならないようにする。
  static const testId = 9000;

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;
  Timer? _testTimer;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  WebFlutterLocalNotificationsPlugin? get _web => _plugin
      .resolvePlatformSpecificImplementation<
        WebFlutterLocalNotificationsPlugin
      >();

  @override
  bool get canSchedule => !kIsWeb;

  @override
  Future<NotifyPermission> init() async {
    if (kIsWeb && !WebFlutterLocalNotificationsPlugin.isSupported) {
      return NotifyPermission.unsupported;
    }
    try {
      final ok = await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_notify'),
          // 許可は、あとで request() から求める。
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _ready = ok ?? true;
    } catch (_) {
      _ready = false;
    }
    return permission();
  }

  @override
  Future<NotifyPermission> permission() async {
    if (!_ready) return NotifyPermission.unsupported;
    try {
      final bool granted;
      if (kIsWeb) {
        granted = _web?.permissionStatus == WebNotificationPermission.granted;
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        granted = await _android?.areNotificationsEnabled() ?? false;
      } else {
        granted = (await _ios?.checkPermissions())?.isEnabled ?? false;
      }
      return granted ? NotifyPermission.granted : NotifyPermission.notGranted;
    } catch (_) {
      return NotifyPermission.unsupported;
    }
  }

  @override
  Future<NotifyPermission> request() async {
    if (!_ready) return NotifyPermission.unsupported;
    try {
      if (kIsWeb) {
        await _web?.requestNotificationsPermission();
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        await _android?.requestNotificationsPermission();
      } else {
        await _ios?.requestPermissions(alert: true, badge: true, sound: true);
      }
    } catch (_) {
      // 断られたときも、下でいまの状態を読み直す。
    }
    return permission();
  }

  /// おやすみ時間に届く分は、音と振動を止める。
  NotificationDetails _details(PlannedNotice n) => NotificationDetails(
    android: n.quiet
        ? const AndroidNotificationDetails(
            'chores_quiet',
            '家事のお知らせ（おやすみ時間）',
            channelDescription: 'おやすみ時間のあいだ、音を鳴らさずに届くお知らせ',
            importance: Importance.low,
            priority: Priority.low,
            playSound: false,
            enableVibration: false,
          )
        : const AndroidNotificationDetails(
            'chores',
            '家事のお知らせ',
            channelDescription: '朝のまとめ、期限の前、やり忘れのお知らせ',
            importance: Importance.high,
            priority: Priority.high,
          ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentSound: !n.quiet,
    ),
  );

  @override
  Future<void> replaceSchedule(List<ScheduledNotice> notices) async {
    if (!_ready || !canSchedule) return;
    await _plugin.cancelAllPendingNotifications();
    for (var i = 0; i < notices.length; i++) {
      await _schedule(i, notices[i].notice, notices[i].at);
    }
  }

  Future<void> _schedule(int id, PlannedNotice n, DateTime at) =>
      _plugin.zonedSchedule(
        id: id,
        title: n.title,
        body: n.body,
        // 決まった瞬間に1回だけ届けるので、UTC に直した時刻で渡せば足りる
        // （端末のタイムゾーン名を調べる必要がない）。
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: _details(n),
        // 数分のずれは許して、Android の「正確なアラーム」の許可を求めずに済ませる。
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );

  @override
  Future<void> show(PlannedNotice notice, {required int id}) async {
    if (!_ready) return;
    await _plugin.show(
      id: id,
      title: notice.title,
      body: notice.body,
      notificationDetails: _details(notice),
    );
  }

  @override
  Future<void> showLater(PlannedNotice notice, Duration delay) async {
    if (!_ready) return;
    if (canSchedule) {
      // 端末に予約するので、アプリを閉じて待っていても届く。
      await _schedule(testId, notice, DateTime.now().add(delay));
    } else {
      _testTimer?.cancel();
      _testTimer = Timer(delay, () => show(notice, id: testId));
    }
  }
}
