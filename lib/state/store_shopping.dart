part of 'app_store.dart';

/// 買い物リストの操作。
mixin _ShoppingActions on _StoreCore, _ChoreActions {
  // ---- 買い物 ----

  List<ShoppingList> get shoppingLists =>
      [..._data.lists]..sort((a, b) => a.order.compareTo(b.order));

  /// リストの中の、まだ買っていない品物（追加した順）。
  List<ShoppingItem> shoppingItems(String listId) =>
      _data.items.where((i) => i.listId == listId && !i.isBought).toList()
        ..sort((a, b) => a.addedAt.compareTo(b.addedAt));

  /// すべてのリストの、まだカゴに入れていない品物の数。
  int get shoppingTodoCount =>
      _data.items.where((i) => !i.isBought && !i.inCart).length;

  ShoppingList addShoppingList(String name) {
    final maxOrder = _data.lists.fold<int>(-1, (m, l) => max(m, l.order));
    final list = ShoppingList(
      id: _newId(),
      name: name.trim(),
      order: maxOrder + 1,
    );
    _data.lists.add(list);
    _changed();
    return list;
  }

  void renameShoppingList(String id, String name) {
    final i = _data.lists.indexWhere((l) => l.id == id);
    if (i < 0) return;
    _data.lists[i] = _data.lists[i].copyWith(name: name.trim());
    _changed();
  }

  /// リストを中の品物ごと消す。最後の1つは消せない。
  void deleteShoppingList(String id) {
    if (_data.lists.length <= 1) return;
    _data.lists.removeWhere((l) => l.id == id);
    _data.items.removeWhere((i) => i.listId == id);
    _changed();
  }

  /// 品物を追加する。同じ名前がまだ残っていれば、それを返すだけにする。
  ShoppingItem? addShoppingItem(
    String listId,
    String name, {
    String note = '',
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final existing = _data.items
        .where((i) => i.listId == listId && !i.isBought && i.name == trimmed)
        .firstOrNull;
    if (existing != null) return existing;
    final item = ShoppingItem(
      id: _newId(),
      listId: listId,
      name: trimmed,
      note: note.trim(),
      addedById: currentMemberId,
      addedAt: now,
    );
    _data.items.add(item);
    _changed();
    return item;
  }

  void updateShoppingItem(
    String id, {
    String? name,
    String? note,
    bool? inCart,
  }) {
    final i = _data.items.indexWhere((x) => x.id == id);
    if (i < 0) return;
    _data.items[i] = _data.items[i].copyWith(
      name: name?.trim(),
      note: note?.trim(),
      inCart: inCart,
    );
    _changed();
  }

  /// 品物の数と単位を決める。[quantity] が null なら数を外す。
  void setShoppingQuantity(String id, int? quantity, {String? unit}) {
    final i = _data.items.indexWhere((x) => x.id == id);
    if (i < 0) return;
    final q = quantity == null || quantity <= 0 ? null : quantity;
    _data.items[i] = _data.items[i].copyWith(
      quantity: q,
      unit: unit ?? _data.items[i].unit,
    );
    _changed();
  }

  void removeShoppingItem(String id) {
    _data.items.removeWhere((i) => i.id == id);
    _changed();
  }

  /// 追加の候補。よく買うものを先に、足りなければ定番を足す。
  List<String> shoppingSuggestions(String listId, {int limit = 12}) {
    final current = {
      for (final i in _data.items)
        if (i.listId == listId && !i.isBought) i.name,
    };
    final counts = <String, int>{};
    final lastBought = <String, DateTime>{};
    for (final i in _data.items) {
      if (!i.isBought || i.listId != listId) continue;
      counts[i.name] = (counts[i.name] ?? 0) + 1;
      final at = i.boughtAt!;
      if (lastBought[i.name]?.isBefore(at) ?? true) lastBought[i.name] = at;
    }
    final history = counts.keys.toList()
      ..sort((a, b) {
        final c = counts[b]!.compareTo(counts[a]!);
        return c != 0 ? c : lastBought[b]!.compareTo(lastBought[a]!);
      });
    final isFirstList =
        shoppingLists.isNotEmpty && shoppingLists.first.id == listId;
    final result = <String>[];
    for (final name in [...history, if (isFirstList) ...shoppingStarters]) {
      if (current.contains(name) || result.contains(name)) continue;
      result.add(name);
      if (result.length >= limit) break;
    }
    return result;
  }

  /// カゴに入れた品物を購入済みにして、「買い出し」1件として記録する。
  /// カゴが空なら何もしない。
  ShoppingTrip? finishShopping(String listId, {String? doneById}) {
    final list = _data.lists.where((l) => l.id == listId).firstOrNull;
    final inCart = _data.items
        .where((i) => i.listId == listId && !i.isBought && i.inCart)
        .toList();
    if (list == null || inCart.isEmpty) return null;
    final who = doneById ?? currentMemberId;
    final at = now;
    final ids = {for (final i in inCart) i.id};
    _data.items = [
      for (final i in _data.items)
        ids.contains(i.id)
            ? i.copyWith(inCart: false, boughtById: who, boughtAt: at)
            : i,
    ];
    _pruneBoughtHistory();

    var chore = choreById(shoppingTripChoreId);
    if (chore == null) {
      chore = Chore(
        id: shoppingTripChoreId,
        name: '買い出し',
        genreId: shoppingGenreId,
        start: today,
        archived: true,
      );
      _data.chores.add(chore);
    }
    final record = recordUnplanned(
      chore,
      doneById: who,
      note: '${list.name}・${inCart.length}点',
    );
    return ShoppingTrip(recordId: record.id, itemIds: ids.toList());
  }

  /// 「買い物おわり」を取り消して、品物をカゴに戻す。
  void undoShopping(ShoppingTrip trip) {
    final ids = trip.itemIds.toSet();
    _data.items = [
      for (final i in _data.items)
        ids.contains(i.id)
            ? i.copyWith(inCart: true, boughtById: null, boughtAt: null)
            : i,
    ];
    undoRecord(trip.recordId);
  }

  void _pruneBoughtHistory() {
    final bought = _data.items.where((i) => i.isBought).toList()
      ..sort((a, b) => b.boughtAt!.compareTo(a.boughtAt!));
    if (bought.length <= _boughtHistoryLimit) return;
    final drop = {for (final i in bought.skip(_boughtHistoryLimit)) i.id};
    _data.items.removeWhere((i) => drop.contains(i.id));
  }
}
