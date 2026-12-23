/// 주차 계산 (순수 Dart). 한 주 = 그 주 훈련날로 끝나는 7일.
library;

import '../../../core/dates.dart';
import '../../../core/models/course.dart' show WeekInfo;

/// 한 주의 날 수
const daysPerWeek = 7;

/// N주차 범위: (훈련 날짜 − 6일) ~ (훈련 날짜)
({DateTime start, DateTime end}) weekRange(DateTime classDate) {
  final end = dateOnly(classDate);
  return (start: addDays(end, -(daysPerWeek - 1)), end: end);
}

/// 그 주 i번째 날 (0 = 첫날, 6 = 훈련날)
DateTime dayOfWeek(DateTime classDate, int index) => addDays(weekRange(classDate).start, index);

/// 그 주에서 [day]가 몇 번째 날인지 (0~6). 그 주가 아니면 null.
int? dayIndexInWeek(DateTime classDate, DateTime day) {
  final i = daysBetween(weekRange(classDate).start, day);
  return i >= 0 && i < daysPerWeek ? i : null;
}

/// 오늘 기준으로 보여 줄 주차 순번(0부터). 학기 전이면 0(1주), 끝났으면 날짜가 있는 마지막 주.
/// 주 사이에 빈 날이 있으면 그 뒤에 오는 주를 고릅니다. 날짜 없는 주는 건너뛰어요.
/// [classDates]가 비면 null, 날짜가 하나도 없으면 0.
int? currentWeekIndex(List<DateTime?> classDates, DateTime today) {
  if (classDates.isEmpty) return null;
  final t = dateOnly(today);
  int? lastDated;
  for (var i = 0; i < classDates.length; i++) {
    final d = classDates[i];
    if (d == null) continue;
    if (!t.isAfter(dateOnly(d))) return i;
    lastDated = i;
  }
  return lastDated ?? 0;
}

/// [day]까지 실제로 훈련한 마지막 주차 순번(0부터): 훈련날이 [day]이거나 그 전인 주 중 마지막.
/// 휴강과 날짜 없는 주는 훈련한 주가 아니라 건너뛰어요. 한 번도 안 했으면 0(1주), 주가 없으면 null.
int? lastHeldWeekIndex(List<WeekInfo> weeks, DateTime day) {
  if (weeks.isEmpty) return null;
  final last = weeks.lastIndexWhere((w) {
    final d = w.classDate;
    return d != null && !w.off && !isFutureDay(d, day);
  });
  return last < 0 ? 0 : last;
}

/// 오늘이 실제로 그 주 범위(훈련날−6 ~ 훈련날) 안에 있는 주차 순번. 없으면 null ('이번 주' 표시용).
int? weekIndexContaining(List<DateTime?> classDates, DateTime today) {
  for (var i = 0; i < classDates.length; i++) {
    final d = classDates[i];
    if (d != null && dayIndexInWeek(d, today) != null) return i;
  }
  return null;
}

/// 아직 오지 않은 날인지 (체크할 수 없음)
bool isFutureDay(DateTime day, DateTime today) => dateOnly(day).isAfter(dateOnly(today));

/// 그 주가 시작됐는지 (첫날이 오늘이거나 지났음)
bool weekStarted(DateTime classDate, DateTime today) => !isFutureDay(weekRange(classDate).start, today);

/// 7비트 체크 값에서 한 날 수 (bit0 = 그 주 첫날)
int countDays(int mask) {
  var n = 0;
  for (var i = 0; i < daysPerWeek; i++) {
    if (mask & (1 << i) != 0) n++;
  }
  return n;
}

/// [index]번째 날을 켜거나 끈 새 값
int toggleDay(int mask, int index) => (mask ^ (1 << index)) & ((1 << daysPerWeek) - 1);

bool isDayOn(int mask, int index) => mask & (1 << index) != 0;
