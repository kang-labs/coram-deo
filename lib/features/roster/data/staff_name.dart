import 'package:flutter/foundation.dart';

import '../../../core/models/course.dart' show normalizeName;
import 'name_letters.dart' show NameLetters, splitLetter;

/// 양육국이 정해 준 이름 (서버 `courses/{반}/fixes/{uid}`의 name, nameFrom).
/// 이름은 폰이 다시 올리면 덮여서, 폰이 올린 이름이 [from]에 있을 때만 [name]으로 보여요.
/// 본인이 나중에 전혀 다른 이름으로 바꾸면 그 이름이 보여요.
@immutable
class StaffName {
  const StaffName(this.name, this.from);

  final String name;

  /// 바꾸기 전에 쓰던 이름들
  final List<String> from;

  static const maxLength = 20, _maxFrom = 10;

  static StaffName? fromMap(Map<String, dynamic>? m) {
    final name = m?['name'], from = m?['nameFrom'];
    if (name is! String || name.trim().isEmpty || from is! List) return null;
    return StaffName(name.trim(), [...from.whereType<String>()]);
  }

  Map<String, Object> toMap() => {'name': name, 'nameFrom': from};

  /// 폰이 올린 이름 [raw]를 보여 줄 이름으로
  String of(String raw) => from.any((f) => normalizeName(f) == normalizeName(raw)) ? name : raw;

  /// 글자 문서 [id]로 본인에게 물을 때: 같은 이름에 글자만 붙은 것(김철수A)은 [from]에서 빼요.
  /// 안 그러면 본인이 A를 골라도 출석부에 정해 준 이름(김철수)으로 보여요. [name]은 남겨요: 아직 못 받은 폰이 받아야 물을 수 있어요.
  StaffName letGo(String id) => StaffName(name, [
    for (final f in from)
      if (splitLetter(f).letter.isEmpty || NameLetters.idOf(f) != id) f,
  ]);

  /// [raw]를 올린 폰에 새 이름 [name]을 정해요. 전에 정한 이름([before])이 있으면 그 이름들도 이어서 바꿔요.
  static StaffName next(String name, String raw, StaffName? before) {
    final seen = <String>{normalizeName(name)};
    final from = [
      for (final f in [raw, ?before?.name, ...?before?.from])
        if (seen.add(normalizeName(f))) f,
    ];
    return StaffName(name.trim(), from.take(_maxFrom).toList());
  }
}
