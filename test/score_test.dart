import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_items.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/features/export/data/roster_excel.dart';
import 'package:coram_deo/features/notice/data/push_service.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/data/fixes.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/score/data/score_repository.dart';
import 'package:coram_deo/features/score/logic/score_math.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_course.dart';

/// 2주(9/19)는 끝났고 3주는 휴강, 6주(10/17)는 진행 중
final _today = DateTime.utc(2026, 10, 14);
final _t = CourseTemplate.standard;

/// 그 주를 다 한 기록
CourseRecord _full(Course c, int week) {
  var r = CourseRecord.empty;
  for (final i in c.items) {
    for (final p in i.parts) {
      if (p.type.isScore) continue;
      r = r.withValue(week, i.id, p.id, p.type.isDaily ? 127 : 'o');
    }
  }
  return r;
}

WeekScore _score(CourseRecord r, {int week = 2, Course? c}) => countWeek(c ?? fakeCourse(), _t, r, week, _today);

Member _m(String uid, CourseRecord r, [Fixes fixes = Fixes.empty]) =>
    Member(uid: uid, name: uid, record: r, fixes: fixes);

ClassBook _book(List<Member> members, [Map<String, Map<int, ScoreChange>> changes = const {}]) =>
    (course: fakeCourse(), members: members, scores: (template: _t, changes: changes, reviews: const {}));

