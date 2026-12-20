// 画面を実際に操作して確かめるテスト。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaji_kiroku/app.dart';
import 'package:kaji_kiroku/data/backup_files.dart';
import 'package:kaji_kiroku/data/storage.dart';
import 'package:kaji_kiroku/domain/catalog.dart';
import 'package:kaji_kiroku/domain/dates.dart';
import 'package:kaji_kiroku/domain/models.dart';
import 'package:kaji_kiroku/domain/notifications.dart';
import 'package:kaji_kiroku/domain/recurrence.dart';
import 'package:kaji_kiroku/notify/notice_sync.dart';
import 'package:kaji_kiroku/notify/notifier.dart';
import 'package:kaji_kiroku/state/app_store.dart';

/// 2026-11-11（水）の夕方、という設定。
final _now = DateTime(2026, 11, 11, 18, 30);

Future<AppStore> _newStore([MemoryStorage? storage]) async {
  final store = AppStore(storage ?? MemoryStorage(), clock: () => _now);
  await store.load();
  return store;
}

/// はじめての設定を済ませ、最初の家事が入った状態。
Future<AppStore> _readyStore([MemoryStorage? storage]) async {
  final store = await _newStore(storage);
  store.completeOnboarding(
    myName: 'なな',
    familyNames: ['しろくま'],
    templates: choreTemplates.where((t) => t.starter).toList(),
  );
  return store;
}

