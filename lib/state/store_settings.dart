part of 'app_store.dart';

/// 設定と、データの書き出し・読み込み。
mixin _SettingsActions on _StoreCore {
  // ---- 設定 ----

  bool get showShoppingSuggestions => _data.showShoppingSuggestions;

  void setShowShoppingSuggestions(bool value) {
    if (_data.showShoppingSuggestions == value) return;
    _data.showShoppingSuggestions = value;
    _changed();
  }

  bool get showHomeCheer => _data.showHomeCheer;

  void setShowHomeCheer(bool value) {
    if (_data.showHomeCheer == value) return;
    _data.showHomeCheer = value;
    _changed();
  }

  bool get homeCheerExpanded => _data.homeCheerExpanded;

  void setHomeCheerExpanded(bool value) {
    if (_data.homeCheerExpanded == value) return;
    _data.homeCheerExpanded = value;
    _changed();
  }

  /// 完了した家事をその日の最後へ動かすか（設定「完了家事の表示位置」）。
  bool get doneMovesToBottom => _data.doneMovesToBottom;

  void setDoneMovesToBottom(bool value) {
    if (_data.doneMovesToBottom == value) return;
    _data.doneMovesToBottom = value;
    _changed();
  }

  void updateNotifications(NotificationSettings settings) {
    _data.notifications = settings;
    _changed();
  }

  void setAppearance(Appearance appearance) {
    if (_data.appearance == appearance) return;
    _data.appearance = appearance;
    _changed();
  }

  // ---- データの書き出し・読み込み ----

  /// いまのデータを、バックアップ用の文字列にする。
  String exportData() => _data.encode();

  /// バックアップの文字列でいまのデータを置き換える。読めなければ false。
  bool importData(String raw) {
    final AppData data;
    try {
      data = decodeAppData(raw.trim());
    } catch (_) {
      return false;
    }
    if (data.members.isEmpty) return false;
    _data = data;
    _changed();
    return true;
  }

  /// すべて消して、はじめての設定からやり直す。
  void resetAll() {
    _data = AppData();
    _changed();
  }
}
