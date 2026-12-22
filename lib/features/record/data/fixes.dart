import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/models/course.dart' show Course;
import 'course_record.dart';

/// 칸 하나의 자리: 주차(1부터), 항목 id, 칸 id
typedef CellRef = (int week, String itemId, String partId);

/// 양육국이 고친 내역. [value]가 ''이면 비움으로 고친 거예요. [by]는 고친 사람, [at]은 고친 때(밀리초),
/// [old]는 고치기 전에 본인이 적은 값(사유가 있으면 {v, note}, 없었으면 null).
typedef FixCell = ({Object value, String by, int at, Object? old});

/// 양육국이 고친 칸들 (서버 `courses/{반}/fixes/{uid}`의 cells).
/// 고친 값은 서버 원본(members)에도 써요. 여기 내역은 그 칸을 잠그고, 옛 버전 앱이 기록을 통째로 올려도
/// 고친 값이 이기게 해요([applyTo]).
/// 형식: `{ "6": { "attend": { "att": {"v": "o", "by": "김국원", "at": 1766383800000, "old": "x"} } } }`
@immutable
class Fixes {
  const Fixes([this.cells = const {}]);

  final Map<CellRef, FixCell> cells;

  static const empty = Fixes();

  bool get isEmpty => cells.isEmpty;

  FixCell? at(int week, String itemId, String partId) => cells[(week, itemId, partId)];

  /// 모양이 다른 값은 건너뛰어요
  factory Fixes.fromMap(Object? raw) {
    final out = <CellRef, FixCell>{};
    if (raw is! Map) return empty;
    for (final w in raw.entries) {
      final week = int.tryParse('${w.key}');
      if (week == null || w.value is! Map) continue;
      for (final i in (w.value as Map).entries) {
        if (i.value is! Map) continue;
        for (final p in (i.value as Map).entries) {
          final cell = p.value;
          if (cell is! Map) continue;
          final v = cell['v'], by = cell['by'];
          if (v is String || v is int) {
            out[(week, '${i.key}', '${p.key}')] = (
              value: v as Object,
              by: by is String ? by : '',
              at: cell['at'] is int ? cell['at'] as int : 0,
              old: cell['old'],
            );
          }
        }
      }
    }
    return Fixes(Map.unmodifiable(out));
  }

  Map<String, Map<String, Map<String, Object>>> toMap() {
    final out = <String, Map<String, Map<String, Object>>>{};
    for (final MapEntry(key: (week, item, part), value: c) in cells.entries) {
      out.putIfAbsent('$week', () => {}).putIfAbsent(item, () => {})[part] = {
        'v': c.value,
        'by': c.by,
        'at': c.at,
        'old': ?c.old,
      };
    }
    return out;
  }

  String toJson() => jsonEncode(toMap());

  factory Fixes.fromJson(String? json) {
    if (json == null) return empty;
    try {
      return Fixes.fromMap(jsonDecode(json));
    } on FormatException {
      return empty;
    }
  }

  /// 본인 기록 위에 고친 값을 겹친 기록 (화면·점수·엑셀이 보는 값)
  CourseRecord applyTo(CourseRecord record) {
    var r = record;
    for (final MapEntry(key: (week, item, part), value: c) in cells.entries) {
      // 본인 값과 같으면 사유가 지워지지 않게 그대로 둬요
      if (r.value(week, item, part) != c.value) r = r.withValue(week, item, part, c.value);
    }
    return r;
  }

  /// 서버 원본이 아직 고친 값 그대로인지. 옛 버전 앱이 그 뒤 새 값을 올렸으면 false.
  bool stillFixed(CourseRecord record, CellRef cell) {
    final v = cells[cell]?.value;
    return (record.value(cell.$1, cell.$2, cell.$3) ?? '') == (v == 0 ? '' : v);
  }

  /// 서버 원본에서 고친 칸을 본인이 적은 값으로 되돌린 기록 (폰에 돌려줄 때)
  CourseRecord undo(CourseRecord record) {
    var r = record;
    for (final MapEntry(key: cell, value: c) in cells.entries) {
      if (!stillFixed(r, cell)) continue;
      final old = c.old;
      r = r.withValue(
        cell.$1,
        cell.$2,
        cell.$3,
        old is Map ? old['v'] : old,
        note: old is Map ? old['note'] as String? : null,
      );
    }
    return r;
  }

  /// 없는 칸만 [other]에서 채워요 (이쪽이 먼저)
  Fixes fillFrom(Fixes other) => Fixes(Map.unmodifiable({...other.cells, ...cells}));

  /// [course]에 있는 칸만 (반을 옮길 때)
  Fixes onlyFor(Course course) {
    final parts = {
      for (final i in course.items)
        for (final p in i.parts) (i.id, p.id),
    };
    return Fixes(
      Map.unmodifiable({
        for (final e in cells.entries)
          if (e.key.$1 <= course.weeks.length && parts.contains((e.key.$2, e.key.$3))) e.key: e.value,
      }),
    );
  }

  @override
  bool operator ==(Object other) => other is Fixes && mapEquals(other.cells, cells);

  @override
  int get hashCode => Object.hashAllUnordered([for (final e in cells.entries) Object.hash(e.key, e.value)]);
}
