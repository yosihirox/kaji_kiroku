import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app.dart';
import 'data/storage.dart';
import 'notify/local_notifier.dart';
import 'notify/notice_sync.dart';
import 'state/app_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Zen Maru Gothic',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final store = AppStore(PrefsStorage());
  await store.load();
  final notices = NoticeSync(store, createNotifier());
  runApp(KajiApp(store: store, notices: notices));
  // 通知の準備は画面を出したあとで。失敗してもアプリは使える。
  unawaited(notices.start().catchError((Object _) {}));
}
