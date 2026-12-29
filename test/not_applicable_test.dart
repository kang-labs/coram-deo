// '해당 없는 항목': 주 맞추기, 겹치기, 점수·출석, 저장과 되돌리기
import 'dart:convert';

import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_defaults.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/export/data/roster_excel.dart';
import 'package:coram_deo/features/not_applicable/data/na_repository.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/data/fixes.dart';
import 'package:coram_deo/features/record/data/local_store.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/score/logic/score_math.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/vacation/logic/vacation_providers.dart';
import 'package:coram_deo/features/week/logic/week_math.dart';
import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';

/// 첫 훈련날이 [first]인 12주 반
Course _course(String id, DateTime first, {List<ItemDef> items = defaultItems, Set<NaCell> na = const {}}) =>
    Course(id: id, name: id, weekday: first.weekday, weeks: fillWeeks(first, 12, const []), items: items, na: na);

final _tue = _course('tue', DateTime.utc(2026, 9, 8));
final _thu = _course('thu', DateTime.utc(2026, 9, 10));
final _sat = _course('sat', DateTime.utc(2026, 9, 12));

NaCell _cell(String sunday, String item, [String part = 'main']) => (sunday: sunday, itemId: item, partId: part);

/// 11/8 주간이 든 주차: 훈련날 11/10, 11/12, 11/14
const _sunday = '2026-11-08';
const _week = 10;

final _fridayPart = defaultItems.firstWhere((i) => i.id == 'friday').parts.first.id;

Set<NaCell> _all(String sunday) => {
  for (final i in defaultItems)
    for (final p in i.parts) _cell(sunday, i.id, p.id),
};

