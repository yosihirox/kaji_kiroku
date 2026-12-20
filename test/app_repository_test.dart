// 保存をまとまりごとに分ける仕組みのテスト。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kaji_kiroku/data/app_data.dart';
import 'package:kaji_kiroku/data/app_repository.dart';
import 'package:kaji_kiroku/data/storage.dart';
import 'package:kaji_kiroku/domain/catalog.dart';
import 'package:kaji_kiroku/domain/models.dart';
import 'package:kaji_kiroku/domain/recurrence.dart';
import 'package:kaji_kiroku/state/app_store.dart';

/// 書き込みと削除を数える保存先。[failing] の間は書き込みに失敗する。
class CountingStorage extends MemoryStorage {
  CountingStorage([super.initial]);

  final writes = <String>[];
  final removes = <String>[];
  bool failing = false;

  @override
  Future<void> write(String key, String value) async {
    if (failing) throw StateError('書けません');
    writes.add(key);
    await super.write(key, value);
  }

  @override
  Future<void> remove(String key) async {
    removes.add(key);
    await super.remove(key);
  }
}

void main() {
  var now = DateTime(2026, 11, 11, 18, 30);
  late CountingStorage storage;
  late AppStore store;

  Future<AppStore> open() async {
    final s = AppStore(storage, clock: () => now);
    await s.load();
    return s;
  }

  Chore addDaily(AppStore s, String name) {
    final chore = Chore(
      id: name,
      name: name,
      genreId: 'cleaning',
      start: DateTime(2026, 10, 1),
      repeat: const Repeat.daily(),
    );
    s.saveChore(chore);
    return chore;
  }

  setUp(() async {
    now = DateTime(2026, 11, 11, 18, 30);
    storage = CountingStorage();
    store = await open();
    store.completeOnboarding(
      myName: 'なな',
      familyNames: ['しろくま'],
      templates: choreTemplates.where((t) => t.starter).toList(),
    );
    await store.flush();
    storage.writes.clear();
  });

  test('まとまりごとのキーに分かれて保存される', () {
    expect(
      storage.values.keys,
      containsAll([
        AppRepository.metaKey,
        AppRepository.choresKey,
        AppRepository.shoppingKey,
        AppRepository.socialKey,
      ]),
    );
    expect(storage.values.containsKey(AppRepository.blobKey), isFalse);
    final meta =
        jsonDecode(storage.values[AppRepository.metaKey]!)
            as Map<String, dynamic>;
    expect(meta.containsKey('chores'), isFalse);
    expect(meta.containsKey('records'), isFalse);
    expect(meta['recordMonths'], isEmpty);
  });

  test('家事を完了にすると、その月の記録と月の一覧だけを書く', () async {
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    expect(storage.writes, [
      '${AppRepository.recordsPrefix}2026-11',
      AppRepository.metaKey,
    ]);

    // 同じ月の2件目は、月の一覧も変わらないので記録だけ。
    storage.writes.clear();
    store.complete(
      store.agenda.todayItems.items.firstWhere((o) => o.isPending),
    );
    await store.flush();
    expect(storage.writes, ['${AppRepository.recordsPrefix}2026-11']);
  });

  test('ほかの月の記録は書き直さない', () async {
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    now = DateTime(2026, 12, 2, 9);
    store.refreshClock();
    storage.writes.clear();
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    expect(storage.writes, [
      '${AppRepository.recordsPrefix}2026-12',
      AppRepository.metaKey,
    ]);
  });

  test('買い物や設定の変更では、記録や家事を書かない', () async {
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    storage.writes.clear();

    store.addShoppingItem(store.shoppingLists.first.id, '牛乳');
    await store.flush();
    expect(storage.writes, [AppRepository.shoppingKey]);

    storage.writes.clear();
    store.setAppearance(Appearance.dark);
    await store.flush();
    expect(storage.writes, [AppRepository.metaKey]);
  });

  test('開き直しても同じ中身で、何も変えなければ何も書かない', () async {
    addDaily(store, 'お風呂掃除');
    final first = store.agenda.todayItems.items.first;
    final record = store.complete(first);
    store.toggleThanks(record.id, stampKeys.first);
    store.sendMessage(store.members.last.id, 'ありがとう！');
    store.addShoppingItem(store.shoppingLists.first.id, '牛乳');
    now = DateTime(2026, 12, 2, 9);
    store.refreshClock();
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    final before = store.exportData();

    storage.writes.clear();
    final again = await open();
    expect(jsonDecode(again.exportData()), jsonDecode(before));
    expect(again.records.length, 2);

    // 読んだだけ・同じ値の設定では、書き込みは起きない。
    again.setAppearance(again.appearance);
    again.updateNotifications(again.notifications);
    await again.flush();
    expect(storage.writes, isEmpty);
  });

  test('記録がなくなった月は、保存先からも消える', () async {
    final record = store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    final key = '${AppRepository.recordsPrefix}2026-11';
    expect(storage.values.containsKey(key), isTrue);

    store.undoRecord(record.id);
    await store.flush();
    expect(storage.removes, [key]);
    expect(storage.values.containsKey(key), isFalse);
    final again = await open();
    expect(again.records, isEmpty);
  });

  test('0.4 までの1つにまとまったデータを引き継ぎ、元のデータは残す', () async {
    store.complete(store.agenda.todayItems.items.first);
    final blob = store.exportData();
    final old = CountingStorage({AppRepository.blobKey: blob});
    final migrated = AppStore(old, clock: () => now);
    await migrated.load();
    await migrated.flush();

    expect(jsonDecode(migrated.exportData()), jsonDecode(blob));
    expect(old.values[AppRepository.blobKey], blob);
    expect(old.values.containsKey(AppRepository.metaKey), isTrue);
    expect(
      old.values.containsKey('${AppRepository.recordsPrefix}2026-11'),
      isTrue,
    );

    // 次からは分けた形を読む（前の形のデータが残っていても、そちらは使わない）。
    migrated.setAppearance(Appearance.dark);
    await migrated.flush();
    final again = AppStore(old, clock: () => now);
    await again.load();
    expect(again.appearance, Appearance.dark);
    expect(again.records.length, 1);
  });

  test('書き込みに失敗したら、次の保存で書けなかった分も書き直す', () async {
    storage.failing = true;
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    expect(
      storage.values.containsKey('${AppRepository.recordsPrefix}2026-11'),
      isFalse,
    );

    storage.failing = false;
    store.addShoppingItem(store.shoppingLists.first.id, '牛乳');
    await store.flush();
    final again = await open();
    expect(again.records.length, 1);
    expect(again.shoppingTodoCount, 1);
  });

  test('月の記録が1つ壊れていても、ほかは読めて、壊れた分は別の場所に残る', () async {
    store.complete(store.agenda.todayItems.items.first);
    now = DateTime(2026, 12, 2, 9);
    store.refreshClock();
    store.complete(store.agenda.todayItems.items.first);
    await store.flush();
    final key = '${AppRepository.recordsPrefix}2026-11';
    storage.values[key] = '[こわれている';

    final again = await open();
    expect(again.onboarded, isTrue);
    expect(again.chores, isNotEmpty);
    expect(again.records.single.date.month, 12);
    expect(storage.values['$key${AppRepository.brokenSuffix}'], '[こわれている');
  });

  test('バックアップの形は変わらない（1つの JSON）', () {
    store.complete(store.agenda.todayItems.items.first);
    final json = jsonDecode(store.exportData()) as Map<String, dynamic>;
    expect(json['version'], currentDataVersion);
    expect(json['records'], hasLength(1));
    expect(json['chores'], isNotEmpty);
  });
}
