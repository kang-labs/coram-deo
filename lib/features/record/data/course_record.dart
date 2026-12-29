import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../../core/models/course.dart' show Course, CourseNa, MarkValue, PartType;
import '../../../core/models/course_defaults.dart' show legacyPartId;

/// 반 하나의 내 체크 기록 (폰에 저장, 반장·총무용 사본은 서버 members에도). 주차(1부터) → 항목 id → 칸 id → 값.
///
/// 칸 값: 고르는 칸은 `"o" | "x" | "dot" | "late"`, 요일 칸은 7비트 정수(bit0 = 그 주 첫날). 빈 값은 저장하지 않아요.
/// 사유가 있는 값(· 등)은 `{"v": "dot", "note": "휴일"}`으로 저장해요.
/// JSON 예: `{ "6": { "attend": {"att": "o", "review": "o"}, "prep": {"main": {"v": "dot", "note": "…"}}, "bible": {"main": 127} } }`
///
/// 예전(v1) 형식 `{"6": {"attend": ["o", "o"]}}`(칸 순번 목록)도 읽어서 기본 칸 id로 옮겨요.
@immutable
class CourseRecord {
  const CourseRecord([this._weeks = const {}]);

  final Map<int, Map<String, Map<String, Object>>> _weeks;

  static const empty = CourseRecord();

  /// [week]주차(1부터) [itemId] 항목의 [partId] 칸 값 (사유는 빼고 값만)
  Object? value(int week, String itemId, String partId) {
    final raw = _weeks[week]?[itemId]?[partId];
    return raw is Map ? raw['v'] : raw;
  }

  /// 저장된 그대로 (사유가 있으면 {v, note}). 고치기 전 값을 남길 때 써요.
  Object? raw(int week, String itemId, String partId) => _weeks[week]?[itemId]?[partId];

  /// 그 칸의 사유 (· 고를 때 적은 글). 없으면 null.
  String? note(int week, String itemId, String partId) {
    final raw = _weeks[week]?[itemId]?[partId];
    return raw is Map ? raw['note'] as String? : null;
  }

  /// 값 + 사유 (화면에서 select로 한 번에 watch 할 때)
  ({Object? value, String? note}) entry(int week, String itemId, String partId) =>
      (value: value(week, itemId, partId), note: note(week, itemId, partId));

  /// 요일 칸 값 (없으면 0)
  int mask(int week, String itemId, String partId) {
    final v = value(week, itemId, partId);
    return v is int ? v : 0;
  }

  /// 한 칸을 바꾼 새 기록. 빈 값(null·0·'')이면 지우고, 빈 항목·주차도 지웁니다.
  /// [note]가 있으면 값과 함께 저장하고, 없으면 예전 사유는 지워져요(다른 값으로 바꾸면 사유도 없어짐).
  CourseRecord withValue(int week, String itemId, String partId, Object? newValue, {String? note}) {
    final weeks = {for (final e in _weeks.entries) e.key: Map.of(e.value)};
    final items = weeks.putIfAbsent(week, () => {});
    final parts = Map<String, Object>.of(items[itemId] ?? const {});
    if (_isEmpty(newValue)) {
      parts.remove(partId);
    } else {
      final n = note?.trim() ?? '';
      parts[partId] = n.isEmpty ? newValue! : Map<String, Object>.unmodifiable({'v': newValue!, 'note': n});
    }
    if (parts.isEmpty) {
      items.remove(itemId);
    } else {
      items[itemId] = Map.unmodifiable(parts);
    }
    if (items.isEmpty) weeks.remove(week);
    return CourseRecord(Map.unmodifiable(weeks));
  }

  /// 양육국이 정한 '해당 없는 항목'을 겹친 기록 (화면·점수·엑셀이 보는 값). 사유 없는 `"dot"`이 돼요.
  /// 보여 줄 때와 계산할 때만 써요. 폰에 저장하거나 서버에 올리는 기록에는 겹치지 않아서, 되돌리면 적은 값이 그대로 보여요.
  CourseRecord withNa(Course course) {
    var r = this;
    for (final (week, item, part) in course.naCells) {
      r = r.withValue(week, item, part, MarkValue.dot.code);
    }
    return r;
  }

  bool get isEmpty => _weeks.isEmpty;

  /// 기록이 있는 주 수
  int get weekCount => _weeks.length;

