/// '해당 없는 항목': 양육국이 모든 반에 한꺼번에 정하는 칸.
///
/// 반 문서의 `na`에 `{ '2026-11-08': { 'festival': { 'review': true } } }`처럼 적어요.
/// 키는 주차 번호가 아니라 그 주간의 **주일 날짜**예요. 반마다 훈련 요일이 다르고 휴강으로 밀려도 같은 날을 가리켜요.
/// 사람들의 기록에는 적지 않고, 보여 줄 때와 계산할 때만 겹쳐요(CourseRecord.withNa).
library;

import '../dates.dart';
import 'course.dart';
import 'course_items.dart';

/// 해당 없는 칸 하나: 주간의 주일 'yyyy-MM-dd', 항목 id, 칸 id
typedef NaCell = ({String sunday, String itemId, String partId});

/// 고르는 창의 칸 하나 (반마다 다른 항목을 합친 것)
typedef NaPart = ({String itemId, String partId, String title});

/// 주일이 아니라 자기 날짜로 주를 찾는 항목: 항목 id → (요일, 그 주간의 주일까지 남은 날).
/// 금요기도회는 토요일 반에서 다른 반보다 한 주 앞에 들어서, 실제 금요일로 맞춰요(11/6 금요일 = 11/8 주간).
const _ownDay = {'friday': (weekday: DateTime.friday, toSunday: 2)};

/// 훈련날이 [classDate]인 주의 [itemId] 칸이 어느 주간(주일 날짜)의 것인지
String naSunday(DateTime classDate, String itemId) {
  final (:weekday, :toSunday) = _ownDay[itemId] ?? (weekday: DateTime.sunday, toSunday: 0);
  // 한 주는 훈련날로 끝나는 7일이라, 그 요일은 꼭 한 번 있어요
  final back = (classDate.weekday - weekday) % DateTime.daysPerWeek;
  return ymd(addDays(classDate, toSunday - back));
}

/// 서버 값 읽기. 모양이 다르거나 true가 아닌 것은 건너뛰어요.
Set<NaCell> naFromMap(Object? raw) => Set.unmodifiable({
  if (raw is Map)
    for (final d in raw.entries)
      if (d.value case final Map items)
        for (final i in items.entries)
          if (i.value case final Map parts)
            for (final p in parts.entries)
              if (p.value == true) (sunday: '${d.key}', itemId: '${i.key}', partId: '${p.key}'),
});

Map<String, Map<String, Map<String, bool>>> naToMap(Set<NaCell> cells) {
  final out = <String, Map<String, Map<String, bool>>>{};
  for (final c in cells) {
    out.putIfAbsent(c.sunday, () => {}).putIfAbsent(c.itemId, () => {})[c.partId] = true;
  }
  return out;
}

extension CourseNa on Course {
  static final _cache = Expando<Set<(int, String, String)>>('naCells');

  /// 이 반에서 해당 없는 칸들: (주차(1부터), 항목 id, 칸 id). 반 하나에 한 번만 계산해 둬요.
  Set<(int, String, String)> get naCells => na.isEmpty
      ? const {}
      : _cache[this] ??= Set.unmodifiable({
          for (final (week, item, part, sunday) in _slots())
            if (na.contains((sunday: sunday, itemId: item.id, partId: part.id))) (week, item.id, part.id),
        });

  /// [week]주차(1부터)의 그 칸이 해당 없음인지
  bool isNa(int week, String itemId, String partId) => na.isNotEmpty && naCells.contains((week, itemId, partId));

  /// 날짜가 있는 주의 칸 전부와 그 칸의 주간(주일)
  Iterable<(int, ItemDef, PartDef, String)> _slots() sync* {
    for (final (w, date) in classDates.indexed) {
      if (date == null) continue;
      for (final item in items) {
        final sunday = naSunday(date, item.id);
        for (final part in item.parts) {
          yield (w + 1, item, part, sunday);
        }
      }
    }
  }

  /// 이 항목·칸이 반에 있는지. 그 주간에 훈련 주가 있는지는 안 봐요(나중에 날짜를 넣어도 적용되게).
  bool hasNaPart(NaCell c) => items.any((i) => i.id == c.itemId && i.parts.any((p) => p.id == c.partId));

  /// [sunday]가 든 주차(1부터). 없으면 null.
  int? weekOfSunday(String sunday) {
    final i = classDates.indexWhere((d) => d != null && naSunday(d, '') == sunday);
    return i < 0 ? null : i + 1;
  }
}

/// 고르는 창과 카드가 보는 한 주간.
/// [chosen]은 한 반이라도 켜진 칸, [partial]은 그중 그 칸이 있는데 안 켜진 반이 남은 것(나중에 더한 반 등).
typedef NaWeek = ({String sunday, int number, List<NaPart> parts, Set<NaCell> chosen, Set<NaCell> partial});