void main() {
  final full = _full(fakeCourse(), 2);

  test('다 하면 0점, 지각 -3, 결석 -10, 모자란 횟수마다 -1, 특별과제는 더하기', () {
    expect(_score(full), (counted: 0, plus: 0, missing: 0));
    expect(_score(full.withValue(2, 'attend', 'att', 'late')).counted, -3);
    expect(_score(full.withValue(2, 'attend', 'att', 'x')).counted, -10);
    expect(_score(full.withValue(2, 'bible', 'main', 7)).counted, -2); // 5회 중 3회
    expect(_score(full.withValue(2, 'dawn', 'main', 1)).counted, -2); // 3회 중 1회
    expect(_score(full.withValue(2, 'dawn', 'main', 7)).counted, 0);
    expect(_score(full.withValue(2, 'prep', 'main', 'x')).counted, -1);
    expect(_score(full.withValue(2, 'prep', 'main', 'dot', note: '휴일')).counted, 0); // 사유는 안 빼요
    expect(_score(full.withValue(2, 'task', 'main', 5)), (counted: 0, plus: 5, missing: 0));
  });

  test('한 주에 최대 -10, 안 적은 칸은 안 한 것으로', () {
    final s = _score(CourseRecord.empty);
    expect(s.counted, -10);
    expect(s.missing, greaterThan(0));
  });

  test('휴강과 시작 전은 안 빼고, 진행 중인 주는 적은 것만 빼요', () {
    expect(_score(CourseRecord.empty, week: 3).counted, 0);
    expect(_score(CourseRecord.empty, week: 12).counted, 0);
    expect(_score(CourseRecord.empty, week: 6).counted, 0);
    expect(_score(CourseRecord.empty.withValue(6, 'attend', 'att', 'late'), week: 6).counted, -3);
  });

  test('반에 없는 항목은 안 빼고, 이름만 바꾼 항목은 배점 그대로, 껐다 켜면 자리와 기록 그대로', () {
    final c = fakeCourse();
    final off = c.copyWith(items: withoutPart(c.items, 'dawn', 'main'));
    final noDawn = full.withValue(2, 'dawn', 'main', null);
    expect(_score(noDawn).counted, -3);
    expect(_score(noDawn, c: off).counted, 0);

    final renamed = c.copyWith(items: [for (final i in c.items) i.id == 'happy' ? i.copyWith(label: '행복모임') : i]);
    final happy = c.items.firstWhere((i) => i.id == 'happy');
    expect(_score(full.withValue(2, 'happy', happy.parts.first.id, 'x'), c: renamed).counted, -1);

    final on = withPart(off.items, c.items, 'dawn', 'main');
    expect([for (final i in on) i.id], [for (final i in c.items) i.id]);
    expect(_score(full, c: c.copyWith(items: on)).counted, 0);

    // 칸이 여럿인 항목도 칸만 빠졌다가 제자리로
    final noReview = withoutPart(c.items, 'attend', 'review');
    expect(noReview.firstWhere((i) => i.id == 'attend').parts.map((p) => p.id), ['att']);
    expect(withPart(noReview, c.items, 'attend', 'review'), c.items);
  });

  test('그 반에만 있는 항목은 반에 적은 점수로', () {
    const own = ItemDef(
      id: 'own',
      label: '전도',
      parts: [
        PartDef(id: 'main', label: '전도', type: PartType.mark, minus: {'x': 2}),
      ],
    );
    final c = fakeCourse();
    expect(_score(full, c: c.copyWith(items: [...c.items, own])).counted, -2);
    expect(ItemDef.fromMap(own.toMap()), own);
  });

  test('총점 바꾸기는 계산한 점수를 대신하고 특별과제는 따로 더해요. 누적과 검토 비교에도 들어가요', () {
    final a = _m('a', full.withValue(2, 'attend', 'att', 'x').withValue(2, 'task', 'main', 3));
    final plain = _book([a]);
    expect(plain.total(a, 2, _today), -7);
    final changed = _book(
      [a],
      {
        'a': {2: (score: -4, by: '박국장', at: 1)},
      },
    );
    expect(changed.total(a, 2, _today), -1);
    expect(changed.sum(a, _today) - plain.sum(a, _today), 6);
    final review = (by: '박국장', totals: plain.totals(2, _today));
    expect(ReviewState.of(null, {}), ReviewState.none);
    expect(ReviewState.of(review, plain.totals(2, _today)), ReviewState.done);
    expect(ReviewState.of(review, changed.totals(2, _today)), ReviewState.changed);
  });

  test('고친 칸: 화면과 점수는 고친 값, 서버 형식 왕복, 고치기 전 값 기억', () {
    const fixes = Fixes({(2, 'attend', 'att'): (value: 'o', by: '김국원', at: 7, old: 'x')});
    final m = _m('a', full.withValue(2, 'attend', 'att', 'x'), fixes);
    expect(m.shown.value(2, 'attend', 'att'), 'o');
    expect(_book([m]).total(m, 2, _today), 0);
    expect(Fixes.fromMap(fixes.toMap()), fixes);
    expect(Fixes.fromJson(fixes.toJson()), fixes);
    expect(Fixes.fromMap('bad'), Fixes.empty);
  });

  test('등록 알림 받을 사람: 출석을 안 적은 사람만, 휴강과 출석 칸이 없는 반은 없음', () {
    final c = fakeCourse();
    final members = [_m('a', full), _m('b', CourseRecord.empty.withValue(2, 'bible', 'main', 1))];
    expect([for (final m in unregistered(c, members, 2, _today)) m.uid], ['b']);
    expect(unregistered(c, members, 3, _today), isEmpty);
    expect(unregistered(c, members, 12, _today), isEmpty);
    final none = c.copyWith(
      items: [
        for (final i in c.items)
          if (i.id != 'attend') i,
      ],
    );
    expect(unregistered(none, members, 2, _today), isEmpty);
  });

  test('과정 틀 서버 형식 왕복, 모양이 다르면 null, 새 반 항목에는 배점이 안 들어감', () {
    expect(CourseTemplate.fromMap(_t.toMap()), _t);
    expect(CourseTemplate.fromMap(_t.copyWith(max: 5).toMap())!.max, 5);
    expect(CourseTemplate.fromMap({'items': 'bad'}), isNull);
    expect(_t.classItems, fakeCourse().items);
    expect(allKnownItems(withoutPart(_t.classItems, 'qt', 'main'), _t.classItems), hasLength(_t.items.length));
  });

  test('합칠 때: 바꾼 총점은 주마다 합치고 앞이 먼저, 빈 문서여도 뒤의 것을 잃지 않음', () {
    expect(
      ScoreRepository.mergeWeeks([
        {'5': 'new', '1': 'new'},
        null,
        {'1': 'old', '2': 'old'},
      ]),
      {'5': 'new', '1': 'new', '2': 'old'},
    );
    expect(
      ScoreRepository.mergeWeeks([
        <String, Object>{},
        {'1': 'old'},
      ]),
      {'1': 'old'},
    );
  });

  test('고친 칸을 본인 값으로 되돌리기: 사유까지, 본인이 새로 적은 값은 그대로', () {
    const cell = (2, 'attend', 'att');
    const fixes = Fixes({
      cell: (value: 'o', by: '', at: 0, old: {'v': 'x', 'note': '감기'}),
      (2, 'qt', 'main'): (value: 0, by: '', at: 0, old: 3),
    });
    final fixed = CourseRecord.empty.withValue(2, 'attend', 'att', 'o');
    final back = fixes.undo(fixed);
    expect(back.entry(2, 'attend', 'att'), (value: 'x', note: '감기'));
    expect(back.value(2, 'qt', 'main'), 3);
    expect(fixes.stillFixed(fixed, cell), isTrue);
    expect(fixes.undo(fixed.withValue(2, 'attend', 'att', 'late')).value(2, 'attend', 'att'), 'late');
  });

  test('반 칸의 종류가 틀과 달라도 모양이 같으면(mark, ox) 틀 배점, 다르면 반에서 정한 배점', () {
    final own = _t.items.firstWhere((i) => i.id == 'attend').parts.firstWhere((p) => p.type == PartType.mark);
    final minus = _t.minusOf('attend', own);
    expect(minus, isNotEmpty);
    expect(_t.minusOf('attend', own.copyWith(type: PartType.ox, minus: const {})), minus);
    final days = own.copyWith(type: PartType.days, minus: const {'x': 2, 'goal': 3});
    expect(_t.covers('attend', days), isFalse);
    expect(_t.minusOf('attend', days), {'x': 2, 'goal': 3});
  });

  test('알림 주제: 전체, 내 반, 나. 관리자만 피드백', () {
    expect(pushTopics('a', 'u1'), {'all', 'course_a', 'user_u1'});
    expect(pushTopics(null, 'u1', admin: true), {'all', 'user_u1', 'admin'});
  });

  test('엑셀: 합계 시트에 주차별 총점과 누적', () {
    final bytes = buildCourseExcel(_book([_m('a', full.withValue(2, 'attend', 'att', 'late'))]), _today);
    final book = Excel.decodeBytes(bytes);
    final sheet = book.tables[book.tables.keys.first]!;
    final head = [for (final c in sheet.rows.first) '${c?.value}'];
    expect((head.first, head[3], head.last), ('이름', '2주', '누적'));
    expect('${sheet.rows[1][3]?.value}', '-3');
  });
}