  /// 빈 칸만 [other] 값으로 채운 새 기록. 이미 체크한 칸은 그대로 둬요(관리자가 돌려준 예전 기록을 합칠 때).
  CourseRecord fillFrom(CourseRecord other) {
    if (other.isEmpty) return this;
    final weeks = {for (final e in _weeks.entries) e.key: Map.of(e.value)};
    for (final w in other._weeks.entries) {
      final items = weeks.putIfAbsent(w.key, () => {});
      for (final i in w.value.entries) {
        final parts = Map<String, Object>.of(items[i.key] ?? const {});
        for (final p in i.value.entries) {
          parts.putIfAbsent(p.key, () => p.value);
        }
        items[i.key] = Map.unmodifiable(parts);
      }
      weeks[w.key] = Map.unmodifiable(items);
    }
    return CourseRecord(Map.unmodifiable(weeks));
  }

  /// [course]에 있는 칸만 남긴 새 기록 (관리자가 다른 반으로 옮길 때 기록을 들고 가요).
  /// 항목·칸 id가 같고 값이 그 칸 종류에 맞을 때만(요일 칸은 숫자, 고르는 칸은 그 칸 선택지). 주차는 그 반 주 수까지.
  CourseRecord onlyFor(Course course) {
    final parts = {
      for (final i in course.items)
        for (final p in i.parts) (i.id, p.id): p.type,
    };
    bool fits(PartType type, Object raw) {
      final v = raw is Map ? raw['v'] : raw;
      // 점수 칸은 숫자, 예전에 ○/X/·로 체크한 값도 남겨요
      if (type.isScore) return v is int || MarkValue.fromCode(v) != null;
      return type.isDaily ? v is int : type.choices.contains(MarkValue.fromCode(v));
    }

    final maxWeek = course.weeks.isEmpty ? null : course.weeks.length;
    final weeks = <int, Map<String, Map<String, Object>>>{};
    for (final w in _weeks.entries) {
      if (maxWeek != null && w.key > maxWeek) continue;
      final items = <String, Map<String, Object>>{};
      for (final i in w.value.entries) {
        final kept = {
          for (final p in i.value.entries)
            if (parts[(i.key, p.key)] case final type? when fits(type, p.value)) p.key: p.value,
        };
        if (kept.isNotEmpty) items[i.key] = Map.unmodifiable(kept);
      }
      if (items.isNotEmpty) weeks[w.key] = Map.unmodifiable(items);
    }
    return CourseRecord(Map.unmodifiable(weeks));
  }

  static bool _isEmpty(Object? v) => v == null || v == 0 || v == '';

  static bool _validValue(Object? v) => (v is String || v is int) && !_isEmpty(v);

  /// 사유가 있으면 {v, note}, 없거나 이상하면 값만
  static Object _noted(Object v, Object? note) =>
      note is String && note.trim().isNotEmpty ? Map<String, Object>.unmodifiable({'v': v, 'note': note.trim()}) : v;

  String toJson() => jsonEncode({
    for (final w in _weeks.entries) '${w.key}': {for (final i in w.value.entries) i.key: i.value},
  });

  /// 깨진 값은 건너뜁니다 (기록 일부가 상해도 앱이 멈추지 않게).
  factory CourseRecord.fromJson(String? json) {
    if (json == null || json.isEmpty) return empty;
    try {
      final raw = jsonDecode(json);
      if (raw is! Map) return empty;
      final weeks = <int, Map<String, Map<String, Object>>>{};
      for (final w in raw.entries) {
        final week = int.tryParse('${w.key}');
        if (week == null || w.value is! Map) continue;
        final items = <String, Map<String, Object>>{};
        for (final i in (w.value as Map).entries) {
          final itemId = '${i.key}';
          final v = i.value;
          final parts = <String, Object>{
            // 예전 형식: 칸 순번 목록 → 기본 칸 id
            if (v is List)
              for (var k = 0; k < v.length; k++)
                if (_validValue(v[k])) legacyPartId(itemId, k): v[k] as Object,
            if (v is Map)
              for (final p in v.entries)
                if (_validValue(p.value))
                  '${p.key}': p.value as Object
                else if (p.value is Map && _validValue((p.value as Map)['v']))
                  '${p.key}': _noted((p.value as Map)['v'] as Object, (p.value as Map)['note']),
          };
          if (parts.isNotEmpty) items[itemId] = Map.unmodifiable(parts);
        }
        if (items.isNotEmpty) weeks[week] = Map.unmodifiable(items);
      }
      return CourseRecord(Map.unmodifiable(weeks));
    } on FormatException {
      return empty;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CourseRecord && const DeepCollectionEquality().equals(other._weeks, _weeks);

  @override
  int get hashCode => const DeepCollectionEquality().hash(_weeks);
}
