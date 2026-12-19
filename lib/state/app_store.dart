/// アプリの状態を持ち、変更を画面に知らせて保存するクラス。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/app_data.dart';
import '../data/app_repository.dart';
import '../data/storage.dart';
import '../domain/agenda.dart';
import '../domain/catalog.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/notifications.dart';
import '../domain/recurrence.dart';
import '../domain/report.dart';

part 'store_chores.dart';
part 'store_family.dart';
part 'store_messages.dart';
part 'store_settings.dart';
part 'store_shopping.dart';

/// 「買い物おわり」を取り消すための控え。
class ShoppingTrip {
  const ShoppingTrip({required this.recordId, required this.itemIds});
  final String recordId;
  final List<String> itemIds;
  int get count => itemIds.length;
}

/// メッセージを出しておく日数。
const messageDays = 7;

/// 買った品物の履歴を残す件数。
const _boughtHistoryLimit = 400;

/// アプリの状態。操作は、まとまりごとに別のファイル（part）に分けてある。
///
/// - `app_store.dart`（このファイル）: 読み込みと保存、時刻、画面が読む値
/// - `store_family.dart`: はじめての設定、家族、ジャンル
/// - `store_chores.dart`: 家事、実施記録、スタンプ
/// - `store_shopping.dart`: 買い物
/// - `store_messages.dart`: メッセージ
/// - `store_settings.dart`: 設定、データの書き出し・読み込み
class AppStore extends _StoreCore
    with
        _FamilyActions,
        _ChoreActions,
        _ShoppingActions,
        _MessageActions,
        _SettingsActions {
  AppStore(super.storage, {super.clock, super.random});
}

/// 状態の土台。データを持ち、変更を画面に知らせて保存する。
abstract class _StoreCore extends ChangeNotifier {
  /// [random] は、ねぎらいのひとことをえらぶ乱数（画面の見本を作るときに固定する）。
  _StoreCore(
    KeyValueStorage storage, {
    DateTime Function()? clock,
    Random? random,
  }) : _repository = AppRepository(storage),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random();

  final AppRepository _repository;
  final DateTime Function() _clock;
  final Random _random;
  var _cheerIndex = 0;
  var _seq = 0;

  AppData _data = AppData();
  Future<void> _saving = Future.value();
  Agenda? _agenda;
  DateTime? _lastToday;

  // ---- 読み込みと保存 ----

  /// 保存してあるデータを読む。前の版の形（全部が1つの文字列）なら引き継ぐ。
  Future<void> load() async {
    final loaded = await _repository.load();
    _data = loaded.data;
    _lastToday = today;
    _agenda = null;
    notifyListeners();
    // 前の版から引き継いだデータは、すぐに新しい形で保存しておく。
    if (loaded.migrated) _save();
  }

  /// 保存が終わるまで待つ（テスト用）。
  Future<void> flush() => _saving;

  void _changed() {
    _agenda = null;
    notifyListeners();
    _save();
  }

  void _save() {
    // いまの中身は、ここで写し取っておく（書き込みは前の保存が終わってから）。
    final writes = _repository.prepare(_data);
    if (writes.isEmpty) return;
    _saving = _saving.then((_) async {
      try {
        await _repository.commit(writes);
      } catch (_) {
        // 保存に失敗しても、画面の操作は続けられるようにする。
      }
    });
  }

  String _newId() {
    final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final s = (_seq++).toRadixString(36);
    final r = _random.nextInt(1 << 20).toRadixString(36);
    return '$t-$s$r';
  }

  /// ひな形から家事を作る（はじめての設定と、家事の追加で使う）。
  Chore _fromTemplate(ChoreTemplate t) => Chore(
    id: _newId(),
    name: t.name,
    genreId: t.genreId,
    start: t.startFor(today),
    repeat: t.repeat,
    dueMinutes: t.dueMinutes,
  );

  // ---- ねぎらいのひとこと ----

  /// ホームの「がんばり」枠に出す、ねぎらいのひとこと。
  String get cheerMessage => cheerMessages[_cheerIndex % cheerMessages.length];

  /// ひとことを、いまとは別のものに入れ替える（画面への知らせは呼ぶ側で）。
  void _nextCheer() {
    final n = cheerMessages.length;
    if (n < 2) return;
    _cheerIndex = (_cheerIndex + 1 + _random.nextInt(n - 1)) % n;
  }

