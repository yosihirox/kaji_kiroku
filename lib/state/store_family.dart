part of 'app_store.dart';

/// はじめての設定・家族・ジャンルの操作。
mixin _FamilyActions on _StoreCore {
  // ---- はじめての設定 ----

  /// 名前と家族、最初の家事を登録して使い始める。
  void completeOnboarding({
    required String myName,
    List<String> familyNames = const [],
    List<ChoreTemplate> templates = const [],
    int? myColor,
    List<int?> familyColors = const [],
    bool? showHomeCheer,
  }) {
    // 名前と色の組。色をえらんでいなければ、空いている色を順に当てる。
    final entries = <(String, int?)>[
      (myName.trim(), myColor),
      for (var i = 0; i < familyNames.length; i++)
        (
          familyNames[i].trim(),
          i < familyColors.length ? familyColors[i] : null,
        ),
    ].where((e) => e.$1.isNotEmpty).toList();
    if (entries.isEmpty) entries.add(('わたし', myColor));
    final used = {for (final e in entries) ?e.$2};
    final free = memberColors.where((c) => !used.contains(c)).toList();
    var next = 0;
    _data.members = [
      for (var i = 0; i < entries.length; i++)
        Member(
          id: _newId(),
          name: entries[i].$1,
          color:
              entries[i].$2 ??
              (next < free.length
                  ? free[next++]
                  : memberColors[i % memberColors.length]),
        ),
    ];
    _data.currentMemberId = _data.members.first.id;
    for (final t in templates) {
      _data.chores.add(_fromTemplate(t));
    }
    if (_data.lists.isEmpty) _data.lists = defaultShoppingLists();
    // ホームの「がんばり」枠を出すか。えらんでいなければ、いまの設定のまま。
    if (showHomeCheer != null) _data.showHomeCheer = showHomeCheer;
    _data.onboarded = true;
    _changed();
  }

  // ---- メンバー ----

  Member addMember(String name) {
    final used = {for (final m in _data.members) m.color};
    final color = memberColors.firstWhere(
      (c) => !used.contains(c),
      orElse: () => memberColors[_data.members.length % memberColors.length],
    );
    final member = Member(id: _newId(), name: name.trim(), color: color);
    _data.members.add(member);
    _data.currentMemberId ??= member.id;
    _changed();
    return member;
  }

  void updateMember(String id, {String? name, int? color}) {
    final i = _data.members.indexWhere((m) => m.id == id);
    if (i < 0) return;
    _data.members[i] = _data.members[i].copyWith(
      name: name?.trim(),
      color: color,
    );
    _changed();
  }

  /// メンバーを外す。過去の記録は「がんばり」に残る。最後の1人は外せない。
  void removeMember(String id) {
    if (_data.members.length <= 1) return;
    _data.members.removeWhere((m) => m.id == id);
    _data.chores = [
      for (final c in _data.chores)
        c.assigneeId == id ? c.copyWith(assigneeId: null) : c,
    ];
    if (_data.currentMemberId == id) {
      _data.currentMemberId = _data.members.first.id;
    }
    _changed();
  }

  void setCurrentMember(String id) {
    if (memberById(id) == null || _data.currentMemberId == id) return;
    _data.currentMemberId = id;
    _changed();
  }

  // ---- ジャンル ----

  Genre addGenre(String name, String icon, int color) {
    final maxOrder = _data.genres.fold<int>(-1, (m, g) => max(m, g.order));
    final genre = Genre(
      id: _newId(),
      name: name.trim(),
      icon: icon,
      color: color,
      order: maxOrder + 1,
    );
    _data.genres.add(genre);
    _changed();
    return genre;
  }

  void updateGenre(
    String id, {
    String? name,
    String? icon,
    int? color,
    bool? hidden,
  }) {
    final i = _data.genres.indexWhere((g) => g.id == id);
    if (i < 0) return;
    _data.genres[i] = _data.genres[i].copyWith(
      name: name?.trim(),
      icon: icon,
      color: color,
      hidden: hidden,
    );
    _changed();
  }

  /// 自作のジャンルを消す。中の家事は「その他」に移す。
  void deleteGenre(String id) {
    final genre = _data.genres.where((g) => g.id == id).firstOrNull;
    if (genre == null || genre.builtIn) return;
    _data.chores = [
      for (final c in _data.chores)
        c.genreId == id ? c.copyWith(genreId: otherGenreId) : c,
    ];
    _data.genres.removeWhere((g) => g.id == id);
    final muted = {..._data.notifications.mutedGenreIds}..remove(id);
    _data.notifications = _data.notifications.copyWith(mutedGenreIds: muted);
    _changed();
  }

  /// ジャンルを並べ替える。位置は [genres]（並び順どおり）での番号。
  void reorderGenres(int oldIndex, int newIndex) {
    final sorted = genres;
    if (oldIndex < 0 || oldIndex >= sorted.length) return;
    final moved = sorted.removeAt(oldIndex);
    sorted.insert(newIndex.clamp(0, sorted.length), moved);
    _data.genres = [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(order: i),
    ];
    _changed();
  }
}
