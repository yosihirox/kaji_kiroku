part of 'app_store.dart';

/// 家族へのメッセージの操作。
mixin _MessageActions on _StoreCore {
  // ---- メッセージ ----

  /// 古いメッセージを消すまでの日数。
  static const _messageKeepDays = 400;

  /// 直近1週間のメッセージ（新しい順）。
  List<FamilyMessage> get recentMessages {
    final from = addDays(today, -(messageDays - 1));
    return _data.messages.where((m) => !dateOnly(m.at).isBefore(from)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  /// [from]〜[to] の日に送られたメッセージ（新しい順）。「がんばり」の期間表示用。
  List<FamilyMessage> messagesBetween(DateTime from, DateTime to) {
    final a = dateOnly(from);
    final b = dateOnly(to);
    return _data.messages.where((m) {
      final d = dateOnly(m.at);
      return !d.isBefore(a) && !d.isAfter(b);
    }).toList()..sort((x, y) => y.at.compareTo(x.at));
  }

  /// この端末を使っている人から [toId] にメッセージを送る。
  FamilyMessage? sendMessage(String toId, String text) {
    final from = currentMemberId;
    final trimmed = text.trim();
    if (from == null || trimmed.isEmpty || memberById(toId) == null) {
      return null;
    }
    final message = FamilyMessage(
      id: _newId(),
      fromId: from,
      toId: toId,
      text: trimmed,
      at: now,
    );
    final keepFrom = addDays(today, -_messageKeepDays);
    _data.messages.removeWhere((m) => m.at.isBefore(keepFrom));
    _data.messages.add(message);
    _changed();
    return message;
  }

  /// 自分が送ったメッセージを消す。ほかの人のメッセージは消せない。
  bool deleteMessage(String id) {
    final before = _data.messages.length;
    _data.messages.removeWhere(
      (m) => m.id == id && m.fromId == currentMemberId,
    );
    if (_data.messages.length == before) return false;
    _changed();
    return true;
  }
}
