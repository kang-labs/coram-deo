import 'package:flutter/foundation.dart';

import 'course.dart';
import 'course_defaults.dart' show defaultItems;

/// 과정 틀 (서버 `programs/{과정 id}`): 그 과정 모든 반이 같이 쓰는 항목과 배점.
/// 아직 저장한 적이 없는 과정은 [standard]를 써요.
@immutable
class CourseTemplate {
  const CourseTemplate({required this.items, this.max = defaultMax});

  final List<ItemDef> items;

  /// 한 주에 최대로 빼는 점수
  final int max;

  static const defaultMax = 10;

  static final standard = CourseTemplate(
    items: [
      for (final i in defaultItems)
        i.copyWith(parts: [for (final p in i.parts) p.copyWith(minus: _standardMinus(i.id, p.type))]),
    ],
  );

  /// 처음 기준: 지각 3점, 결석 10점, 새벽기도 주 3회, 다른 요일 칸 주 5회, 나머지는 안 하면 1점
  static Map<String, int> _standardMinus(String itemId, PartType type) => switch (type) {
    PartType.attend => const {'x': 10, 'late': 3},
    PartType.days => {'x': 1, 'goal': itemId == 'dawn' ? 3 : 5},
    PartType.score => const {},
    _ => const {'x': 1},
  };

  /// 새 반이 시작할 항목 (배점은 틀에서 찾으니 빼고)
  List<ItemDef> get classItems => [
    for (final i in items) i.copyWith(parts: [for (final p in i.parts) p.copyWith(minus: const {})]),
  ];

  /// 반이 쓰는 틀 id. 과정을 안 고른 반은 'etc'.
  static String idOf(Course c) => c.programInfo?.id ?? 'etc';

  bool has(String itemId, String partId) => _find(itemId, partId) != null;

  PartDef? _find(String itemId, String partId) {
    for (final i in items) {
      if (i.id != itemId) continue;
      for (final p in i.parts) {
        if (p.id == partId) return p;
      }
    }
    return null;
  }

  /// 반의 칸에서 빼는 점수. 이름이 아니라 id로 틀에서 찾고, 그 반에만 있는 칸은 반에 적은 값을 써요.
  Map<String, int> minusOf(String itemId, PartDef part) =>
      covers(itemId, part) ? _find(itemId, part.id)!.minus : part.minus;

  /// 틀의 배점을 쓰는 칸인지. 종류가 달라 배점 모양이 다르면(출석 ↔ 요일 등) 반에서 따로 정해요.
  bool covers(String itemId, PartDef part) {
    // mark와 ox는 둘 다 '안 했을 때 x점'이라 같이 써요
    PartType shape(PartType t) => t == PartType.ox ? PartType.mark : t;
    final own = _find(itemId, part.id);
    return own != null && shape(own.type) == shape(part.type);
  }

  /// 항목이 하나도 없으면(모양이 다르면) null
  static CourseTemplate? fromMap(Map<String, dynamic> m) {
    final items = Course.fromMap('', {'items': m['items']}).items;
    if (items.isEmpty) return null;
    final max = m['max'];
    return CourseTemplate(items: items, max: max is int && max >= 0 ? max : defaultMax);
  }

  Map<String, dynamic> toMap() => {
    'items': [for (final i in items) i.toMap()],
    'max': max,
  };

  CourseTemplate copyWith({List<ItemDef>? items, int? max}) =>
      CourseTemplate(items: items ?? this.items, max: max ?? this.max);

  @override
  bool operator ==(Object other) => other is CourseTemplate && other.max == max && listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(max, Object.hashAll(items));
}
