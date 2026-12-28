import 'package:shared_preferences/shared_preferences.dart';

/// 이 폰이 받는 알림 주제 장부. 반을 빨리 바꾸거나 중간에 실패해도 예전 반 알림이 남지 않게 해요.
/// - 한 번에 하나씩 차례로 맞춰요 (겹치면 서로의 기록을 덮어써요)
/// - 바꾸기 전에 '받고 있을지도 모르는 주제'를 먼저 적어 두고, 다음에 꼭 해지해요
class TopicBook {
  TopicBook(this._prefs);

  final SharedPreferences _prefs;

  /// 확실히 받고 있는 주제 / 받고 있을지도 모르는 주제 / 이 장부가 맞는 알림 번호
  static const haveKey = 'push.topics', maybeKey = 'push.maybe', tokenKey = 'push.token';

  Future<void> _last = Future.value();

  Set<String> _read(String key) => (_prefs.getStringList(key) ?? const []).toSet();

  /// [want]만 받게 맞춰요. 달라진 것만 [apply]로 바꾸고, [apply]가 실패하면 다음에 다시 해요.
  Future<void> sync(String token, Set<String> want, Future<void> Function(Set<String> add, Set<String> remove) apply) {
    final run = _last.then((_) => _sync(token, want, apply));
    // 하나가 실패해도 다음 차례는 돌아요
    _last = run.catchError((_) {});
    return run;
  }

  Future<void> _sync(
    String token,
    Set<String> want,
    Future<void> Function(Set<String> add, Set<String> remove) apply,
  ) async {
    // 새 폰으로 옮겨 오면(백업 복원) 설정은 남아도 주제는 처음부터 다시 받아야 해요
    if (token != _prefs.getString(tokenKey)) {
      await _prefs.remove(haveKey);
      await _prefs.remove(maybeKey);
      await _prefs.setString(tokenKey, token);
    }
    final have = _read(haveKey), maybe = _read(maybeKey);
    final add = want.difference(have), remove = have.union(maybe).difference(want);
    if (add.isEmpty && remove.isEmpty) return;
    await _prefs.setStringList(maybeKey, [...have, ...maybe, ...add]);
    await _prefs.setStringList(haveKey, [...have.intersection(want)]);
    await apply(add, remove);
    await _prefs.setStringList(haveKey, [...want]);
    await _prefs.remove(maybeKey);
  }
}
