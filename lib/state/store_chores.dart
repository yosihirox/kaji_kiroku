part of 'app_store.dart';

/// 家事と、実施記録・スタンプの操作。
mixin _ChoreActions on _StoreCore {
  // ---- 家事 ----

  /// 新しい家事の ID を作る。
  String newChoreId() => _newId();

  /// 家事を追加する。同じ ID があれば置き換える。
  void saveChore(Chore chore) {
    final i = _data.chores.indexWhere((c) => c.id == chore.id);
    if (i >= 0) {
      _data.chores[i] = chore;
    } else {
      _data.chores.add(chore);
      _nextCheer();
    }
    _changed();
  }

  Chore addFromTemplate(ChoreTemplate template) {
    final chore = _fromTemplate(template);
    _data.chores.add(chore);
    _nextCheer();
    _changed();
    return chore;
  }

  /// 家事を消す。これまでの記録がある家事は、「がんばり」に残すため一覧から隠すだけにする。
  void deleteChore(String id) {
    final hasHistory = _data.records.any((r) => r.choreId == id && r.isDone);
    if (hasHistory) {
      _data.chores = [
        for (final c in _data.chores)
          c.id == id ? c.copyWith(archived: true) : c,
      ];
    } else {
      _data.chores.removeWhere((c) => c.id == id);
      _data.records.removeWhere((r) => r.choreId == id);
    }
    _changed();
  }

  // ---- 記録 ----

  /// 予定の1回分を完了にする。[doneById] を省くと、この端末を使っている人。
  Record complete(Occurrence o, {String? doneById}) =>
      _resolve(o, RecordStatus.done, doneById ?? currentMemberId);

  /// まだの分をまとめて完了にする（やった日時はいま）。取り消し用に記録を返す。
  List<Record> completeAll(Iterable<Occurrence> items, {String? doneById}) {
    final created = <Record>[];
    final by = doneById ?? currentMemberId;
    for (final o in items) {
      if (!o.isPending) continue;
      created.add(_resolve(o, RecordStatus.done, by, notify: false));
    }
    if (created.isNotEmpty) _changed();
    return created;
  }

  /// まとめて記録を取り消す。
  void undoRecords(Iterable<String> recordIds) {
    final ids = recordIds.toSet();
    if (ids.isEmpty) return;
    _data.records.removeWhere((r) => ids.contains(r.id));
    _data.thanks.removeWhere((t) => ids.contains(t.recordId));
    _changed();
  }

  /// 今回はやらない。
  Record skip(Occurrence o) => _resolve(o, RecordStatus.skipped, null);

  /// まだの分をまとめてスキップする。取り消し用に記録を返す。
  List<Record> skipAll(Iterable<Occurrence> items) {
    final created = <Record>[];
    for (final o in items) {
      if (!o.isPending) continue;
      created.add(_resolve(o, RecordStatus.skipped, null, notify: false));
    }
    if (created.isNotEmpty) _changed();
    return created;
  }

  Record _resolve(
    Occurrence o,
    RecordStatus status,
    String? doneById, {
    bool notify = true,
  }) {
    // 「やった日からN日後」は予定日がやった日で決まるので、記録は今日の分として残す。
    final date = o.chore.repeat.type == RepeatType.afterDone
        ? today
        : dateOnly(o.date);
    _data.records.removeWhere(
      (r) => r.choreId == o.chore.id && !r.unplanned && r.date == date,
    );
    final record = Record(
      id: _newId(),
      choreId: o.chore.id,
      date: date,
      status: status,
      doneById: doneById,
      at: now,
    );
    _data.records.add(record);
    if (status == RecordStatus.done) _nextCheer();
    if (notify) _changed();
    return record;
  }

  /// 記録を取り消す（未完了に戻す）。スタンプも一緒に消える。
  void undoRecord(String recordId) {
    _data.records.removeWhere((r) => r.id == recordId);
    _data.thanks.removeWhere((t) => t.recordId == recordId);
    _changed();
  }

  /// 実際にやった人を付け替える。
  void setDoneBy(String recordId, String memberId) {
    final i = _data.records.indexWhere((r) => r.id == recordId);
    if (i < 0) return;
    final r = _data.records[i];
    _data.records[i] = Record(
      id: r.id,
      choreId: r.choreId,
      date: r.date,
      status: RecordStatus.done,
      doneById: memberId,
      at: r.at,
      unplanned: r.unplanned,
      note: r.note,
    );
    _changed();
  }

  /// 予定にない家事を「やったよ」と記録する。
  Record recordUnplanned(Chore chore, {String? doneById, String note = ''}) {
    final record = Record(
      id: _newId(),
      choreId: chore.id,
      date: today,
      status: RecordStatus.done,
      doneById: doneById ?? currentMemberId,
      at: now,
      unplanned: true,
      note: note,
    );
    _data.records.add(record);
    _nextCheer();
    _changed();
    return record;
  }

  /// 名前だけで予定外の家事を記録する。同じ名前の家事があればそれに付ける。
  Record recordUnplannedByName(
    String name,
    String genreId, {
    String? doneById,
  }) {
    final trimmed = name.trim();
    var chore = _data.chores
        .where(
          (c) => c.name == trimmed && (!c.archived || c.genreId == genreId),
        )
        .firstOrNull;
    if (chore == null) {
      chore = Chore(
        id: _newId(),
        name: trimmed,
        genreId: genreId,
        start: today,
        archived: true,
      );
      _data.chores.add(chore);
    }
    return recordUnplanned(chore, doneById: doneById);
  }

  // ---- スタンプ ----

  List<Thanks> thanksFor(String recordId) =>
      _data.thanks.where((t) => t.recordId == recordId).toList();

  /// この端末を使っている人から、記録にスタンプを送る。
  /// 同じスタンプをもう一度送ると取り消し、別のスタンプなら付け替える。
  void toggleThanks(String recordId, String stamp) {
    final from = currentMemberId;
    if (from == null || recordById(recordId) == null) return;
    final mine = _data.thanks
        .where((t) => t.recordId == recordId && t.fromId == from)
        .firstOrNull;
    _data.thanks.removeWhere((t) => t.recordId == recordId && t.fromId == from);
    if (mine?.stamp != stamp) {
      _data.thanks.add(
        Thanks(
          id: _newId(),
          recordId: recordId,
          fromId: from,
          stamp: stamp,
          at: now,
        ),
      );
    }
    _changed();
  }
}
