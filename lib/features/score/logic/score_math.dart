/// 점수 계산 (순수 Dart). 다 하면 0점이고 안 한 만큼 빼요. 한 주에 빼는 점수는 [CourseTemplate.max]까지.
library;

import 'dart:math' as math;

import '../../../core/models/course.dart';
import '../../../core/models/course_template.dart';
import '../../record/data/course_record.dart';
import '../../week/logic/week_math.dart';

/// 한 주 계산. [counted]는 앱이 뺀 점수(0 이하, 한 주 최대까지), [plus]는 특별과제로 받은 점수,
/// [missing]은 배점이 있는데 안 적은 고르는 칸 수.
typedef WeekScore = ({int counted, int plus, int missing});

/// 주 상태: 시작 전(또는 휴강, 날짜 없음)은 안 빼고, 진행 중에는 적은 것만, 끝난 주는 안 적은 칸도 안 한 것으로 빼요.
enum WeekPhase {
  none,
  open,
  ended;

  static WeekPhase of(WeekInfo w, DateTime today) {
    final d = w.classDate;
    if (w.off || d == null || !weekStarted(d, today)) return none;
    return isFutureDay(today, d) ? ended : open;
  }
}

/// 반에 있는 칸만 계산해요. 반에 없는 항목은 틀에 있어도 빼지 않아요.
WeekScore countWeek(Course c, CourseTemplate t, CourseRecord r, int week, DateTime today) {
  final phase = WeekPhase.of(c.weeks[week - 1], today);
  var minus = 0, plus = 0, missing = 0;
  for (final item in c.items) {
    for (final part in item.parts) {
      final value = r.value(week, item.id, part.id);
      if (part.type.isScore) {
        if (value is int) plus += value;
        continue;
      }
      final rule = t.minusOf(item.id, part);
      final each = rule['x'] ?? 0;
      if (phase == WeekPhase.none || rule.isEmpty) continue;
      if (part.type.isDaily) {
        // 해당 없는 칸
        if (value == MarkValue.dot.code) continue;
        final short = (rule['goal'] ?? 0) - countDays(value is int ? value : 0);
        if (phase == WeekPhase.ended && short > 0) minus += short * each;
      } else {
        final mark = MarkValue.fromCode(value);
        if (mark == null && each > 0) missing++;
        if (mark == MarkValue.x || (mark == null && phase == WeekPhase.ended)) minus += each;
        if (mark == MarkValue.late) minus += rule['late'] ?? 0;
      }
    }
  }
  return (counted: -math.min(minus, t.max), plus: plus, missing: missing);
}

/// 화면에 보이는 점수 글: 빼는 점수는 긴 빼기표(−5), 특별과제로 더 많으면 +3
String scoreLabel(int n) => n < 0 ? '−${-n}' : (n > 0 ? '+$n' : '0');
