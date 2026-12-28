import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:coram_deo/app/app.dart';
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/app/widgets.dart';
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_defaults.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/features/admin/ui/admin_screen.dart';
import 'package:coram_deo/features/admin/ui/leaders_sheet.dart';
import 'package:coram_deo/features/home/ui/home_shell.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/admin/ui/course_editor_screen.dart';
import 'package:coram_deo/features/archive/ui/past_books_screen.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/home/logic/home_providers.dart';
import 'package:coram_deo/features/home/ui/record_tab.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/roster/ui/roster_view.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/staff/ui/staff_tab.dart';
import 'package:coram_deo/features/vacation/ui/vacation_view.dart';
import 'package:coram_deo/features/week/logic/week_providers.dart';
import 'package:coram_deo/features/week/ui/this_week_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/fake_firestore.dart';
import 'helpers/kr_finders.dart';

class _Today extends TodayController {
  _Today(this.day);

  final DateTime day;

  @override
  DateTime build() => day;
}

/// 학기 읽기만 정해 준 값으로 바꾼 저장소
class _StateRepo extends CourseRepository {
  _StateRepo(super.db, this._state);

  final Stream<SemesterState?> _state;

  @override
  String newId() => 'new';

  @override
  Stream<SemesterState?> watchSemesterState() => _state;
}

/// 저장만 되는 가짜 출석부 저장소
class _SaveOnly extends Fake implements RosterRepository {
  @override
  Future<void> saveLeaders(Course c, {Member? chief, Member? treasurer, List<Member> staff = const []}) async {}
}

final _after = DateTime.utc(2026, 12, 10); // 훈련이 다 끝난 뒤
final _middle = DateTime.utc(2026, 10, 14); // 6주차

const _training = SemesterState(semester: 0);
const _vacation = SemesterState(semester: 0, endedSemester: 0);

/// 큰 글자·긴 이름에서도 넘치지 않는지 보는 화면과 글자 크기
const _sizes = [Size(360, 780), Size(780, 360), Size(768, 884)];
const _scales = [0.8, 1.0, 1.3, 2.0];

final _long = fakeCourse().copyWith(name: '아주아주긴이름의제자대학훈련과정2학기반');

/// 출석 10, 지각 1, 결석 1
String _attended() {
  var r = CourseRecord.empty;
  for (var w = 1; w <= 12; w++) {
    r = r.withValue(w, 'attend', 'att', w == 3 ? 'late' : (w == 5 ? 'x' : 'o'));
  }
  return r.toJson();
}

void _view(WidgetTester tester, Size size, double scale) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// 앱 전체 (훈련생 화면)
Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required Stream<SemesterState?> state,
  Stream<Course?>? course,
  Stream<int?>? semester,
  FakeFirestore? db,
  Map<String, Object>? saved,
  Size size = const Size(360, 780),
  double scale = 1,
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({
    'courseId': 'jedae2',
    'name': '홍길동',
    ...saved ?? {'rec.jedae2': _attended()},
  });
  final prefs = await SharedPreferences.getInstance();
  _view(tester, size, scale);
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      semesterStateProvider.overrideWith((ref) => state),
      if (semester != null) semesterProvider.overrideWith((ref) => semester),
      // [db]를 주면 앱이 쓰는 대로: 폰 사본 먼저, 그다음 서버
      if (db != null)
        firestoreProvider.overrideWithValue(db)
      else
        currentCourseProvider.overrideWith((ref) => course ?? Stream.value(fakeCourse())),
      allCoursesProvider.overrideWith((ref) => Stream.value([fakeCourse()])),
      todayProvider.overrideWith(() => _Today(_after)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const CoramDeoApp()));
  settle ? await tester.pumpAndSettle() : await tester.pump();
  return container;
}