void main() {
  group('주 맞추기', () {
    test('같은 주일이 든 주는 화·목·토 반이 같은 주차, 금요기도회는 토요일 반이 한 주 앞', () {
      for (final (c, friday) in [(_tue, _week), (_thu, _week), (_sat, _week - 1)]) {
        final na = c.copyWith(na: {_cell(_sunday, 'festival', 'review'), _cell(_sunday, 'friday', _fridayPart)});
        expect(c.weekOfSunday(_sunday), _week, reason: c.id);
        final weeks = {for (final (w, i, _) in na.naCells) i: w};
        expect(weeks['festival'], _week, reason: c.id);
        expect(weeks['friday'], friday, reason: c.id);
      }
      // 11/6 금요일은 어느 반이든 11/8 주간
      for (final d in [DateTime.utc(2026, 11, 10), DateTime.utc(2026, 11, 12), DateTime.utc(2026, 11, 7)]) {
        expect(naSunday(d, 'friday'), _sunday);
      }
      // 1주: 9/8, 9/10, 9/12가 모두 9/6 주일
      for (final c in [_tue, _thu, _sat]) {
        expect(naSunday(c.classDates.first!, 'festival'), '2026-09-06');
      }
    });

    test('요일마다 그 주의 주일은 훈련날까지 7일 안', () {
      for (var i = 0; i < 7; i++) {
        final date = DateTime.utc(2026, 11, 8 + i);
        expect(naSunday(date, 'x'), _sunday);
      }
    });

    test('휴강으로 한 주 밀린 반도 날짜로 찾고, 그 주간에 훈련 주가 없는 반에는 안 보임', () {
      final weeks = [..._tue.weeks];
      // 5주(10/6)부터 한 주씩 밀림
      for (var i = 4; i < weeks.length; i++) {
        weeks[i] = _tue.weeks[i].copyWith(date: ymdAfter(_tue.weeks[i].date, 7));
      }
      final late = _tue.copyWith(weeks: weeks, na: {_cell(_sunday, 'festival', 'review')});
      expect(late.isNa(9, 'festival', 'review'), isTrue);
      expect(late.isNa(10, 'festival', 'review'), isFalse);
      expect(late.weekOfSunday('2026-10-04'), isNull);
      // 저장은 항목·칸만 보고(나중에 날짜가 생겨도 적용되게), 보여 줄 때 날짜로 걸러요
      expect(late.hasNaPart(_cell('2026-10-04', 'qt')), isTrue);
      expect(late.hasNaPart(_cell('2026-10-04', '없는 항목')), isFalse);
      expect(late.copyWith(na: {_cell('2026-10-04', 'qt')}).naCells, isEmpty);
      // 표에는 많은 쪽 주차 번호
      final board = NaBoard([late, _thu, _sat]);
      expect(board.weeks.firstWhere((w) => w.sunday == _sunday).number, 10);
    });

    test('카드: 이번 주간, 고른 주차, 다음 주까지만', () {
      final board = NaBoard([_tue, _thu, _sat]);
      final wed = DateTime.utc(2026, 11, 11);
      expect(board.currentSunday(DateTime.utc(2026, 11, 8)), _sunday);
      expect(board.currentSunday(DateTime.utc(2026, 11, 14)), _sunday);
      expect(board.forWeek(null, wed)!.number, 10);
      expect(board.forWeek(11, wed)!.sunday, '2026-11-15');
      expect(board.forWeek(12, wed), isNull);
      expect(board.forWeek(3, wed)!.sunday, '2026-09-20');
      expect(board.open(wed).last.sunday, '2026-11-15');
      // 학기 전에는 첫 주간, 끝난 뒤에는 마지막 주간
      expect(board.currentSunday(DateTime.utc(2026, 8, 1)), '2026-09-06');
      expect(board.currentSunday(DateTime.utc(2027, 1, 1)), '2026-11-22');
      // 토요일 반 마지막 금요기도회는 그 뒤 주간에 그 항목만
      final last = board.open(DateTime.utc(2026, 11, 25)).last;
      expect((last.sunday, last.number, {for (final p in last.parts) p.itemId}.join()), ('2026-11-29', 12, 'friday'));
      expect(NaBoard(const []).forWeek(null, wed), isNull);
    });
  });

  group('이번 주간과 다음 주', () {
    /// 11/8 주간(10주)부터 [days]일 밀린 반
    Course skip(Course c, int days) {
      final weeks = [...c.weeks];
      for (var i = 9; i < weeks.length; i++) {
        weeks[i] = c.weeks[i].copyWith(date: ymdAfter(c.weeks[i].date, days));
      }
      return c.copyWith(weeks: weeks);
    }

    test('모든 반이 쉬는 주: 전 주에 그다음 훈련 주를 미리 정하고, 쉬는 주에는 카드도 다음 훈련 주', () {
      for (final days in [7, 14]) {
        final board = NaBoard([
          for (final c in [_tue, _thu, _sat]) skip(c, days),
        ]);
        final next = days == 7 ? '2026-11-15' : '2026-11-22';
        final before = DateTime.utc(2026, 11, 4);
        expect(board.currentSunday(before), '2026-11-01');
        expect(board.lastSunday(before), days == 7 ? '2026-11-15' : next);
        expect(board.forWeek(10, before)!.sunday, next);
        expect(board.forWeek(11, before), isNull);
        final off = DateTime.utc(2026, 11, 11);
        expect((board.currentSunday(off), board.forWeek(null, off)!.number), (next, 10));
        for (final c in board.courses) {
          expect(currentWeekIndex(c.classDates, off)! + 1, 10);
        }
        expect(board.lastSunday(off), next);
      }
    });

    test('카드 주차는 늘 반 카드 가운데 가장 이른 주', () {
      for (final courses in [
        [_tue, _thu, _sat],
        [_tue, _thu],
        [
          for (final c in [_tue, _thu]) skip(c, 7),
        ],
      ]) {
        final board = NaBoard(courses);
        for (var i = 0; i < 120; i++) {
          final today = DateTime.utc(2026, 8, 20 + i);
          final shown = [for (final c in courses) currentWeekIndex(c.classDates, today)! + 1]..sort();
          expect(board.forWeek(null, today)?.number, shown.first, reason: '$today');
        }
      }
    });

    test('마지막으로 정할 수 있는 주간: 달력의 이번 주일 + 7일, 학기 전에는 첫 주간 + 7일', () {
      final board = NaBoard([_tue, _thu]);
      // 금요일이라 카드는 벌써 다음 주간이지만 한계는 그대로
      expect(board.currentSunday(DateTime.utc(2026, 11, 13)), '2026-11-15');
      expect(board.lastSunday(DateTime.utc(2026, 11, 13)), '2026-11-15');
      expect(board.lastSunday(DateTime.utc(2026, 11, 15)), '2026-11-22');
      expect(board.lastSunday(DateTime.utc(2026, 8, 1)), '2026-09-13');
    });

    test('반마다 주간이 갈려도 고른 주차와 카드의 주차가 같음', () {
      final board = NaBoard([_tue, skip(_thu, 7), skip(_sat, 7)]);
      for (var w = 1; w <= 11; w++) {
        expect(board.forWeek(w, DateTime.utc(2026, 11, 18))!.number, w);
      }
    });
  });

  group('반마다 다른 항목', () {
    const extra = ItemDef(
      id: 'extra',
      label: '특강',
      parts: [PartDef(id: 'main', label: '특강', type: PartType.mark)],
    );
    final small = _course('small', DateTime.utc(2026, 9, 8), items: [defaultItems.first, extra]);

    test('합쳐서 보여 주고, 한 반만 켜져 있어도 켜진 것', () {
      final week = NaBoard([
        _tue,
        small.copyWith(na: {_cell(_sunday, 'extra')}),
      ]).weeks.firstWhere((w) => w.sunday == _sunday);
      expect(week.parts.map((p) => p.title), containsAll(['훈련 출석', '큐티', '특강']));
      expect(week.parts.map((p) => (p.itemId, p.partId)).toSet().length, week.parts.length);
      expect(week.chosen, {_cell(_sunday, 'extra')});
      // 그 칸이 있는 반은 다 켜져서 남은 반이 없어요
      expect(week.partial, isEmpty);
      final some = NaBoard([
        _tue.copyWith(na: {_cell(_sunday, 'attend', 'att')}),
        small,
      ]).weeks.firstWhere((w) => w.sunday == _sunday);
      expect(some.chosen, some.partial);
      expect(some.partial, {_cell(_sunday, 'attend', 'att')});
    });

    test('그 칸이 있는 반에만 저장', () async {
      final db = FakeServerDb();
      for (final c in [_tue, small]) {
        await CourseRepository(db).save(c);
      }
      final done = await NaRepository(db).save(['tue', 'small'], {_cell(_sunday, 'extra'): true});
      expect(done.map((c) => c.cid), ['small']);
      expect((await db.doc('courses/tue').get()).data()!.containsKey('na'), isFalse);
    });
  });

  group('겹치기', () {
    final all = _tue.copyWith(na: _all(_sunday));
    final record = CourseRecord.empty
        .withValue(_week, 'attend', 'att', 'x')
        .withValue(_week, 'attend', 'review', 'dot', note: '출장')
        .withValue(_week, 'bible', 'main', 3)
        .withValue(_week, 'task', 'main', 5)
        .withValue(_week, 'verse', 'main', 'x')
        .withValue(_week - 1, 'attend', 'att', 'o');

    test('모든 칸 종류가 사유 없는 점이 되고 다른 주와 원본은 그대로', () {
      final shown = record.withNa(all);
      for (final i in defaultItems) {
        for (final p in i.parts) {
          expect(shown.entry(_week, i.id, p.id), (value: 'dot', note: null), reason: '${i.id}/${p.id}');
        }
      }
      expect(shown.value(_week - 1, 'attend', 'att'), 'o');
      expect(record.value(_week, 'bible', 'main'), 3);
      expect(record.withNa(_tue), same(record));
    });

    test('점수: 안 한 것도 안 적은 것도 빼지 않고, 특별과제도 안 더함', () {
      final today = DateTime.utc(2026, 12, 1);
      final t = CourseTemplate.standard;
      expect(countWeek(_tue, t, record, _week, today).counted, lessThan(0));
      expect(countWeek(all, t, record.withNa(all), _week, today), (counted: 0, plus: 0, missing: 0));
      // 요일 칸 하나만 정해도 그 칸만 안 빼요
      final only = _tue.copyWith(na: {_cell(_sunday, 'bible')});
      final light = CourseTemplate(max: 1000, items: t.items);
      final minus = countWeek(_tue, light, CourseRecord.empty, _week, today).counted;
      final rule = t.minusOf('bible', _tue.items.firstWhere((i) => i.id == 'bible').parts.first);
      expect(
        countWeek(only, light, CourseRecord.empty.withNa(only), _week, today).counted - minus,
        rule['goal']! * rule['x']!,
      );
    });

    test('출석 수, 안 적은 사람, 내 출석 수에서 빠지고 고친 칸보다 먼저', () {
      final c = _tue.copyWith(na: {_cell(_sunday, 'attend', 'att')});
      final today = DateTime.utc(2026, 11, 10);
      final members = [
        Member(uid: 'a', name: '이순신', record: record),
        Member(
          uid: 'b',
          name: '정약용',
          record: CourseRecord.empty,
          fixes: const Fixes({(_week, 'attend', 'att'): (value: 'late', by: '김국원', at: 1, old: null)}),
        ),
        const Member(uid: 'c', name: '강감찬', record: CourseRecord.empty),
      ];
      expect(unregistered(_tue, members, _week, today).map((m) => m.uid), ['c']);
      expect(unregistered(c, members, _week, today), isEmpty);
      expect(attendance(c, members, _week), (o: 0, late: 0, x: 0, blank: 0));
      expect(
        (attendanceIsNa(c, _week), attendanceIsNa(c, _week - 1), attendanceIsNa(_tue, _week)),
        (true, false, false),
      );
      expect(myAttendance(_tue, record), (o: 1, late: 0, x: 1));
      expect(myAttendance(c, record.withNa(c)), (o: 1, late: 0, x: 0));
      // 반이 바뀌면 다시 겹쳐요
      expect(members[0].shownIn(c).value(_week, 'attend', 'att'), 'dot');
      expect(members[0].shownIn(_tue).value(_week, 'attend', 'att'), 'x');
    });

    test('엑셀: 모든 칸 종류가 점', () {
      final ClassBook book = (
        course: all,
        members: [Member(uid: 'a', name: '이순신', record: record)],
        scores: (template: CourseTemplate.standard, changes: const {}, reviews: const {}),
      );
      final sheet = Excel.decodeBytes(buildCourseExcel(book, DateTime.utc(2026, 12, 1))).tables['$_week주차']!;
      final parts = [for (final i in defaultItems) ...i.parts].length;
      final row = [for (final c in sheet.rows[1]) '${c?.value ?? ''}'];
      expect(row.sublist(1, parts + 1), everyElement('·'));
      expect(row[parts + 1], '0');
    });

    test('폰: 보이는 것에만 겹치고, 올리는 값과 저장한 값은 그대로. 지난 출석부도 점', () async {
      SharedPreferences.setMockInitialValues({
        LocalStore.courseIdKey: 'tue',
        LocalStore.nameKey: '홍길동',
        'rec.tue': record.toJson(),
        'rec.old': record.toJson(),
      });
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      await store.saveSnapshot(_course('old', DateTime.utc(2026, 9, 8), na: _all(_sunday)));
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentCourseProvider.overrideWith((ref) => Stream.value(all)),
          allCoursesProvider.overrideWith((ref) => Stream.value([all])),
          vacationProvider.overrideWith(_NoVacation.new),
        ],
      );
      addTearDown(container.dispose);
      container.listen(shownRecordProvider, (_, _) {});
      await container.read(currentCourseProvider.future);
      expect(container.read(shownRecordProvider).value(_week, 'bible', 'main'), 'dot');
      expect(container.read(fixedRecordProvider), record);
      expect(prefs.getString('rec.tue'), record.toJson());
      expect(container.read(naCellProvider((_week, 'verse', 'main'))), isTrue);
      expect(container.read(naCellProvider((_week - 1, 'verse', 'main'))), isFalse);
      final books = container.read(pastBooksProvider);
      expect(books.map((b) => b.course.id), ['old']);
      expect(books.single.record.value(_week, 'attend', 'att'), 'dot');
    });

    test('방학: 체크한 것이 없으면 해당 없음만으로 지난 출석부가 생기지 않음', () async {
      for (final (saved, count) in [(CourseRecord.empty, 0), (record, 1)]) {
        SharedPreferences.setMockInitialValues({LocalStore.courseIdKey: 'tue', 'rec.tue': saved.toJson()});
        final prefs = await SharedPreferences.getInstance();
        await LocalStore(prefs).saveSnapshot(all);
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            allCoursesProvider.overrideWith((ref) => Stream.value([all])),
            vacationProvider.overrideWith(_Vacation.new),
          ],
        );
        addTearDown(container.dispose);
        final books = container.read(pastBooksProvider);
        expect(books.length, count);
        if (count > 0) expect(books.single.record.value(_week, 'attend', 'att'), 'dot');
      }
    });
  });

  group('저장', () {
    final review = _cell(_sunday, 'festival', 'review');
    late FakeServerDb db;
    late NaRepository repo;
    const ids = ['tue', 'thu', 'sat'];

    Future<Course> read(String id) async => Course.fromMap(id, (await db.doc('courses/$id').get()).data()!);

    setUp(() async {
      db = FakeServerDb();
      repo = NaRepository(db);
      for (final c in [_tue, _thu, _sat]) {
        await CourseRepository(db).save(c);
      }
    });

    test('모든 반에 저장하고 되돌리면 처음처럼', () async {
      final fri = _cell(_sunday, 'friday', _fridayPart);
      final done = await repo.save(ids, {review: true, fri: true});
      expect(done.length, 6);
      expect((await read('tue')).isNa(10, 'friday', _fridayPart), isTrue);
      expect((await read('sat')).isNa(9, 'friday', _fridayPart), isTrue);
      expect((await read('sat')).isNa(10, 'festival', 'review'), isTrue);
      await repo.undo(done);
      for (final id in ids) {
        expect((await read(id)).na, isEmpty);
      }
    });

    test('이미 같은 값이면 안 쓰고, 되돌리기는 내가 바꾼 칸만', () async {
      final qt = _cell(_sunday, 'qt');
      // 다른 사람이 화요일 반에 먼저 정함
      await repo.save(['tue'], {review: true});
      // 내가 저장하는 사이 다른 사람이 큐티를 정함
      db.meanwhile = () async => db.doc('courses/thu').update({'na.$_sunday.qt.main': true});
      final done = await repo.save(ids, {review: true});
      expect(done.map((c) => c.cid), ['thu', 'sat']);
      await repo.undo(done);
      expect((await read('tue')).na, {review});
      expect((await read('thu')).na, {qt});
      expect((await read('sat')).na, isEmpty);
    });

    test('그사이 남이 다시 바꾼 칸은 되돌리지 않음', () async {
      await repo.save(ids, {review: true});
      final off = await repo.save(ids, {review: false});
      await repo.save(['tue'], {review: true});
      await repo.save(['tue'], {review: false});
      final on = await repo.save(['thu'], {review: true});
      await repo.undo(off);
      expect((await read('thu')).na, {review});
      expect(on.single.cid, 'thu');
    });

    test('그 주간 날짜가 없는 반에도 적어 두어, 나중에 날짜를 넣으면 적용됨. 되돌리면 함께 지움', () async {
      final weeks = [..._thu.weeks];
      weeks[_week - 1] = weeks[_week - 1].copyWith(date: '');
      final courses = CourseRepository(db);
      await courses.save(_thu.copyWith(weeks: weeks));
      final done = await repo.save(ids, {review: true});
      expect(done.length, 3);
      expect((await read('thu')).naCells, isEmpty);
      await courses.save((await read('thu')).copyWith(weeks: _thu.weeks));
      expect((await read('thu')).isNa(_week, 'festival', 'review'), isTrue);
      await repo.undo(done);
      expect((await read('thu')).na, isEmpty);
    });

    test('보내기 바로 전에 바꿀 칸을 알림', () async {
      await repo.save(['tue'], {review: true});
      List<NaChange>? sent;
      final done = await repo.save(ids, {review: true}, onTry: (x) => sent = x);
      expect(sent, done);
      expect(done.map((c) => c.cid), ['thu', 'sat']);
    });

    test('한 반이라도 못 읽으면 하나도 저장 안 함', () async {
      db.unreadable = 'courses/sat';
      await expectLater(repo.save(ids, {review: true}), throwsA(anything));
      db.unreadable = null;
      for (final id in ids) {
        expect((await read(id)).na, isEmpty);
      }
    });

    test('반 편집 저장은 값을 지우지도 옛 값으로 되살리지도 않고, 새 학기로 안 따라감', () async {
      final courses = CourseRepository(db);
      final before = await read('tue');
      final done = await repo.save(ids, {review: true});
      await courses.save(before.copyWith(name: '새 이름'));
      final saved = await read('tue');
      expect(saved.name, '새 이름');
      expect(saved.na, {review});
      await repo.undo(done);
      await courses.save(saved);
      expect((await read('tue')).na, isEmpty);
      final next = nextSemesterCopy(saved, id: 'n', semester: 1);
      expect(next.na, isEmpty);
      expect(next.toMap().containsKey('na'), isFalse);
    });
  });

  test('옛 자료: 값이 없거나 모양이 달라도 읽고, 폰 사본에는 그대로 남음', () {
    final old = _tue.toMap();
    expect(old.containsKey('na'), isFalse);
    expect(Course.fromMap('tue', old).na, isEmpty);
    for (final bad in [
      'x',
      3,
      <Object>[],
      {'2026-11-08': 1},
      {
        '2026-11-08': {'qt': true},
      },
    ]) {
      expect(Course.fromMap('tue', {...old, 'na': bad}).na, isEmpty);
    }
    final some = _tue.copyWith(na: {_cell(_sunday, 'qt'), _cell(_sunday, 'attend', 'att')});
    final back = Course.fromMap('tue', jsonDecode(jsonEncode(some.toMap())) as Map<String, dynamic>);
    expect(back, some);
    expect(back.hashCode, some.hashCode);
    expect(some, isNot(_tue));
    expect(
      Course.fromMap('tue', {
        ...old,
        'na': {
          _sunday: {
            'qt': {'main': false, 'x': 'true'},
          },
        },
      }).na,
      isEmpty,
    );
  });
}

String ymdAfter(String date, int days) =>
    DateTime.parse('${date}T00:00:00Z').add(Duration(days: days)).toIso8601String().substring(0, 10);

class _NoVacation extends VacationController {
  @override
  AsyncValue<bool> build() => const AsyncData(false);
}

class _Vacation extends VacationController {
  @override
  AsyncValue<bool> build() => const AsyncData(true);
}
