/// データを、まとまりごとに分けて保存する。
///
/// 0.4 までは全部を1つの文字列（`state_v2`）にして、操作のたびに丸ごと書き直していた。
/// ここでは次のまとまりに分け、変わったところだけを書く。
///
/// | キー                    | 中身                                             |
/// | ----------------------- | ------------------------------------------------ |
/// | `kk3/meta`              | 家族、ジャンル、買い物リストの名前、設定、記録のある月 |
/// | `kk3/chores`            | 家事                                             |
/// | `kk3/shopping`          | 買い物の品物                                     |
/// | `kk3/social`            | スタンプ、メッセージ                             |
/// | `kk3/records/2026-11`   | その月が予定日の実施記録（月ごとに1つ）          |
///
/// 家事を完了にしたときに書くのは、その月の記録だけになる。家族共有に進むときは、
/// このまとまりがそのままクラウド側の置き場所の単位になる。
///
/// バックアップ（書き出し・読み込み）は、これまでどおり1つの JSON（[AppData.encode]）。
library;

import 'dart:convert';

import '../domain/models.dart';
import 'app_data.dart';
import 'storage.dart';

/// 読み込んだ結果。
class LoadedData {
  const LoadedData(this.data, {this.migrated = false});
  final AppData data;

  /// 前の保存の形（1つの文字列）から引き継いだ。すぐ新しい形で保存し直すこと。
  final bool migrated;
}

/// 書き込み1回分。[value] が null のキーは消す。
typedef StorageWrites = Map<String, String?>;

class AppRepository {
  AppRepository(this._storage);

  static const metaKey = 'kk3/meta';
  static const choresKey = 'kk3/chores';
  static const shoppingKey = 'kk3/shopping';
  static const socialKey = 'kk3/social';
  static const recordsPrefix = 'kk3/records/';

  /// 0.2〜0.4 の保存先（全部が1つの文字列）。引き継いだあとも消さずに残す。
  static const blobKey = 'state_v2';

  /// 0.1 の保存先。
  static const legacyBlobKey = 'state_v1';

  /// 読めなかったデータを残しておく場所の末尾。
  static const brokenSuffix = '_broken';

  final KeyValueStorage _storage;

  /// 最後に書いた文字列（キーごと）。同じなら書かない。
  final _written = <String, String>{};

  /// 最後に書いたときの、月ごとの記録。中身が同じ物の並びなら、文字列にも直さない。
  final _writtenRecords = <String, List<Record>>{};