  /// ホームのタブに戻ってきたときなどに、ひとことを入れ替える。保存はしない。
  void shuffleCheer() {
    _nextCheer();
    notifyListeners();
  }

  // ---- 時刻 ----

  DateTime get now => _clock();
  DateTime get today => dateOnly(_clock());

  /// 日付が変わっていたら画面を更新する。アプリを開いたままの夜越しに備える。
  void refreshClock() {
    final t = today;
    if (_lastToday != null && _lastToday == t) return;
    _lastToday = t;
    _agenda = null;
    notifyListeners();
  }

  // ---- 参照 ----

  bool get onboarded => _data.onboarded;
  Appearance get appearance => _data.appearance;
  NotificationSettings get notifications => _data.notifications;

  List<Member> get members => List.unmodifiable(_data.members);
  String? get currentMemberId => _data.currentMemberId;
  Member? get currentMember => memberById(_data.currentMemberId);

  Member? memberById(String? id) {
    if (id == null) return null;
    for (final m in _data.members) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 並び順どおりの全ジャンル。
  List<Genre> get genres =>
      [..._data.genres]..sort((a, b) => a.order.compareTo(b.order));

  List<Genre> get visibleGenres => genres.where((g) => !g.hidden).toList();

  /// ジャンルを引く。消えていたら「その他」を返す。
  Genre genreById(String id) {
    Genre? other;
    for (final g in _data.genres) {
      if (g.id == id) return g;
      if (g.id == otherGenreId) other = g;
    }
    return other ?? _data.genres.first;
  }

  /// 一覧に出す家事（名前順）。
  List<Chore> get chores =>
      _data.chores.where((c) => !c.archived).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  Chore? choreById(String id) {
    for (final c in _data.chores) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Record> get records => List.unmodifiable(_data.records);

  Record? recordById(String id) {
    for (final r in _data.records) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// ホーム画面のやること。変更があるまで使い回す。
  Agenda get agenda => _agenda ??= buildAgenda(
    chores: _data.chores,
    records: _data.records,
    today: today,
    genreOrder: _genreOrder,
    doneLast: _data.doneMovesToBottom,
  );

  /// ジャンルの並び順（やることを並べるときに使う）。
  Map<String, int> get _genreOrder {
    final list = genres;
    return {for (var i = 0; i < list.length; i++) list[i].id: i};
  }

  /// 下のタブに出すバッジの件数。
  int get badgeCount => agenda.pendingCount(
    memberId: notifications.badgeMineOnly ? currentMemberId : null,
  );

  DateTime? nextDue(Chore chore) => nextDueDate(chore, _data.records, today);

  /// 繰り返しの次回を確かめるための「最後に手をつけた日」。
  DateTime? lastTouched(String choreId) =>
      lastTouchedDate(choreId, _data.records);

  Report report(ReportPeriod period) => buildReport(
    members: _data.members,
    chores: _data.chores,
    records: _data.records,
    thanks: _data.thanks,
    period: period,
  );

  List<PlannedNotice> get plannedNotices => planNotices(
    agenda: agenda,
    settings: notifications,
    memberId: currentMemberId,
    messages: _data.messages,
    members: _data.members,
  );

  /// ホームで日付をえらんだときの、その日の家事。
  AgendaDay dayItems(DateTime date) => buildDayItems(
    chores: _data.chores,
    records: _data.records,
    date: date,
    genreOrder: _genreOrder,
    doneLast: _data.doneMovesToBottom,
  );

  /// 期間で絞り込んだときの1日分。1週間の中はホームと同じ並びを使う。
  AgendaDay dayForFilter(DateTime date) {
    final d = dateOnly(date);
    final offset = daysBetween(today, d);
    final days = agenda.days;
    if (offset >= 0 && offset < days.length) return days[offset];
    return dayItems(d);
  }

  /// 今日家事をした人と件数（多い順）。
  List<MemberCount> get todayDoneCounts => doneCountsBetween(
    members: _data.members,
    records: _data.records,
    from: today,
    to: today,
  );

  /// 直近1週間（今日を含む7日）の、人ごとの件数（多い順）。
  List<MemberCount> get weekDoneCounts => doneCountsBetween(
    members: _data.members,
    records: _data.records,
    from: addDays(today, -(messageDays - 1)),
    to: today,
  );
}
