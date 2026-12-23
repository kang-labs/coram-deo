import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../record/data/course_record.dart';
import '../../staff/logic/class_book.dart' show attendPart;

/// 내 훈련 출석 수. 출석 칸이 없는 반이면 null.
({int o, int late, int x})? myAttendance(Course c, CourseRecord record) {
  final at = attendPart(c);
  if (at == null) return null;
  final values = [for (var w = 1; w <= c.weeks.length; w++) MarkValue.fromCode(record.value(w, at.$1.id, at.$2.id))];
  int count(MarkValue v) => values.where((e) => e == v).length;
  return (o: count(MarkValue.o), late: count(MarkValue.late), x: count(MarkValue.x));
}

/// 방학 화면의 '인터넷 연결이 없어요': 폰에 남은 값만 보고 있은 지 3초가 지나면 true.
/// 앱을 열면 서버 답이 오기 전에 늘 잠깐 폰에 남은 값을 보여서, 바로 띄우면 깜빡여요.
final vacationOfflineProvider = StreamProvider.autoDispose<bool>((ref) {
  final cached = ref.watch(semesterStateProvider.select((s) => s.valueOrNull?.fromCache ?? false));
  final out = StreamController<bool>()..add(false);
  final timer = cached ? Timer(const Duration(seconds: 3), () => out.add(true)) : null;
  ref.onDispose(() {
    timer?.cancel();
    out.close();
  });
  return out.stream;
});
