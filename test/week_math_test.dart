import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/dates.dart';
import 'package:coram_deo/features/record/logic/part_display.dart';
import 'package:coram_deo/features/week/logic/week_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('마지막으로 훈련한 주: 그날까지, 휴강과 날짜 없는 주는 빼고', () {
    const weeks = [
      WeekInfo(date: '2026-09-12'),
      WeekInfo(date: '2026-09-19'),
      WeekInfo(date: '2026-09-26', off: true),
      WeekInfo(date: ''),
      WeekInfo(date: '2026-10-10'),
    ];
    int? on(int month, int day) => lastHeldWeekIndex(weeks, DateTime.utc(2026, month, day));
    expect(
      [on(9, 1), on(9, 12), on(9, 18), on(9, 19), on(9, 26), on(10, 9), on(10, 10), on(12, 1)],
      [
        0, 0, 0, 1, 1, 1, 4, 4, //
      ],
    );
    expect(lastHeldWeekIndex(const [], DateTime.utc(2026)), isNull);
  });

  DateTime d(int m, int day) => DateTime.utc(2026, m, day);
  final classDates = <DateTime?>[for (var i = 0; i < 12; i++) addDays(d(9, 12), i * 7)];

  test('N주차 범위 = 훈련 날짜 − 6일 ~ 훈련 날짜 (6주차 10/17 → 10/11~10/17)', () {
    final r = weekRange(d(10, 17));
    expect(r.start, d(10, 11));
    expect(r.end, d(10, 17));
    expect(r.start.weekday, DateTime.sunday);
  });

  test('오늘이 속한 주차: 학기 전 1주, 끝나면 마지막 주', () {
    expect(currentWeekIndex(classDates, d(8, 1)), 0);
    expect(currentWeekIndex(classDates, d(9, 12)), 0); // 훈련날은 그 주
    expect(currentWeekIndex(classDates, d(9, 13)), 1); // 다음 날은 다음 주
    expect(currentWeekIndex(classDates, d(10, 14)), 5); // 6주차
    expect(currentWeekIndex(classDates, d(10, 17)), 5);
    expect(currentWeekIndex(classDates, d(12, 25)), 11);
    expect(currentWeekIndex(const [], d(10, 14)), isNull);
  });

  test('시간이 있는 DateTime도 날짜만 봐요', () {
    expect(currentWeekIndex(classDates, DateTime(2026, 10, 17, 23, 59)), 5);
    expect(dateOnly(DateTime(2026, 10, 17, 23, 59)), d(10, 17));
  });

  test('그 주 몇 번째 날', () {
    expect(dayIndexInWeek(d(10, 17), d(10, 11)), 0);
    expect(dayIndexInWeek(d(10, 17), d(10, 17)), 6);
    expect(dayIndexInWeek(d(10, 17), d(10, 10)), isNull);
    expect(dayIndexInWeek(d(10, 17), d(10, 18)), isNull);
    expect(dayOfWeek(d(10, 17), 3), d(10, 14));
  });

  test('달이 바뀌는 주 (11/7 → 11/1~11/7)', () {
    expect(weekRange(d(11, 7)).start, d(11, 1));
    expect(dayOfWeek(d(11, 7), 6), d(11, 7));
  });

  test('아직 오지 않은 날은 체크할 수 없음', () {
    expect(isFutureDay(d(10, 15), d(10, 14)), isTrue);
    expect(isFutureDay(d(10, 14), d(10, 14)), isFalse);
    expect(weekStarted(d(10, 17), d(10, 11)), isTrue);
    expect(weekStarted(d(10, 24), d(10, 17)), isFalse);
  });

  test('7비트 값에서 한 날 수, 켜고 끄기', () {
    expect(countDays(0), 0);
    expect(countDays(127), 7);
    expect(countDays(0x55), 4);
    expect(countDays(toggleDay(0, 6)), 1);
    expect(toggleDay(toggleDay(0, 3), 3), 0);
    expect(isDayOn(1 << 2, 2), isTrue);
  });

  test('표 글자·합계: 한 날 수 (새벽기도도 같은 방식)', () {
    expect(dailyCellText(127), '7');
    expect(dailyCellText(0), '');
    expect(dailyCellText(null), '');
    expect(dailyCellText(0, started: true), '0'); // 시작된 주는 하나도 안 했으면 0
    expect(dailyCellText(null, started: true), '0');
    expect(dailyCellText(3, started: true), '2');
    expect(scoreText(5), '+5'); // 강사 특별과제 점수
    expect(scoreText(100), '+100');
    expect(scoreText(0), '');
    expect(scoreText('o'), ''); // 예전 ○ 체크는 따로 그려요
    expect(scoreText(null), '');
    expect(dailyCellText(3), '2');
    expect(dailySummary(0x1F), '5/7');
    expect(dailySummary(0), '0/7');
  });

  test('날짜 없는 주는 건너뛰고, 끝나면 날짜 있는 마지막 주', () {
    final dates = <DateTime?>[d(9, 12), d(9, 19), null];
    expect(currentWeekIndex(dates, d(12, 1)), 1);
    expect(currentWeekIndex(dates, d(9, 15)), 1);
    expect(currentWeekIndex(const [null, null], d(9, 15)), 0);
  });

  test('오늘이 실제로 들어 있는 주 (학기 밖이면 없음)', () {
    expect(weekIndexContaining(classDates, d(10, 14)), 5);
    expect(weekIndexContaining(classDates, d(9, 6)), 0); // 1주 = 9/6~9/12
    expect(weekIndexContaining(classDates, d(8, 1)), isNull);
    expect(weekIndexContaining(classDates, d(12, 25)), isNull);
  });

  test('날짜 글자 읽기·쓰기', () {
    expect(tryParseYmd('2026-09-12'), d(9, 12));
    expect(tryParseYmd('2026-02-30'), isNull);
    expect(tryParseYmd('9/12'), isNull);
    expect(ymd(d(9, 6)), '2026-09-06');
    expect(mdw(d(10, 17)), '10/17(토)');
  });
}