/// 가장 많이 나온 값 (같으면 먼저 나온 것). 비면 null.
T? _mostCommon<T>(Iterable<T> values) {
  final count = <T, int>{};
  for (final v in values) {
    count[v] = (count[v] ?? 0) + 1;
  }
  T? best;
  for (final MapEntry(:key, :value) in count.entries) {
    if (best == null || value > count[best]!) best = key;
  }
  return best;
}

/// 여러 반의 해당 없는 항목을 주간마다 모은 것. 반마다 항목이 다르면 합쳐요.
class NaBoard {
  NaBoard(this.courses)
    : weeks = _weeks(courses),
      // 카드는 주일이 든 주간만 봐요 (토요일 반 마지막 금요기도회만 있는 주간은 창에서만)
      _sundays = ({
        for (final c in courses)
          for (final d in c.classDates.nonNulls) naSunday(d, ''),
      }.toList()..sort());

  final List<Course> courses;

  /// 날짜 순서
  final List<NaWeek> weeks;
  final List<String> _sundays;

  static List<NaWeek> _weeks(List<Course> courses) {
    final parts = <String, Map<(String, String), PartDef>>{};
    final chosen = <String, Set<NaCell>>{};
    final numbers = <String, List<int>>{};
    var items = const <ItemDef>[];
    for (final c in courses) {
      items = allKnownItems(items, c.items);
      for (final (week, item, part, sunday) in c._slots()) {
        (parts[sunday] ??= {})[(item.id, part.id)] = part;
        (numbers[sunday] ??= []).add(week);
        final cell = (sunday: sunday, itemId: item.id, partId: part.id);
        if (c.na.contains(cell)) (chosen[sunday] ??= {}).add(cell);
      }
    }
    return [
      for (final sunday in parts.keys.toList()..sort())
        (
          sunday: sunday,
          number: _mostCommon([for (final c in courses) ?c.weekOfSunday(sunday)]) ?? _mostCommon(numbers[sunday]!)!,
          parts: [
            for (final i in items)
              for (final p in i.parts)
                if (parts[sunday]!.containsKey((i.id, p.id))) (itemId: i.id, partId: p.id, title: partTitle(i, p)),
          ],
          chosen: chosen[sunday] ?? const {},
          partial: {
            for (final cell in chosen[sunday] ?? const <NaCell>{})
              if (courses.any((c) => c.hasNaPart(cell) && !c.na.contains(cell))) cell,
          },
        ),
    ];
  }

  /// 이번 주간: 여러 반의 다음 훈련날(오늘 포함) 중 가장 이른 날의 주간. 반 카드의 오늘 주와 같은 규칙이라
  /// 모든 반이 쉬는 주에는 그다음 주간이에요. 학기 전이면 첫 주간, 끝났으면 마지막 주간.
  String? currentSunday(DateTime today) {
    final t = dateOnly(today);
    DateTime? next;
    for (final c in courses) {
      for (final d in c.classDates.nonNulls) {
        if (!d.isBefore(t) && (next == null || d.isBefore(next))) next = d;
      }
    }
    return next == null ? _sundays.lastOrNull : naSunday(next, '');
  }

  /// 미리 정할 수 있는 마지막 주간: 달력의 이번 주일 + 7일. 그사이 훈련이 없으면 그 뒤 첫 주간.
  /// 학기 전에는 첫 주간 + 7일.
  String? lastSunday(DateTime today) {
    if (_sundays.isEmpty) return null;
    final now = ymd(addDays(today, -(today.weekday % DateTime.daysPerWeek)));
    final before = now.compareTo(_sundays.first) < 0;
    final last = ymd(addDays(tryParseYmd(before ? _sundays.first : now)!, DateTime.daysPerWeek));
    final next = _sundays.where((s) => s.compareTo(before ? _sundays.first : now) > 0).firstOrNull;
    return next != null && next.compareTo(last) > 0 ? next : last;
  }

  /// 고를 수 있는 주간들: 다음 주까지
  List<NaWeek> open(DateTime today) {
    final last = lastSunday(today);
    return [
      for (final w in weeks)
        if (last != null && w.sunday.compareTo(last) <= 0) w,
    ];
  }

  /// 현황에서 [week]주차(1부터, null이면 이번 주)를 볼 때 카드가 보여 줄 주간. 다음 주보다 뒤면 null.
  NaWeek? forWeek(int? week, DateTime today) {
    final sunday = week == null
        ? currentSunday(today)
        : _mostCommon([
            for (final c in courses)
              if (week <= c.weeks.length)
                if (c.classDates[week - 1] case final d?) naSunday(d, ''),
          ]);
    for (final w in open(today)) {
      if (w.sunday != sunday) continue;
      // 고른 주차가 있으면 반 카드와 같은 번호로
      return (sunday: w.sunday, number: week ?? w.number, parts: w.parts, chosen: w.chosen, partial: w.partial);
    }
    return null;
  }
}