/// 양육국 화면 하나
Future<FakeFirestore> _pumpStaff(
  WidgetTester tester,
  Widget home, {
  Map<String, Map<String, dynamic>> docs = const {},
  List<Course>? courses,
  DateTime? today,
  Size size = const Size(400, 1000),
  double scale = 1,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({'name': '박국장'});
  final prefs = await SharedPreferences.getInstance();
  _view(tester, size, scale);
  final db = FakeFirestore(docs);
  final list = courses ?? [fakeCourse()];
  final ClassScores scores = (template: CourseTemplate.standard, changes: const {}, reviews: const {});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        firestoreProvider.overrideWithValue(db),
        adminFirestoreProvider.overrideWithValue(db),
        allCoursesProvider.overrideWith((ref) => Stream.value(list)),
        todayProvider.overrideWith(() => _Today(today ?? _after)),
        homeTabProvider.overrideWith((ref) => HomeTab.staff),
        isManagerProvider.overrideWithValue(true),
        templatesProvider.overrideWith((ref) => Stream.value(const {})),
        classBooksProvider.overrideWith(
          (ref) async => [
            for (final c in list)
              (
                course: c,
                members: [
                  Member(uid: 'a', name: '이순신', record: CourseRecord.fromJson(_attended())),
                  const Member(uid: 'b', name: '정약용', record: CourseRecord.empty),
                ],
                scores: scores,
              ),
          ],
        ),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.of(AppThemeId.fallback),
        home: Scaffold(body: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// [id] 반: 1주 날짜와 주 수를 정해서
Course _course(String id, DateTime first, int weeks) =>
    fakeCourse().copyWith(id: id, name: id, weeks: fillWeeks(first, weeks, const []));

const _config = 'config/app';
const _ended = {
  _config: {'semester': 2, 'endedSemester': 2},
};

Course _sem(int s, {String id = 'jedae2'}) => fakeCourse().copyWith(id: id, semester: s);

void main() {
  group('훈련생 방학 화면', () {
    testWidgets('이번 주·내 기록: 안내와 요약, 지난 출석부는 보기만', (tester) async {
      await _pumpApp(tester, state: Stream.value(_vacation));
      for (final tab in ['이번 주', '내 기록']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(findKr('지금은 방학이에요'), findsOneWidget);
        expect(findKr('새 훈련이 시작되면 반을 골라 주세요.'), findsOneWidget);
        expect(findKr('방금 마친 훈련'), findsOneWidget);
        expect(findKr('22기 2학기 · 제자대학2학기'), findsOneWidget);
        expect(findKr('2026.9.12 ~ 11.28 · 12주'), findsOneWidget);
        final counts = tester.widget<CountRow>(find.byType(CountRow)).counts;
        expect(counts, [('출석', 10), ('지각', 1), ('결석', 1)]);
        expect(find.byType(ThisWeekTab), findsNothing);
        expect(find.byType(RecordTab), findsNothing);
      }
      await tester.tap(find.text('공지'));
      await tester.pumpAndSettle();
      expect(findKr('지금은 방학이에요'), findsNothing);

      await tester.tap(find.text('이번 주'));
      await tester.pumpAndSettle();
      await tester.tap(findKr('지난 출석부 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(PastBooksScreen), findsOneWidget);
      expect(find.widgetWithText(TinyBadge, '방금 마친 훈련'), findsOneWidget);
      expect(findKr('2026.9.12 ~ 11.28 · 12주'), findsOneWidget);
    });

    testWidgets('훈련 중이면 전과 같고, 종료되면 바뀌고, 다시 열리면 돌아와요', (tester) async {
      final state = StreamController<SemesterState?>();
      addTearDown(state.close);
      await _pumpApp(tester, state: state.stream, settle: false);
      // 방학인지 알기 전에는 체크 화면도 방학 화면도 안 보여요
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ThisWeekTab), findsNothing);
      expect(find.byType(VacationView), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      state.add(_vacation);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsOneWidget);
      state.add(_training);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsNothing);
      expect(find.byType(ThisWeekTab), findsOneWidget);
    });

    testWidgets('폰에 남은 훈련 중: 서버 답을 1초까지만 기다려요', (tester) async {
      const cached = SemesterState(semester: 0, fromCache: true);
      // 그사이 끝났으면 체크 화면이 한 번도 안 보여요
      final state = StreamController<SemesterState?>()..add(cached);
      addTearDown(state.close);
      await _pumpApp(tester, state: state.stream, settle: false);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ThisWeekTab), findsNothing);
      }
      state.add(_vacation);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsOneWidget);

      // 인터넷이 없으면(답이 아예 없어도) 1초 뒤 체크 화면
      await tester.pumpWidget(const SizedBox());
      for (final first in [cached, null]) {
        final offline = StreamController<SemesterState?>();
        addTearDown(offline.close);
        if (first != null) offline.add(first);
        await _pumpApp(tester, state: offline.stream, settle: false);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(ThisWeekTab), findsNothing);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(find.byType(ThisWeekTab), findsOneWidget);
        // 한 번 정해진 뒤에는 연결이 끊겨도 기다리는 화면으로 안 돌아가요
        offline.add(_training);
        await tester.pump();
        await tester.pump();
        offline.add(cached);
        await tester.pump();
        await tester.pump();
        expect(find.byType(ThisWeekTab), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('서버 답이 1초보다 늦게 와도 방학 화면으로 바뀌어요', (tester) async {
      final state = StreamController<SemesterState?>()..add(const SemesterState(semester: 0, fromCache: true));
      addTearDown(state.close);
      await _pumpApp(tester, state: state.stream, settle: false);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(ThisWeekTab), findsOneWidget);
      state.add(_vacation);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsOneWidget);
      expect(find.byType(ThisWeekTab), findsNothing);
    });

    testWidgets('폰에 있는 반 사본이 먼저 와도 방학인지 알기 전에는 체크 화면이 안 보여요', (tester) async {
      final state = StreamController<SemesterState?>()..add(const SemesterState(semester: 0, fromCache: true));
      addTearDown(state.close);
      final container = await _pumpApp(
        tester,
        state: state.stream,
        db: FakeFirestore()..server = FakeServer.offline, // 서버 답이 없어요
        saved: {'rec.jedae2': _attended(), 'snap.jedae2': jsonEncode(fakeCourse().toMap())},
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(currentCourseProvider).valueOrNull?.id, 'jedae2');
      expect(find.byType(ThisWeekTab), findsNothing);
      state.add(_vacation);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsOneWidget);
      expect(findKr('방금 마친 훈련'), findsOneWidget);
    });

    testWidgets('반 바꾸기 안내: 방학에는 출석부에서 이름이 빠진다고 하지 않아요', (tester) async {
      for (final (state, leaves) in [(_training, true), (_vacation, false)]) {
        await _pumpApp(tester, state: Stream.value(state));
        await tester.tap(find.byTooltip('설정'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(LucideIcons.arrowLeftRight));
        await tester.pumpAndSettle();
        expect(find.textContaining('출석부에서 이름이 빠져요'), leaves ? findsOneWidget : findsNothing);
        expect(find.textContaining('기록은 반마다 따로 남아 있어요'), leaves ? findsNothing : findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('기록은 그대로: 훈련 → 방학 → 다시 열기, 체크한 직후 방학, 방학 → 새 학기', (tester) async {
      final state = StreamController<SemesterState?>()..add(_training);
      final course = StreamController<Course?>()..add(fakeCourse());
      final semester = StreamController<int?>()..add(0);
      addTearDown(state.close);
      addTearDown(course.close);
      addTearDown(semester.close);
      final container = await _pumpApp(
        tester,
        state: state.stream,
        course: course.stream,
        semester: semester.stream,
        size: const Size(400, 4000),
        saved: {
          'rec.jedae2': CourseRecord.empty.withValue(1, 'attend', 'att', 'o').toJson(),
          'fix.jedae2': '{"2":{"attend":{"att":{"v":"late","by":"김국원","at":1,"old":"x"}}}}',
          'snap.jedae2': '{"name":"제자대학2학기"}',
          'rec.old': CourseRecord.empty.withValue(3, 'qt', 'main', 7).toJson(),
        },
      );
      final prefs = container.read(sharedPreferencesProvider);
      Map<String, Object?> kept() => {
        for (final k in prefs.getKeys())
          if (RegExp(r'^(rec|fix|snap)').hasMatch(k)) k: prefs.get(k),
      };

      // 체크하자마자 방학이 돼도 남아요
      final before = kept();
      expect(before.length, 4);
      expect(container.read(localStoreProvider).fixes('jedae2').isEmpty, isFalse); // 앱이 읽는 바로 그 칸
      await tester.tap(find.bySemanticsLabel('11/22(일)').first);
      state.add(_vacation);
      await tester.pumpAndSettle();
      expect(find.byType(VacationView), findsOneWidget);
      final checked = kept();
      expect(checked['rec.jedae2'], isNot(before['rec.jedae2']));
      expect({...checked}..remove('rec.jedae2'), {...before}..remove('rec.jedae2'));
      expect(CourseRecord.fromJson('${checked['rec.jedae2']}').value(1, 'attend', 'att'), 'o');

      state.add(_training);
      await tester.pumpAndSettle();
      expect(find.byType(ThisWeekTab), findsOneWidget);
      expect(kept(), checked);

      state.add(_vacation);
      await tester.pumpAndSettle();
      // 새 학기: 앱이 스스로 고른 반만 풀어요
      expect(prefs.getString('courseId'), 'jedae2');
      state.add(const SemesterState(semester: 1));
      semester.add(1);
      await tester.pumpAndSettle();
      expect(find.byType(HomeShell), findsNothing);
      expect(prefs.getString('courseId'), isNull);
      expect(kept(), checked);
      expect(container.read(pastBooksProvider), isNotEmpty);
    });

    testWidgets('학기를 모르거나 못 읽으면 전처럼 체크 화면', (tester) async {
      await _pumpApp(tester, state: Stream.value(null));
      expect(find.byType(ThisWeekTab), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _pumpApp(tester, state: Stream.error('읽기 실패'));
      expect(find.byType(ThisWeekTab), findsOneWidget);
    });

    testWidgets('기록 없음, 불러오는 중, 반 정보 실패', (tester) async {
      await _pumpApp(tester, state: Stream.value(_vacation), saved: const {});
      expect(findKr('체크한 기록이 없어요.'), findsOneWidget);
      expect(find.byType(CountRow), findsNothing);

      await tester.pumpWidget(const SizedBox());
      final waiting = StreamController<Course?>();
      addTearDown(waiting.close);
      await _pumpApp(tester, state: Stream.value(_vacation), course: waiting.stream);
      expect(findKr('불러오는 중이에요'), findsOneWidget);
      expect(findKr('지난 출석부 보기'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pumpApp(tester, state: Stream.value(_vacation), course: Stream.error('읽기 실패'));
      expect(findKr('지금은 방학이에요'), findsOneWidget);
      expect(findKr('방금 마친 훈련'), findsNothing);
      expect(findKr('지난 출석부 보기'), findsOneWidget);
    });

    testWidgets('인터넷 없음: 3초 넘게 이어질 때만 알려요', (tester) async {
      const cached = SemesterState(semester: 0, endedSemester: 0, fromCache: true);
      await _pumpApp(tester, state: Stream.value(cached));
      expect(findKr('인터넷 연결이 없어요.'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(findKr('인터넷 연결이 없어요.'), findsOneWidget);
      expect(findKr('지금은 방학이에요'), findsOneWidget);
    });
  });

  group('양육국 탭', () {
    testWidgets('훈련 중 제목: 이번 주 훈련 현황, 고르면 N주차 훈련 현황', (tester) async {
      await _pumpStaff(tester, const StaffTab(), today: _middle);
      expect(findKr('이번 주 훈련 현황'), findsOneWidget);
      expect(findKr('지금은 방학이에요'), findsNothing);
      await tester.tap(find.byTooltip('지난 주'));
      await tester.pumpAndSettle();
      expect(findKr('5주차 훈련 현황'), findsOneWidget);
      await tester.tap(findKr('이번 주로'));
      await tester.pumpAndSettle();
      expect(findKr('이번 주 훈련 현황'), findsOneWidget);
    });

    testWidgets('방학: 마지막 주로 열리고, 짧은 반은 자기 마지막 주, 카드를 누르면 반과 학기', (tester) async {
      await _pumpStaff(
        tester,
        const StaffTab(),
        docs: _ended,
        courses: [_course('긴반', DateTime.utc(2026, 9, 12), 12), _course('짧은반', DateTime.utc(2026, 9, 12), 8)],
      );
      expect(findKr('지금은 방학이에요'), findsOneWidget);
      expect(findKr('12주차 훈련 현황'), findsOneWidget);
      List<int> weeks() => [for (final c in tester.widgetList<ClassCard>(find.byType(ClassCard))) c.week];
      expect(weeks(), [12, 8]);
      IconButton next() => tester.widget(find.ancestor(of: find.byTooltip('다음 주'), matching: find.byType(IconButton)));
      expect(next().onPressed, isNull);
      await tester.tap(find.byTooltip('지난 주'));
      await tester.pumpAndSettle();
      expect(findKr('11주차 훈련 현황'), findsOneWidget);
      expect(weeks(), [11, 8]);
      expect(findKr('이번 주로'), findsNothing);
      expect(find.text('반 현황'), findsOneWidget);
      expect(find.text('관리'), findsOneWidget);
      await tester.tap(findKr('지금은 방학이에요'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminScreen), findsOneWidget);
    });

    // 1주 = 9/12(토). 6주차 = 10/17, 7주차 = 10/24, 3주차(9/26)는 휴강
    for (final (label, endedAt, week) in [
      ('훈련 다음 날(일) 종료 → 6주차', DateTime.utc(2026, 10, 18, 3), 6),
      ('훈련날 종료 → 그 주', DateTime.utc(2026, 10, 17, 11), 6),
      ('훈련 전날 종료 → 지난주', DateTime.utc(2026, 10, 16, 3), 5),
      ('한국은 이미 훈련날(UTC로는 전날) → 그 주', DateTime.utc(2026, 10, 16, 16), 6),
      ('휴강 주에 종료 → 그 앞에 훈련한 주', DateTime.utc(2026, 9, 27, 3), 2),
      ('첫 훈련 전에 종료 → 1주차', DateTime.utc(2026, 9, 1, 3), 1),
      ('끝낸 때를 아직 모름 → 오늘(12/10)까지', null, 12),
    ]) {
      testWidgets('일찍 끝낸 방학: $label', (tester) async {
        await _pumpStaff(
          tester,
          const StaffTab(),
          docs: {
            _config: {
              'semester': 0,
              'endedSemester': 0,
              'endedAt': endedAt == null ? null : Timestamp.fromDate(endedAt),
            },
          },
        );
        expect(findKr('$week주차 훈련 현황'), findsOneWidget);
        expect(tester.widget<ClassCard>(find.byType(ClassCard)).week, week);
      });
    }

    testWidgets('등록 알림 카드: 훈련 중에만', (tester) async {
      Widget roster(bool manage) => Scaffold(
        body: RosterView(
          course: fakeCourse(),
          members: const AsyncData([Member(uid: 'b', name: '정약용', record: CourseRecord.empty)]),
          manage: manage,
        ),
      );
      for (final manage in [true, false]) {
        await _pumpStaff(tester, roster(manage), today: _middle);
        expect(find.textContaining('출석을 아직 안 적은 사람'), findsOneWidget, reason: '$manage');
        await tester.pumpWidget(const SizedBox());
        await _pumpStaff(tester, roster(manage), docs: _ended, today: _middle);
        expect(find.textContaining('출석을 아직 안 적은 사람'), findsNothing, reason: '$manage');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('반과 학기', () {
    Future<void> tapDialog(WidgetTester tester, String text) async {
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: findKr(text)));
      await tester.pumpAndSettle();
    }

    Future<void> openEnd(WidgetTester tester) async {
      await tester.tap(findKr('훈련 종료하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('카드: 훈련 중·방학, 다음 학기 준비 여부', (tester) async {
      Future<void> expectCard(SemesterState s, bool next, String badge, String text, List<String> buttons) async {
        await _pumpStaff(
          tester,
          const AdminScreen(),
          docs: {
            _config: {'semester': s.semester, 'endedSemester': ?s.endedSemester},
          },
          courses: [
            _sem(s.semester),
            if (next) _sem(s.semester + 1, id: 'next'),
          ],
        );
        expect(find.widgetWithText(TinyBadge, badge), findsOneWidget);
        expect(findKr(text), findsOneWidget);
        for (final b in ['다음 학기 준비하기', '새 학기 시작하기', '훈련 종료하기', '훈련 다시 열기']) {
          expect(findKr(b), buttons.contains(b) ? findsOneWidget : findsNothing, reason: b);
        }
        await tester.pumpWidget(const SizedBox());
      }

      const running = SemesterState(semester: 2), ended = SemesterState(semester: 2, endedSemester: 2);
      await expectCard(running, false, '훈련 중', '지금은 2번째 학기예요.', ['다음 학기 준비하기', '훈련 종료하기']);
      await expectCard(running, true, '훈련 중', '다음 학기 반이 준비됐어요.', ['새 학기 시작하기', '훈련 종료하기']);
      await expectCard(ended, false, '방학', '다음 학기 반을 준비해 주세요.', ['다음 학기 준비하기', '훈련 다시 열기']);
      await expectCard(ended, true, '방학', '다음 학기 반이 준비됐어요.', ['새 학기 시작하기', '훈련 다시 열기']);
    });

    testWidgets('종료(문서가 없던 서버) → 실행 취소', (tester) async {
      final db = await _pumpStaff(tester, const AdminScreen());
      expect(findKr('아직 학기를 넘긴 적이 없어요.'), findsOneWidget);
      await openEnd(tester);
      expect(findKr('훈련을 종료할까요?'), findsOneWidget);
      expect(findKr('모든 반(1개)이 한꺼번에 끝나요.'), findsOneWidget);
      expect(find.textContaining('남은'), findsNothing); // 날짜가 다 지났어요
      expect(findKr('반장·총무 권한도 함께 끝나요.\n새 학기 전까지 다시 열 수 있어요.'), findsOneWidget);
      await tapDialog(tester, '취소');
      expect(db.docs, isEmpty);

      await openEnd(tester);
      await tapDialog(tester, '종료하기');
      expect(db.docs[_config]!['endedSemester'], 0);
      expect(findKr('훈련을 종료했어요.'), findsOneWidget);
      expect(find.widgetWithText(TinyBadge, '방학'), findsOneWidget);
      await tester.tap(find.text('실행 취소'));
      await tester.pumpAndSettle();
      expect(db.docs[_config], {'semester': 0});
      expect(findKr('훈련을 다시 열었어요.'), findsOneWidget);
      expect(find.widgetWithText(TinyBadge, '훈련 중'), findsOneWidget);
    });

    testWidgets('종료 창: 날짜가 남은 반 수 (오늘 하는 훈련은 남은 것이 아니에요)', (tester) async {
      await _pumpStaff(
        tester,
        const AdminScreen(),
        today: _middle,
        courses: [
          _course('a', DateTime.utc(2026, 9, 12), 12),
          _course('b', DateTime.utc(2026, 9, 12), 8),
          _course('c', DateTime.utc(2026, 9, 9), 6), // 마지막 훈련이 오늘
        ],
      );
      await openEnd(tester);
      expect(findKr('모든 반(3개)이 한꺼번에 끝나요.'), findsOneWidget);
      expect(findKr('아직 훈련이 남은 반이 2개 있어요.'), findsOneWidget);
    });

    testWidgets('실행 취소: 화면을 나간 뒤에도 되고, 안 누르면 8초 뒤 사라져요', (tester) async {
      final db = await _pumpStaff(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AdminScreen())),
            child: const Text('열기'),
          ),
        ),
        docs: {
          _config: {'semester': 2},
        },
        courses: [_sem(2)],
      );
      Future<void> endThenLeave() async {
        await tester.tap(find.text('열기'));
        await tester.pumpAndSettle();
        await openEnd(tester);
        await tapDialog(tester, '종료하기');
        Navigator.of(tester.element(find.byType(AdminScreen))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(AdminScreen), findsNothing);
      }

      await endThenLeave();
      await tester.tap(find.text('실행 취소'));
      await tester.pumpAndSettle();
      expect(db.docs[_config], {'semester': 2});
      expect(findKr('훈련을 다시 열었어요.'), findsOneWidget);
      await endThenLeave();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('실행 취소'), findsNothing);
      expect(db.docs[_config]!['endedSemester'], 2);
    });

    testWidgets('다시 열기: 확인 창과 알림', (tester) async {
      final db = await _pumpStaff(tester, const AdminScreen(), docs: _ended, courses: [_sem(2)]);
      await tester.tap(findKr('훈련 다시 열기'));
      await tester.pumpAndSettle();
      expect(findKr('훈련을 다시 열까요?'), findsOneWidget);
      expect(findKr('모든 반이 다시 열려요.\n반장·총무 권한도 돌아와요.'), findsOneWidget);
      await tapDialog(tester, '다시 열기');
      expect(findKr('훈련을 다시 열었어요.'), findsOneWidget);
      expect(db.docs[_config], {'semester': 2});
    });

    testWidgets('인터넷 없음: 카드는 바로 바뀌고, 연결되면 된다고 알려요', (tester) async {
      final db = await _pumpStaff(
        tester,
        const AdminScreen(),
        docs: {
          _config: {'semester': 2},
        },
        courses: [_sem(2)],
      );
      db.server = FakeServer.offline;
      await openEnd(tester);
      await tapDialog(tester, '종료하기');
      expect(find.widgetWithText(TinyBadge, '방학'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(findKr('연결되면 종료돼요.'), findsOneWidget);
      await tester.tap(find.text('실행 취소'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TinyBadge, '훈련 중'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(findKr('연결되면 다시 열려요.'), findsOneWidget);
    });

    testWidgets('인터넷 없이 새 학기를 시작하면 지난 학기 카드와 종료 단추가 안 남아요', (tester) async {
      final db = await _pumpStaff(
        tester,
        const AdminScreen(),
        docs: {
          _config: {'semester': 2},
        },
        courses: [
          _sem(2),
          _sem(3, id: 'next'),
        ],
        // 훈련생 쪽은 서버에 올라가기 전이라 아직 2학기예요
        overrides: [
          semesterStateProvider.overrideWith((ref) => Stream.value(const SemesterState(semester: 2))),
          semesterProvider.overrideWith((ref) => Stream.value(2)),
        ],
      );
      expect(findKr('훈련 종료하기'), findsOneWidget);
      db.server = FakeServer.offline;
      await tester.tap(findKr('새 학기 시작하기'));
      await tester.pumpAndSettle();
      await tapDialog(tester, '시작하기');
      expect(findKr('훈련 종료하기'), findsNothing);
      expect(findKr('새 학기 시작하기'), findsNothing);
      expect(find.textContaining('학기 정보를 확인하는 중이에요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 목록은 아는 학기로 그대로 나눠요
      expect(find.text('지금 학기'), findsOneWidget);
      expect(find.textContaining('다음 학기 (준비 중'), findsOneWidget);
      expect(findKrContaining('지금 학기 반이 없어요'), findsNothing);

      // 학기 번호가 틀릴 수 있는 반 추가와 복사는 막아요
      await tester.tap(find.text('반 추가'));
      await tester.pumpAndSettle();
      expect(find.text('인터넷이 연결되면 할 수 있어요.'), findsOneWidget);
      expect(find.byType(CourseEditorScreen), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('인터넷이 연결되면 할 수 있어요.'), findsNothing);
      await tester.tap(find.byTooltip('더 보기').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('다음 기수로 복사'));
      await tester.pumpAndSettle();
      expect(find.text('인터넷이 연결되면 할 수 있어요.'), findsOneWidget);
      expect(find.byType(CourseEditorScreen), findsNothing);
    });

    testWidgets('학기를 아무 데서도 모르면 반 목록을 나누지 않아요', (tester) async {
      await _pumpStaff(
        tester,
        const AdminScreen(),
        courses: [
          _sem(2),
          _sem(3, id: 'next'),
        ],
        overrides: [
          adminCourseRepositoryProvider.overrideWith(
            (ref) => _StateRepo(ref.watch(firestoreProvider), Stream.value(null)),
          ),
          semesterStateProvider.overrideWith((ref) => Stream.value(null)),
          semesterProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      expect(find.byTooltip('더 보기'), findsNWidgets(2));
      expect(find.text('지금 학기'), findsNothing);
      expect(find.textContaining('다음 학기 (준비 중'), findsNothing);
      expect(findKrContaining('지금 학기 반이 없어요'), findsNothing);
    });

    for (final (label, admin) in [
      ('받는 중', () => StreamController<SemesterState?>().stream),
      ('오류', () => Stream<SemesterState?>.error('읽기 실패')),
      ('인터넷 없음(폰에 남은 값)', () => Stream<SemesterState?>.value(const SemesterState(semester: 2, fromCache: true))),
    ]) {
      testWidgets('반 추가와 복사는 전처럼 돼요: 양육국 쪽 $label', (tester) async {
        await _pumpStaff(
          tester,
          const AdminScreen(),
          courses: [_sem(2)],
          overrides: [
            adminCourseRepositoryProvider.overrideWith((ref) => _StateRepo(ref.watch(firestoreProvider), admin())),
            semesterStateProvider.overrideWith((ref) => Stream.value(const SemesterState(semester: 2))),
            semesterProvider.overrideWith((ref) => Stream.value(2)),
          ],
        );
        int opened() => tester.widget<CourseEditorScreen>(find.byType(CourseEditorScreen)).initial.semester;
        await tester.tap(find.text('반 추가'));
        await tester.pumpAndSettle();
        expect(opened(), 2);
        Navigator.of(tester.element(find.byType(CourseEditorScreen))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('더 보기'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('다음 기수로 복사'));
        await tester.pumpAndSettle();
        expect(opened(), 3);
      });
    }

    testWidgets('양육국 쪽 학기를 못 읽으면 훈련생 쪽 값을 빌려요', (tester) async {
      await _pumpStaff(
        tester,
        const AdminScreen(),
        overrides: [
          adminCourseRepositoryProvider.overrideWith((ref) => throw StateError('읽기 실패')),
          semesterStateProvider.overrideWith((ref) => Stream.value(_vacation)),
        ],
      );
      expect(findKr('훈련 다시 열기'), findsOneWidget);
    });

    testWidgets('반장·총무 정하기: 훈련 중일 때만 출석부 탭이 생긴다고 말해요', (tester) async {
      for (final (docs, training) in [
        (const <String, Map<String, dynamic>>{}, true), // 0학기 훈련 중
        (
          const {
            _config: {'semester': 0, 'endedSemester': 0},
          },
          false,
        ), // 방학
        (
          const {
            _config: {'semester': 1},
          },
          false,
        ), // 지난 학기 반
      ]) {
        await _pumpStaff(
          tester,
          SingleChildScrollView(child: LeadersForm(course: fakeCourse())),
          docs: docs,
          overrides: [
            adminClassMembersProvider.overrideWith(
              (ref, _) => Stream.value(const [Member(uid: 'a', name: '이순신', record: CourseRecord.empty)]),
            ),
            adminRosterRepositoryProvider.overrideWithValue(_SaveOnly()),
          ],
        );
        expect(find.textContaining('출석부 탭이 생겨요'), training ? findsOneWidget : findsNothing);
        expect(find.textContaining('훈련 중에만 출석부를 볼 수 있어요'), training ? findsNothing : findsOneWidget);
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        expect(find.text(training ? '저장했어요. 그 사람이 앱을 열면 출석부 탭이 생겨요.' : '저장했어요.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('실패: 종료·다시 열기', (tester) async {
      for (final (docs, button, ok, title) in [
        (const <String, Map<String, dynamic>>{}, '훈련 종료하기', '종료하기', '종료하지 못했어요'),
        (_ended, '훈련 다시 열기', '다시 열기', '다시 열지 못했어요'),
      ]) {
        final db = await _pumpStaff(tester, const AdminScreen(), docs: docs, courses: [_sem(docs.isEmpty ? 0 : 2)]);
        db.server = FakeServer.denied;
        await tester.tap(findKr(button));
        await tester.pumpAndSettle();
        await tapDialog(tester, ok);
        expect(findKr(title), findsOneWidget);
        expect(findKr('양육국 로그인을 확인하고 다시 해 주세요.'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('넘침 없음', () {
    for (final size in _sizes) {
      for (final scale in _scales) {
        final name = '${size.width.toInt()}x${size.height.toInt()} 글자 $scale배';
        testWidgets('방학 화면, 지난 출석부 $name', (tester) async {
          for (final saved in [null, const <String, Object>{}]) {
            await _pumpApp(
              tester,
              state: Stream.value(const SemesterState(semester: 0, endedSemester: 0, fromCache: true)),
              course: Stream.value(_long),
              saved: saved,
              size: size,
              scale: scale,
            );
            await tester.pump(const Duration(seconds: 4)); // 인터넷 없음 줄까지
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.ensureVisible(findKr('지난 출석부 보기'));
            await tester.pumpAndSettle();
            await tester.tap(findKr('지난 출석부 보기'));
            await tester.pumpAndSettle();
            expect(find.byType(PastBooksScreen), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          }
        });

        testWidgets('같은 이름 안내: 방학 반 현황과 출석부 $name', (tester) async {
          final twin = Member(
            uid: _long.chiefUid,
            name: '홍길동',
            record: CourseRecord.empty,
          ).withOlder([const Member(uid: 'old', name: '홍길동', record: CourseRecord.empty)]);
          final ClassScores scores = (template: CourseTemplate.standard, changes: const {}, reviews: const {});
          await _pumpStaff(
            tester,
            const StaffTab(),
            docs: _ended,
            courses: [_long],
            size: size,
            scale: scale,
            overrides: [
              classBooksProvider.overrideWith(
                (ref) async => [
                  (course: _long, members: [twin], scores: scores),
                ],
              ),
            ],
          );
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            findKrContaining('같은 이름이 둘 이상이에요'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await _pumpStaff(
            tester,
            Scaffold(
              body: RosterView(course: _long, members: AsyncData([twin]), manage: true, scores: AsyncData(scores)),
            ),
            docs: _ended,
            courses: [_long],
            size: size,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          expect(find.textContaining('같은 이름 2명', skipOffstage: false), findsOneWidget);
        });

        testWidgets('양육국 탭, 반과 학기, 종료 창과 알림 $name', (tester) async {
          for (final docs in [const <String, Map<String, dynamic>>{}, _ended]) {
            await _pumpStaff(tester, const StaffTab(), docs: docs, courses: [_long], size: size, scale: scale);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          }
          await _pumpStaff(tester, const AdminScreen(), courses: [_long], today: _middle, size: size, scale: scale);
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(findKr('훈련 종료하기'));
          await tester.pumpAndSettle();
          await tester.tap(findKr('훈련 종료하기'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(findKr('아직 훈련이 남은 반이 1개 있어요.'), findsOneWidget);
          await tester.tap(findKr('종료하기'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(findKr('훈련을 종료했어요.'), findsOneWidget);
          expect(find.text('실행 취소'), findsOneWidget);
        });
      }
    }
  });
}