Future<void> _pumpApp(
  WidgetTester tester,
  AppStore store, {
  Size size = const Size(390, 844),
  double textScale = 1,
  NoticeSync? notices,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(KajiApp(store: store, notices: notices));
  await tester.pumpAndSettle();
}

/// 下のタブを切り替える。
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// 出ているお知らせ（スナックバー）が消えるまで待つ。
Future<void> _waitNotice(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('はじめての設定を終えると、ホームが開いて保存される', (tester) async {
    final storage = MemoryStorage();
    final store = await _newStore(storage);
    await _pumpApp(tester, store);

    expect(find.text('家事きろく'), findsOneWidget);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();

    // 名前を入れるまでは進めない
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'つぎへ'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField).at(0), 'なな');
    await tester.enterText(find.byType(TextField).at(1), 'しろくま');
    await tester.pump();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();

    // 「がんばり」枠を出すか。2人なので「表示する」がおすすめ
    expect(find.text('ホームに「がんばり」を出しますか？'), findsOneWidget);
    expect(find.text('おすすめ'), findsOneWidget);
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();

    final starters = choreTemplates.where((t) => t.starter).length;
    await tester.tap(find.text('$starters件の家事ではじめる'));
    await tester.pumpAndSettle();
    expect(store.showHomeCheer, isTrue);

    expect(find.byTooltip('カレンダーで日付をえらぶ'), findsOneWidget);
    expect(store.onboarded, isTrue);
    expect(store.members.map((m) => m.name), ['なな', 'しろくま']);
    expect(store.currentMember?.name, 'なな');
    expect(store.chores, hasLength(starters));

    // 開き直しても残っている
    await store.flush();
    final reopened = await _newStore(storage);
    expect(reopened.onboarded, isTrue);
    expect(reopened.chores, hasLength(starters));
  });

  testWidgets('丸をタップすると完了になり、取り消せる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    final pending = find.byTooltip('完了にする').evaluate().length;
    expect(pending, greaterThan(0));

    await tester.tap(find.byTooltip('完了にする').first);
    await tester.pumpAndSettle();
    expect(store.records, hasLength(1));
    expect(store.records.single.isDone, isTrue);
    expect(store.records.single.doneById, store.currentMemberId);
    expect(find.byTooltip('完了にする'), findsNWidgets(pending - 1));
    expect(find.byTooltip('完了を取り消す'), findsOneWidget);

    await tester.tap(find.text('取り消す'));
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(find.byTooltip('完了にする'), findsNWidgets(pending));
    await _waitNotice(tester);
  });

  testWidgets('家族がやった家事として記録できる', (tester) async {
    final store = await _readyStore();
    final kuma = store.members[1];
    await _pumpApp(tester, store);

    // 家事の行をタップ → やった人をえらぶ
    await tester.tap(find.text('食器洗い').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(kuma.name).last);
    await tester.pumpAndSettle();

    expect(store.records.single.doneById, kuma.id);
    await _waitNotice(tester);
  });

  testWidgets('予定になかった家事を「ついでに」記録できる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);

    await tester.tap(find.text('やったことを記録'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '玄関の掃き掃除');
    await tester.pumpAndSettle();
    final button = find.text('「玄関の掃き掃除」を記録');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final record = store.records.single;
    expect(record.unplanned, isTrue);
    expect(record.isDone, isTrue);
    expect(store.choreById(record.choreId)?.name, '玄関の掃き掃除');
    // 今日のところに、やったこととして出る
    expect(find.text('玄関の掃き掃除'), findsOneWidget);
    await _waitNotice(tester);
  });

  testWidgets('やったことを記録: えらんでから「完了」でまとめて記録する', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);

    await tester.tap(find.text('やったことを記録'));
    await tester.pumpAndSettle();
    final names = [store.chores[0].name, store.chores[1].name];
    for (final name in names) {
      await tester.ensureVisible(find.text(name).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }
    // えらんだだけでは、まだ記録されない
    expect(store.records, isEmpty);

    await tester.ensureVisible(find.text('完了（2件）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完了（2件）'));
    await tester.pumpAndSettle();
    expect(store.records, hasLength(2));
    expect(store.records.every((r) => r.unplanned && r.isDone), isTrue);
    await _waitNotice(tester);
  });

  testWidgets('完了のお知らせは3秒で消え、タップやタブの切り替えでも消える', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    // 完了しても行は動かないので、右下のボタンに重ならないところまで送っておく
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();

    Future<void> complete() async {
      await tester.tap(find.byTooltip('完了にする').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('取り消す'), findsOneWidget);
    }

    // 何もしなくても3秒ほどで消える
    await complete();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('取り消す'), findsNothing);

    // 画面のどこかをタップすると消える
    await complete();
    await tester.tapAt(const Offset(5, 400));
    await tester.pumpAndSettle();
    expect(find.text('取り消す'), findsNothing);

    // タブを切り替えると消える
    await complete();
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    expect(find.text('取り消す'), findsNothing);
  });

  testWidgets('ホーム: カレンダーで日付をえらぶと、その日の家事が見られる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    final today = store.today;
    final other = today.day == 15 ? 14 : 15;

    // 欄外タップでは日付は変わらない
    await tester.tap(find.byTooltip('カレンダーで日付をえらぶ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$other'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('今日に戻る'), findsNothing);

    // 「決定」でその日に切り替わる
    await tester.tap(find.byTooltip('カレンダーで日付をえらぶ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$other'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(find.text('今日に戻る'), findsOneWidget);
    expect(
      find.text(formatDateLong(DateTime(today.year, today.month, other))),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('今日に戻る'));
    await tester.tap(find.text('今日に戻る'));
    await tester.pumpAndSettle();
    expect(find.text('今日に戻る'), findsNothing);
  });

  testWidgets('メッセージ: 送るとホームとがんばりに出て、送った本人だけが消せる', (tester) async {
    final store = await _readyStore();
    final kuma = store.members[1];
    // 今日いちばん家事をした人が、最初から宛先になる
    store.complete(store.agenda.todayItems.items.first, doneById: kuma.id);
    await _pumpApp(tester, store);

    await tester.tap(find.text('メッセージを送る'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'いつもありがとう！');
    await tester.pumpAndSettle();
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();

    final message = store.recentMessages.single;
    expect(message.toId, kuma.id);
    expect(message.fromId, store.currentMemberId);
    expect(find.textContaining('いつもありがとう！'), findsOneWidget);
    expect(find.byTooltip('メッセージを削除'), findsOneWidget);
    await _waitNotice(tester);

    await _openTab(tester, 'がんばり');
    expect(find.text('今週のメッセージ'), findsOneWidget);
    expect(find.textContaining('いつもありがとう！'), findsOneWidget);

    // 受け取った人には × が出ない
    store.setCurrentMember(kuma.id);
    await tester.pumpAndSettle();
    expect(find.byTooltip('メッセージを削除'), findsNothing);

    // 送った本人は、確かめてから消せる
    store.setCurrentMember(message.fromId);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('メッセージを削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('いいえ'));
    await tester.pumpAndSettle();
    expect(store.recentMessages, hasLength(1));
    await tester.tap(find.byTooltip('メッセージを削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('はい'));
    await tester.pumpAndSettle();
    expect(store.recentMessages, isEmpty);
  });

  testWidgets('買い物: 数は左に出て、左スワイプの「削除」で消せる', (tester) async {
    final store = await _readyStore();
    final list = store.shoppingLists.first.id;
    store.addShoppingItem(list, '牛乳');
    await _pumpApp(tester, store);
    await _openTab(tester, '買い物');

    await tester.tap(find.text('牛乳'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('2本'), findsOneWidget);
    expect(
      tester.getCenter(find.text('2本')).dx,
      lessThan(tester.getTopLeft(find.text('牛乳')).dx),
    );

    // 「よく買うもの」をしまう
    expect(find.text('卵'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('卵'), findsNothing);

    expect(find.text('削除'), findsNothing);
    await tester.drag(find.text('牛乳'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(store.shoppingItems(list), isEmpty);
  });

  testWidgets('買い物: 「＋ リスト」はその場で入力できる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    await _openTab(tester, '買い物');
    final before = store.shoppingLists.length;

    await tester.ensureVisible(find.widgetWithText(TextField, 'リスト'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'リスト'), 'ホームセンター');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(store.shoppingLists, hasLength(before + 1));
    expect(store.shoppingLists.last.name, 'ホームセンター');
  });

  testWidgets('家事を自分で作って登録できる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    final before = store.chores.length;

    await tester.tap(find.widgetWithText(FloatingActionButton, '家事を追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自分で作る'));
    await tester.pumpAndSettle();

    // 名前がないと保存できない
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.chores, hasLength(before));

    await tester.enterText(find.byType(TextField).first, '窓ふき');
    await tester.tap(find.text('毎週'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final chore = store.chores.singleWhere((c) => c.name == '窓ふき');
    expect(chore.repeat.type, RepeatType.weekly);
    expect(chore.repeat.isValid, isTrue);
    // 今日（水曜）はじまりなので、今日のやることに出る
    expect(find.text('窓ふき'), findsOneWidget);
    await _waitNotice(tester);
  });

  testWidgets('買い物: 追加 → カゴに入れる → 買い物おわりで記録が残る', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    await _openTab(tester, '買い物');

    await tester.enterText(find.widgetWithText(TextField, '買うものを追加'), '牛乳');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('牛乳'), findsOneWidget);
    expect(store.shoppingTodoCount, 1);

    await tester.tap(find.byTooltip('カゴに入れた'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('買い物おわり（1点）'));
    await tester.pumpAndSettle();

    expect(store.shoppingTodoCount, 0);
    expect(store.shoppingItems(store.shoppingLists.first.id), isEmpty);
    expect(store.records.single.choreId, shoppingTripChoreId);

    // 取り消すと、リストに戻る
    await tester.tap(find.text('取り消す'));
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(store.shoppingItems(store.shoppingLists.first.id), hasLength(1));
    await _waitNotice(tester);
  });

  testWidgets('がんばり: やった人ごとに件数が出て、ありがとうを送れる', (tester) async {
    final store = await _readyStore();
    final kuma = store.members[1];
    final today = store.agenda.todayItems.items;
    store.complete(today[0], doneById: kuma.id);
    store.complete(today[1], doneById: kuma.id);
    store.complete(today[2]);
    await _pumpApp(tester, store);
    await _openTab(tester, 'がんばり');

    expect(find.text('今週、家族でやった家事'), findsOneWidget);
    expect(find.text('なな  1件'), findsOneWidget);
    expect(find.text('しろくま  2件'), findsOneWidget);

    // 家族がやった記録に、ホームからありがとうを送る
    await _openTab(tester, 'ホーム');
    // 右下のボタンに重ならないところまでスクロールする
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ありがとうを送る').first);
    await tester.pumpAndSettle();
    expect(
      store.thanksFor(store.records.first.id).length +
          store.thanksFor(store.records[1].id).length,
      1,
    );
  });

  testWidgets('設定: 画面の明るさを切り替えられる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    await _openTab(tester, '設定');

    await tester.scrollUntilVisible(find.text('ダーク'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ダーク'));
    await tester.pumpAndSettle();
    expect(store.appearance, Appearance.dark);
    expect(
      Theme.of(tester.element(find.text('ダーク'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('ホーム: 絞り込み検索で合うものだけになり、リセット・解除で戻る', (tester) async {
    final store = await _readyStore();
    final first = store.agenda.todayItems.items.first;
    final genre = store.genreById(first.chore.genreId);
    await _pumpApp(tester, store);

    await tester.tap(find.widgetWithText(FloatingActionButton, '絞り込み'));
    await tester.pumpAndSettle();
    expect(find.text('検索条件をリセット'), findsOneWidget);
    // 条件がないうちはリセットできない
    expect(
      tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('検索条件をリセット'),
              matching: find.byWidgetPredicate((w) => w is OutlinedButton),
            ),
          )
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField).first, first.chore.name);
    await tester.tap(find.text('未完了'));
    await tester.pumpAndSettle();
    expect(find.text('2件の条件'), findsOneWidget);

    // リセットすると条件が初期値に戻り、そのことがわかる
    await tester.tap(find.text('検索条件をリセット'));
    await tester.pump();
    expect(find.text('条件をリセットしました'), findsOneWidget);
    expect(find.text('2件の条件'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('条件をリセットしました'), findsNothing);

    await tester.enterText(find.byType(TextField).first, first.chore.name);
    await tester.scrollUntilVisible(
      find.widgetWithText(FilterChip, genre.name),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.widgetWithText(FilterChip, genre.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('絞り込み検索'));
    await tester.pumpAndSettle();

    expect(find.text('絞り込み中'), findsOneWidget);
    expect(find.byTooltip('完了にする'), findsWidgets);
    // 名前とジャンルが合う家事だけが残る
    for (final o in store.agenda.todayItems.items) {
      if (o.chore.name.contains(first.chore.name)) continue;
      expect(find.text(o.chore.name), findsNothing);
    }

    await tester.tap(find.text('解除'));
    await tester.pumpAndSettle();
    expect(find.text('絞り込み中'), findsNothing);
  });

  testWidgets('ホーム: 一括完了でその日のまだの分が完了になり、取り消せる', (tester) async {
    final store = await _readyStore();
    final pending = store.agenda.todayItems.pendingCount;
    await _pumpApp(tester, store);
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();

    await tester.tap(find.text('一括完了').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('$pending件を、まとめて完了にしますか'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '一括完了'));
    await tester.pumpAndSettle();
    expect(store.agenda.todayItems.pendingCount, 0);
    expect(
      store.records.every((r) => r.doneById == store.currentMemberId),
      isTrue,
    );

    await tester.tap(find.text('取り消す'));
    await tester.pumpAndSettle();
    expect(store.agenda.todayItems.pendingCount, pending);
    await _waitNotice(tester);
  });

  testWidgets('ホーム: 一括スキップでその日のまだの分がスキップになり、取り消せる', (tester) async {
    final store = await _readyStore();
    final pending = store.agenda.todayItems.pendingCount;
    await _pumpApp(tester, store);
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();

    await tester.tap(find.text('一括スキップ').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('$pending件を、まとめてスキップしますか'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '一括スキップ'));
    await tester.pumpAndSettle();
    expect(store.agenda.todayItems.pendingCount, 0);
    expect(store.records.length, pending);
    expect(store.records.every((r) => !r.isDone && r.doneById == null), isTrue);

    await tester.tap(find.text('取り消す'));
    await tester.pumpAndSettle();
    expect(store.agenda.todayItems.pendingCount, pending);
    expect(store.records, isEmpty);
    await _waitNotice(tester);
  });

  testWidgets('ホーム: がんばり枠のひとことは、家事の完了やタブの切り替えで入れ替わる', (tester) async {
    final store = await _readyStore();
    store.complete(store.agenda.todayItems.items.first);
    await _pumpApp(tester, store);
    final first = store.cheerMessage;
    expect(cheerMessages, contains(first));
    expect(find.text(first), findsOneWidget);

    // 家事を完了にすると、別のひとことになる。
    store.complete(
      store.agenda.todayItems.items.firstWhere((o) => o.isPending),
    );
    await tester.pumpAndSettle();
    final second = store.cheerMessage;
    expect(second, isNot(first));
    expect(find.text(second), findsOneWidget);

    // ほかのタブからホームに戻ってきても入れ替わる。
    await _openTab(tester, '買い物');
    expect(store.cheerMessage, second);
    await _openTab(tester, 'ホーム');
    expect(store.cheerMessage, isNot(second));
    expect(find.text(store.cheerMessage), findsOneWidget);
  });

  testWidgets('ホーム: 日付の「＋」で、その日を指定して家事を追加できる', (tester) async {
    final store = await _readyStore();
    final tomorrow = addDays(store.today, 1);
    await _pumpApp(tester, store);

    // 「明日」の見出しの行にある「＋」
    final header = find.textContaining('明日', findRichText: true);
    await tester.scrollUntilVisible(header, 200);
    await tester.pumpAndSettle();
    final plus = find.descendant(
      of: find.ancestor(of: header, matching: find.byType(Row)).first,
      matching: find.byTooltip('この日に家事を追加'),
    );
    await tester.ensureVisible(plus);
    await tester.pumpAndSettle();
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(
      find.text('${formatDateLong(tomorrow)}から始める家事として登録します'),
      findsOneWidget,
    );
    await tester.tap(find.text('自分で作る'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '網戸そうじ');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final chore = store.chores.singleWhere((c) => c.name == '網戸そうじ');
    expect(chore.start, tomorrow);
    await _waitNotice(tester);
  });

  testWidgets('ホーム: がんばり枠は見出しで開け閉めでき、設定で隠せる', (tester) async {
    final store = await _readyStore();
    await _pumpApp(tester, store);
    expect(find.text('メッセージを送る'), findsOneWidget);
    expect(find.text('今日'), findsWidgets);

    await tester.tap(find.text('がんばり').first);
    await tester.pumpAndSettle();
    expect(store.homeCheerExpanded, isFalse);
    expect(find.text('メッセージを送る'), findsNothing);
    await tester.tap(find.text('がんばり').first);
    await tester.pumpAndSettle();
    expect(find.text('メッセージを送る'), findsOneWidget);

    await _openTab(tester, '設定');
    await tester.scrollUntilVisible(find.text('「がんばり」の表示'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('「がんばり」の表示'));
    await tester.pumpAndSettle();
    expect(store.showHomeCheer, isFalse);
    await tester.tap(find.text('最下部'));
    await tester.pumpAndSettle();
    expect(store.doneMovesToBottom, isTrue);

    await _openTab(tester, 'ホーム');
    expect(find.text('メッセージを送る'), findsNothing);
  });

  testWidgets('完了した家事のくわしい画面に、完了日時が出る', (tester) async {
    final store = await _readyStore();
    store.complete(store.agenda.todayItems.items.first);
    await _pumpApp(tester, store);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(store.agenda.todayItems.items.first.chore.name).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('完了日時: ${formatDateTime(_now)}'), findsOneWidget);
  });

  testWidgets('はじめての設定で、家族それぞれの色をえらべる', (tester) async {
    final store = await _newStore();
    await _pumpApp(tester, store);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'なな');
    await tester.enterText(find.byType(TextField).at(1), 'しろくま');
    await tester.pump();
    // 自分の色の5番目（ピンク）をえらぶ
    await tester.tap(find.bySemanticsLabel('色').at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('えらばずにはじめる'));
    await tester.pumpAndSettle();
    expect(store.members[0].color, memberColors[4]);
    expect(store.members[1].color, memberColors[1]);
  });

  testWidgets('はじめての設定で、ひとりなら「がんばり」枠は出さないのがおすすめになる', (tester) async {
    final store = await _newStore();
    await _pumpApp(tester, store);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'なな');
    await tester.pump();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    expect(find.text('あとから「設定」の「表示」で、いつでも変えられます。'), findsOneWidget);
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('えらばずにはじめる'));
    await tester.pumpAndSettle();
    expect(store.members, hasLength(1));
    expect(store.showHomeCheer, isFalse);
  });

  testWidgets('はじめての設定で、おすすめと違うほうもえらべる', (tester) async {
    final store = await _newStore();
    await _pumpApp(tester, store);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'なな');
    await tester.pump();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('表示する'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('えらばずにはじめる'));
    await tester.pumpAndSettle();
    expect(store.showHomeCheer, isTrue);
  });

  testWidgets('小さい画面・大きい文字でも、はじめての設定がはみ出さない', (tester) async {
    final store = await _newStore();
    await _pumpApp(tester, store, size: const Size(320, 568), textScale: 1.3);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'なな');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('もう1人追加'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('もう1人追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('つぎへ'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('えらばずにはじめる'));
    await tester.pumpAndSettle();
    // 家事がまだないときの案内
    expect(store.chores, isEmpty);
    expect(find.byTooltip('カレンダーで日付をえらぶ'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('まずは家事を登録しましょう'), 200);
  });

  testWidgets('小さい画面・大きい文字でも、どの画面もはみ出さない', (tester) async {
    final store = await _readyStore();
    final today = store.agenda.todayItems.items;
    store.complete(today[0], doneById: store.members[1].id);
    store.complete(today[1]);
    final list = store.shoppingLists.first.id;
    store.addShoppingItem(list, '牛乳', note: '2本');
    store.updateShoppingItem(
      store.addShoppingItem(list, '豆腐')!.id,
      inCart: true,
    );
    // はみ出しがあると、描画のエラーとしてテストが落ちる。
    await _pumpApp(tester, store, size: const Size(320, 568), textScale: 1.3);

    // 上の「がんばり」枠の分だけ下に送ってから、家事の行をタップする
    for (
      var i = 0;
      i < 10 && find.text(today[2].chore.name).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text(today[2].chore.name).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(today[2].chore.name).first);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 10));
    await tester.pumpAndSettle();

    for (var i = 0; i < 10 && find.text('やったことを記録').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('やったことを記録'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('やったことを記録'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 10));
    await tester.pumpAndSettle();

    // カレンダー、メッセージを送るシート
    for (
      var i = 0;
      i < 10 && find.byTooltip('カレンダーで日付をえらぶ').evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('カレンダーで日付をえらぶ'));
    await tester.pumpAndSettle();
    expect(find.text('決定'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('決定'), findsNothing);
    await tester.ensureVisible(find.text('メッセージを送る'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('メッセージを送る'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'いつもありがとう！');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('送信'));
    await tester.tap(find.text('送信'));
    await tester.pumpAndSettle();
    expect(find.textContaining('いつもありがとう！'), findsOneWidget);

    // 絞り込みのシート（下のボタンは固定で、中身はスクロール）
    await tester.tap(find.widgetWithText(FloatingActionButton, '絞り込み'));
    await tester.pumpAndSettle();
    expect(find.text('絞り込み検索'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('絞り込み検索'));
    await tester.pumpAndSettle();

    await _openTab(tester, '買い物');
    await tester.tap(find.text('牛乳'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('3個'), findsOneWidget);

    await _openTab(tester, '家事');
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('」の家事を追加'), findsOneWidget);
    expect(find.text('自分で作る'), findsOneWidget);
    await tester.tapAt(const Offset(160, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('食器洗い'));
    await tester.pumpAndSettle();
    expect(find.text('家事を編集'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('毎日'),
      find.byType(ListView).last,
      const Offset(0, -120),
    );
    for (final cycle in ['毎日', '毎週', '毎月', '毎年', 'やった日から', '1回だけ']) {
      // 同じ文字が下の「次の予定」にも出るので、先に出てくるチップをえらぶ
      await tester.ensureVisible(find.text(cycle).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(cycle).first);
      await tester.pumpAndSettle();
    }
    // いちばん下（メモ・削除）まで
    await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ジャンル'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await _openTab(tester, 'がんばり');
    await tester.tap(find.widgetWithText(SegmentedButton<bool>, '月'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
    }

    await _openTab(tester, '設定');
    await tester.dragUntilVisible(
      find.text('通知とリマインド'),
      find.byType(ListView).last,
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('通知とリマインド'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('バックアップをファイルに保存し、そのファイルから元に戻せる', (tester) async {
    final files = _FakeBackupFiles();
    final original = backupFiles;
    backupFiles = files;
    addTearDown(() => backupFiles = original);

    final store = await _readyStore();
    final choreCount = store.chores.length;
    await _pumpApp(tester, store);
    await _openTab(tester, '設定');

    Future<void> tapTile(String title) async {
      await tester.dragUntilVisible(
        find.text(title),
        find.byType(ListView).last,
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    await tapTile('バックアップをファイルに保存');
    expect(files.saved.keys.single, 'kaji-kiroku-backup-20261111.json');
    final content = files.saved.values.single;

    // 保存のあとで家事を消しても、ファイルから戻せる。
    for (final c in store.chores) {
      store.deleteChore(c.id);
    }
    await tester.pumpAndSettle();
    expect(store.chores, isEmpty);

    files.toPick = PickedBackup(name: 'backup.json', content: content);
    await tapTile('バックアップのファイルを読み込む');
    expect(find.textContaining('「backup.json」を読み込みます'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '読み込む'));
    await tester.pumpAndSettle();
    expect(store.chores.length, choreCount);

    // バックアップではないファイルは、いまのデータを変えない。
    files.toPick = const PickedBackup(name: 'photo.txt', content: 'これは違う');
    await tapTile('バックアップのファイルを読み込む');
    await tester.tap(find.widgetWithText(FilledButton, '読み込む'));
    await tester.pumpAndSettle();
    expect(store.chores.length, choreCount);
    expect(find.textContaining('読み込めませんでした'), findsOneWidget);
  });

  testWidgets('通知の設定で、許可してからテスト通知を送れる', (tester) async {
    final store = await _readyStore();
    final notifier = _BrowserLikeNotifier();
    final sync = NoticeSync(store, notifier);
    await sync.start();
    await _pumpApp(tester, store, notices: sync);

    await _openTab(tester, '設定');
    await tester.dragUntilVisible(
      find.text('通知とリマインド'),
      find.byType(ListView).last,
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('通知とリマインド'));
    await tester.pumpAndSettle();

    // 許可する前は、テスト通知のボタンは出ない。
    expect(find.text('テスト通知を送る'), findsNothing);
    await tester.tap(find.text('通知を許可する'));
    await tester.pumpAndSettle();
    expect(find.text('通知を許可する'), findsNothing);
    expect(find.textContaining('このページを開いている間だけ'), findsOneWidget);

    await tester.tap(find.text('テスト通知を送る'));
    await tester.pump();
    expect(notifier.later, hasLength(1));
    expect(find.text('5秒後にテスト通知が届きます'), findsOneWidget);

    // 次の通知を待つタイマーを止めてから終える。
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    await tester.pump(const Duration(seconds: 4));
  });
}

/// 保存した中身を覚えておき、えらぶと [toPick] を返す窓口。
class _FakeBackupFiles implements BackupFiles {
  final saved = <String, String>{};
  PickedBackup? toPick;

  @override
  Future<bool> save(String name, String content, {Rect? origin}) async {
    saved[name] = content;
    return true;
  }

  @override
  Future<PickedBackup?> pick() async => toPick;
}

/// ブラウザ版のように、予約はできず、ボタンを押すと許可される窓口。
class _BrowserLikeNotifier implements Notifier {
  NotifyPermission state = NotifyPermission.notGranted;
  final later = <PlannedNotice>[];

  @override
  bool get canSchedule => false;

  @override
  Future<NotifyPermission> init() async => state;

  @override
  Future<NotifyPermission> permission() async => state;

  @override
  Future<NotifyPermission> request() async => state = NotifyPermission.granted;

  @override
  Future<void> replaceSchedule(List<ScheduledNotice> notices) async {}

  @override
  Future<void> show(PlannedNotice notice, {required int id}) async {}

  @override
  Future<void> showLater(PlannedNotice notice, Duration delay) async =>
      later.add(notice);
}
