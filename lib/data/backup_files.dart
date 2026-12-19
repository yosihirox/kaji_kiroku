/// バックアップを、ファイルとして保存・共有したり、ファイルから読んだりする窓口。
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// バックアップのファイル名。例: `kaji-kiroku-backup-20261220.json`
String backupFileName(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'kaji-kiroku-backup-${now.year}${two(now.month)}${two(now.day)}.json';
}

/// ファイルから読んだバックアップ。
class PickedBackup {
  const PickedBackup({required this.name, required this.content});
  final String name;
  final String content;
}

abstract class BackupFiles {
  /// [content] を [name] というファイルにして、保存・共有の画面を出す。
  ///
  /// スマホでは共有シート（ファイルに保存、LINE、メールなど）。ブラウザでは共有の
  /// 画面か、出せないときはダウンロード。取りやめたときは false。
  /// [origin] は、iPad で共有の吹き出しを出す位置。
  Future<bool> save(String name, String content, {Rect? origin});

  /// ファイルを1つえらんでもらい、中身を返す。取りやめたときは null。
  /// 文字として読めないファイルのときは [FormatException] を投げる。
  Future<PickedBackup?> pick();
}

/// 画面から使う窓口。テストでは差し替える。
BackupFiles backupFiles = const PluginBackupFiles();

/// share_plus と file_picker を使う、ふだんの実装。
class PluginBackupFiles implements BackupFiles {
  const PluginBackupFiles();

  @override
  Future<bool> save(String name, String content, {Rect? origin}) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(bytes, name: name, mimeType: 'application/json'),
        ],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  @override
  Future<PickedBackup?> pick() async {
    // 端末によっては .json をえらべなくなるので、種類では絞らない。
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedBackup(name: file.name, content: utf8.decode(bytes));
  }
}
