import 'course.dart';

/// 칸 하나의 이름: '성경읽기', '훈련 출석', '축제예배 참석' (항목 이름의 '/후기'는 떼요)
String partTitle(ItemDef item, PartDef part) =>
    item.parts.length == 1 && !item.label.contains('/') ? item.label : '${item.label.split('/').first} ${part.label}';

/// 칸 끄기. 칸이 하나도 안 남은 항목은 빼요. 사람들의 체크 기록은 건드리지 않아요.
List<ItemDef> withoutPart(List<ItemDef> items, String itemId, String partId) => [
  for (final i in items)
    if (i.id != itemId)
      i
    else if (i.parts.any((p) => p.id != partId))
      i.copyWith(
        parts: [
          for (final p in i.parts)
            if (p.id != partId) p,
        ],
      ),
];

/// 칸 켜기: [known]에 있는 순서 자리에 넣어요. id가 그대로라 전에 체크한 기록이 다시 보여요.
List<ItemDef> withPart(List<ItemDef> items, List<ItemDef> known, String itemId, String partId) {
  final from = known.firstWhere((i) => i.id == itemId);
  final part = from.parts.firstWhere((p) => p.id == partId);
  final at = items.indexWhere((i) => i.id == itemId);
  if (at < 0) return _inOrder(items, from.copyWith(parts: [part]), [for (final i in known) i.id], (i) => i.id);
  final item = items[at];
  if (item.parts.any((p) => p.id == partId)) return items;
  final parts = _inOrder(item.parts, part, [for (final p in from.parts) p.id], (p) => p.id);
  return [...items]..[at] = item.copyWith(parts: parts);
}

/// [order]에서 앞에 있는 것들 바로 뒤에 끼워 넣기
List<T> _inOrder<T>(List<T> list, T add, List<String> order, String Function(T) id) {
  final before = order.take(order.indexOf(id(add))).toSet();
  final at = list.lastIndexWhere((e) => before.contains(id(e))) + 1;
  return [...list]..insert(at, add);
}

/// 반 항목에 틀에만 있는 칸을 끼운 전체 목록 (반마다 켜고 끄는 화면)
List<ItemDef> allKnownItems(List<ItemDef> items, List<ItemDef> template) {
  var out = items;
  for (final i in template) {
    for (final p in i.parts) {
      out = withPart(out, template, i.id, p.id);
    }
  }
  return out;
}
