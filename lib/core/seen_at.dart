import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_storage.dart';

/// 목록(공지, 받은 피드백)에서 마지막으로 본 것의 때. 폰에 기억해요. 키는 폰 저장 이름.
final seenAtProvider = NotifierProvider.family<SeenAtController, DateTime, String>(SeenAtController.new);

class SeenAtController extends FamilyNotifier<DateTime, String> {
  @override
  DateTime build(String arg) =>
      DateTime.fromMillisecondsSinceEpoch(ref.watch(sharedPreferencesProvider).getInt(arg) ?? 0);

  void markSeen(DateTime at) {
    if (!at.isAfter(state)) return;
    state = at;
    // 밀리초 아래가 잘려 같은 글이 또 새것으로 보이지 않게 올림
    ref.read(sharedPreferencesProvider).setInt(arg, at.millisecondsSinceEpoch + 1);
  }
}