  static String monthKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}';

  // ---- 読み込み ----

  Future<LoadedData> load() async {
    _forget();
    final meta = await _read(metaKey);
    if (meta != null) {
      try {
        return LoadedData(await _loadSplit(meta));
      } catch (_) {
        // 読めないときは別の場所に残して、前の形のデータがあればそこから始める。
        await _keepBroken(metaKey, meta);
        _forget();
      }
    }
    return _loadBlob();
  }

  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key);
    } catch (_) {
      return null; // 保存先が使えない環境では、空の状態から始める。
    }
  }

  Future<void> _keepBroken(String key, String raw) async {
    try {
      await _storage.write('$key$brokenSuffix', raw);
    } catch (_) {}
  }

  Future<AppData> _loadSplit(String metaRaw) async {
    final Object? decoded = jsonDecode(metaRaw);
    if (decoded is! Map) throw const FormatException('データの形が違います');
    final json = decoded.cast<String, dynamic>();
    _written[metaKey] = metaRaw;

    /// まとまり1つを読む。壊れていたら別の場所に残して、空として扱う。
    Future<Object?> part(String key) async {
      final raw = await _read(key);
      if (raw == null) return null;
      try {
        final value = jsonDecode(raw);
        _written[key] = raw;
        return value;
      } catch (_) {
        await _keepBroken(key, raw);
        return null;
      }
    }

    final chores = await part(choresKey);
    final shopping = await part(shoppingKey);
    final social = await part(socialKey);
    final records = <Object?>[];
    final months = (json['recordMonths'] as List? ?? const [])
        .whereType<String>()
        .toList();
    for (final month in months) {
      final list = await part('$recordsPrefix$month');
      if (list is List) records.addAll(list);
    }

    final data = appDataFromJson({
      ...json,
      'version': currentDataVersion,
      'chores': chores is List ? chores : const <Object?>[],
      'items': shopping is List ? shopping : const <Object?>[],
      'thanks': social is Map ? social['thanks'] : null,
      'messages': social is Map ? social['messages'] : null,
      'records': records,
    });
    // 月ごとに分けて読んだので、記録した順に並べ直す。
    data.records.sort((a, b) {
      final byAt = a.at.compareTo(b.at);
      return byAt != 0 ? byAt : a.id.compareTo(b.id);
    });
    // いま読んだ記録は保存済みとして覚えておく（次の保存で書き直さない）。
    for (final e in _groupByMonth(data.records).entries) {
      if (_written.containsKey('$recordsPrefix${e.key}')) {
        _writtenRecords[e.key] = e.value;
      }
    }
    return data;
  }

  /// 前の形（全部が1つの文字列）から読む。
  Future<LoadedData> _loadBlob() async {
    var raw = await _read(blobKey);
    raw ??= await _read(legacyBlobKey);
    if (raw == null) return LoadedData(AppData());
    try {
      return LoadedData(decodeAppData(raw), migrated: true);
    } catch (_) {
      await _keepBroken(blobKey, raw);
      return LoadedData(AppData());
    }
  }

  // ---- 保存 ----

  /// [data] のうち、前に書いたときから変わったまとまりだけを書き込みの一覧にする。
  ///
  /// いまの中身をその場で写し取るので、戻り値を [commit] に渡すまでの間に [data] が
  /// 変わってもよい。
  StorageWrites prepare(AppData data) {
    final writes = <String, String?>{};
    void put(String key, Object? value) {
      final text = jsonEncode(value);
      if (_written[key] == text) return;
      _written[key] = text;
      writes[key] = text;
    }

    // 記録は月ごと。中身が前と同じ物の並びなら、その月は何もしない。
    final byMonth = _groupByMonth(data.records);
    for (final e in byMonth.entries) {
      final before = _writtenRecords[e.key];
      if (before != null && _sameObjects(before, e.value)) continue;
      _writtenRecords[e.key] = e.value;
      put('$recordsPrefix${e.key}', [for (final r in e.value) r.toJson()]);
    }
    for (final month in _writtenRecords.keys.toList()) {
      if (byMonth.containsKey(month)) continue;
      _writtenRecords.remove(month);
      _written.remove('$recordsPrefix$month');
      writes['$recordsPrefix$month'] = null;
    }

    put(choresKey, [for (final c in data.chores) c.toJson()]);
    put(shoppingKey, [for (final i in data.items) i.toJson()]);
    put(socialKey, {
      'thanks': [for (final t in data.thanks) t.toJson()],
      'messages': [for (final m in data.messages) m.toJson()],
    });
    // 記録のある月の一覧を持つ meta は、いちばん最後に書く（[commit] は入れた順に書く）。
    final all = data.toJson();
    for (final key in const [
      'chores',
      'records',
      'items',
      'thanks',
      'messages',
    ]) {
      all.remove(key);
    }
    put(metaKey, {
      'layout': 3,
      ...all,
      'recordMonths': byMonth.keys.toList()..sort(),
    });
    return writes;
  }

  /// [prepare] の結果を保存先に書く。失敗したら、次の保存ですべて書き直す。
  Future<void> commit(StorageWrites writes) async {
    try {
      for (final e in writes.entries) {
        final value = e.value;
        if (value == null) {
          await _storage.remove(e.key);
        } else {
          await _storage.write(e.key, value);
        }
      }
    } catch (_) {
      _forget();
      rethrow;
    }
  }

  void _forget() {
    _written.clear();
    _writtenRecords.clear();
  }

  static Map<String, List<Record>> _groupByMonth(List<Record> records) {
    final result = <String, List<Record>>{};
    for (final r in records) {
      (result[monthKey(r.date)] ??= []).add(r);
    }
    return result;
  }

  static bool _sameObjects(List<Record> a, List<Record> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}
