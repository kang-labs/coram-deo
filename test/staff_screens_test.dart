import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/app/widgets.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/feedback/logic/feedback_providers.dart';
import 'package:coram_deo/features/feedback/ui/feedback_screens.dart';
import 'package:coram_deo/features/home/logic/home_providers.dart';
import 'package:coram_deo/features/newcomer/data/roll_repository.dart';
import 'package:coram_deo/features/newcomer/logic/roll_providers.dart';
import 'package:coram_deo/features/notice/data/notice_repository.dart';
import 'package:coram_deo/features/notice/logic/notice_providers.dart';
import 'package:coram_deo/features/notice/ui/notice_screens.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/data/fixes.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/ui/roster_view.dart';
import 'package:coram_deo/features/score/data/score_repository.dart';
import 'package:coram_deo/features/score/ui/template_screens.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/staff/ui/staff_tab.dart';
import 'package:coram_deo/features/week/logic/week_providers.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/kr_finders.dart';

class _FixedToday extends TodayController {
  @override
  DateTime build() => DateTime.utc(2026, 10, 14); // 6주차
}

/// 저장한 것만 모아 두는 가짜 저장소
class _FakeScores implements ScoreRepository {
  final changes = <(String, int, ScoreChange?)>[];
  final templates = <(String, CourseTemplate)>[];

  @override
  Future<void> saveChange(String cid, String uid, int week, ScoreChange? c) async => changes.add((uid, week, c));

  @override
  Future<void> saveTemplate(String id, CourseTemplate t, String by) async => templates.add((id, t));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final _members = [
  Member(
    uid: 'a',
    name: '이순신',
    record: CourseRecord.empty.withValue(6, 'attend', 'att', 'x'),
    fixes: const Fixes({(6, 'attend', 'att'): (value: 'late', by: '김국원', at: 1, old: 'x')}),
  ),
  const Member(uid: 'b', name: '정약용', record: CourseRecord.empty),
];

final ClassScores _scores = (template: CourseTemplate.standard, changes: const {}, reviews: const {});

Future<_FakeScores> _pump(
  WidgetTester tester,
  Widget home, {
  double width = 400,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({'name': '박국장'});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = _FakeScores();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        todayProvider.overrideWith(_FixedToday.new),
        scoreRepositoryProvider.overrideWithValue(fake),
        templatesProvider.overrideWith((ref) => Stream.value(const {})),
        visibleCoursesProvider.overrideWithValue(AsyncData([fakeCourse()])),
        allCoursesProvider.overrideWith((ref) => Stream.value([fakeCourse()])),
        classBooksProvider.overrideWith((ref) async => [(course: fakeCourse(), members: _members, scores: _scores)]),
        isManagerProvider.overrideWithValue(true),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.of(AppThemeId.fallback),
        home: Material(child: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Widget _roster({bool manage = true}) => Scaffold(
  body: RosterView(course: fakeCourse(), members: AsyncData(_members), manage: manage, scores: AsyncData(_scores)),
);

void main() {
  for (final width in [400.0, 320.0]) {
    testWidgets('양육국 탭 ${width.toInt()}dp: 반 현황(출석·미입력·검토)과 관리 메뉴', (tester) async {
      await _pump(
        tester,
        const StaffTab(),
        width: width,
        overrides: [homeTabProvider.overrideWith((ref) => HomeTab.staff)],
      );
      expect(tester.takeException(), isNull);
      expect(findKr('제자대학2학기'), findsOneWidget);
      expect(find.text('검토 전'), findsOneWidget);
      expect(find.textContaining('미입력'), findsOneWidget);
      await tester.tap(find.text('관리'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(findKr('반과 학기'), findsOneWidget);
      expect(findKr('과정 틀'), findsOneWidget);
      // 국원에게는 등록과 받은 피드백이 안 보여요
      expect(findKr('양육국 등록'), findsNothing);
      expect(findKr('받은 피드백'), findsNothing);
    });
  }

  testWidgets('양육국 탭: 확인 명단이 없으면 새로 들어온 사람 카드가 없음, 있으면 보임', (tester) async {
    final course = fakeCourse();
    for (final on in [false, true]) {
      final db = FakeFirebaseFirestore();
      await RosterRepository(db).upload(course.id, 'new', '박하늘', CourseRecord.empty);
      if (on) {
        await db.doc('roll/ok').set({
          'uids': {'x': 1},
        });
      }
      await _pump(
        tester,
        StaffTab(key: UniqueKey()),
        overrides: [
          homeTabProvider.overrideWith((ref) => HomeTab.staff),
          rollProvider.overrideWith((ref) => RollRepository(db).watch()),
          semesterProvider.overrideWith((ref) => Stream.value(null)),
          classDataProvider.overrideWith(
            (ref, cid) async => (
              docs: await RosterRepository(db).fetchDocs(cid),
              changes: const <String, Map<int, ScoreChange>>{},
              reviews: const <int, Review>{},
            ),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(findKrContaining('새로 들어온 사람'), on ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    }
  });

  testWidgets('같은 이름이 둘이면 출석부 이름 아래와 반 카드에 알림 (반장·총무에게는 안 보임)', (tester) async {
    final twins = [
      _members.first,
      _members.last.withOlder([_members.last]),
    ];
    RosterView view(bool manage) =>
        RosterView(course: fakeCourse(), members: AsyncData(twins), manage: manage, scores: AsyncData(_scores));
    await _pump(tester, Scaffold(body: view(true)), width: 320);
    expect(tester.takeException(), isNull);
    expect(find.text('같은 이름 2명'), findsOneWidget);
    await _pump(tester, Scaffold(body: view(false)), width: 320);
    expect(find.text('같은 이름 2명'), findsNothing);
    await _pump(
      tester,
      ClassCard(
        book: (course: fakeCourse(), members: twins, scores: _scores),
        week: 6,
        today: DateTime.utc(2026, 10, 14),
        onTap: () {},
      ),
      width: 320,
    );
    expect(tester.takeException(), isNull);
    expect(findKrContaining('같은 이름이 둘 이상이에요 (1명)'), findsOneWidget);
  });

  test('반 현황: 출석부를 보고 돌아오면 그 반만 새로 읽음', () async {
    final reads = <String>[];
    final c = ProviderContainer(
      overrides: [
        allCoursesProvider.overrideWith(
          (ref) => Stream.value([
            for (final id in ['a', 'b']) fakeCourse().copyWith(id: id),
          ]),
        ),
        semesterProvider.overrideWith((ref) => Stream.value(0)),
        templatesProvider.overrideWith((ref) => Stream.value(const {})),
        classDataProvider.overrideWith((ref, cid) async {
          reads.add(cid);
          return (docs: _members, changes: const <String, Map<int, ScoreChange>>{}, reviews: const <int, Review>{});
        }),
      ],
    );
    addTearDown(c.dispose);
    c.listen(classBooksProvider, (_, _) {});
    await c.read(classBooksProvider.future);
    expect(reads, ['a', 'b']);
    c.invalidate(classDataProvider('a'));
    expect(await c.read(classBooksProvider.future), hasLength(2));
    expect(reads, ['a', 'b', 'a']);
  });

  testWidgets('출석부: 총점을 누르면 지금 점수로 열리고, 숫자를 바꿔 저장', (tester) async {
    final fake = await _pump(tester, _roster(), width: 1200);
    expect(find.text('총점'), findsOneWidget);
    expect(find.text('누적'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('양육국이 고친 칸')), findsOneWidget);
    // 결석을 지각으로 고쳤으니 -3
    await tester.tap(find.bySemanticsLabel('이순신 총점 −3'));
    await tester.pumpAndSettle();
    expect(find.text('이순신 님 6주차 총점'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '3');
    await tester.tap(find.byTooltip('1점 더 빼기'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '4');
    await tester.enterText(find.byType(TextField), '99'); // 한 주 최대보다 크면 안 들어가요
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '4');
    await tester.enterText(find.byType(TextField), '10');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    final (uid, week, change) = fake.changes.single;
    expect((uid, week, change!.score, change.by), ('a', 6, -10, '박국장'));
  });

  testWidgets('우리 반(반장·총무): 점수와 고치기 없이, 출석을 안 적은 사람 안내', (tester) async {
    await _pump(tester, _roster(manage: false));
    expect(tester.takeException(), isNull);
    expect(find.text('총점'), findsNothing);
    expect(find.text('6주차 출석을 아직 안 적은 사람'), findsOneWidget);
    // 알림 서버를 정했으니 단추가 켜져 있고, 누르면 바로 보내지 않고 먼저 물어봐요
    expect(find.text('폰 알림을 아직 준비하는 중이에요.'), findsNothing);
    final remind = find.widgetWithText(OutlinedButton, '1명에게 등록 알림 보내기');
    expect(tester.widget<OutlinedButton>(remind).onPressed, isNotNull);
    await tester.ensureVisible(remind);
    await tester.pumpAndSettle();
    await tester.tap(remind);
    await tester.pumpAndSettle();
    expect(find.text('등록 알림을 보낼까요?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('과정 틀 320dp: 숫자를 눌러 바꾸고 저장', (tester) async {
    final fake = await _pump(
      tester,
      TemplateScreen(id: 'yangyuk', label: '양육훈련', used: 2, initial: CourseTemplate.standard),
      width: 320,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('지금 2개 반이 써요'), findsOneWidget);
    expect(find.text('주 5회'), findsWidgets);
    await tester.tap(find.bySemanticsLabel(RegExp('지각 −3')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.text('저장').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    final (id, t) = fake.templates.single;
    expect(id, 'yangyuk');
    expect(t.items.firstWhere((i) => i.id == 'attend').parts.first.minus, {'x': 10, 'late': 2});
  });

  testWidgets('공지가 없으면 제목 한 줄만', (tester) async {
    await _pump(
      tester,
      const NoticesTab(),
      width: 320,
      overrides: [
        homeTabProvider.overrideWith((ref) => HomeTab.notice),
        noticesProvider.overrideWithValue(const AsyncData([])),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('공지가 없어요'), findsOneWidget);
    expect(find.descendant(of: find.byType(EmptyState), matching: find.byType(Text)), findsOneWidget);
  });

  testWidgets('공지: 목록에서 누르면 가운데 팝업, 공지 취소는 양육국장과 관리자만', (tester) async {
    final notice = Notice(
      id: 'n',
      title: '이번 주 교재',
      body: '교재를 꼭\n가져오세요',
      courseIds: const [],
      by: '박국장',
      at: DateTime(2026, 10, 13),
    );
    for (final director in [true, false]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        const NoticesTab(),
        width: 320,
        overrides: [
          homeTabProvider.overrideWith((ref) => HomeTab.notice),
          // 국원도 양육국이지만 공지 취소는 안 보여요
          isManagerProvider.overrideWithValue(true),
          isDirectorProvider.overrideWithValue(director),
          noticesProvider.overrideWithValue(AsyncData([notice])),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('새 공지'), findsOneWidget);
      await tester.tap(find.text('이번 주 교재'));
      await tester.pumpAndSettle();
      expect(find.text('양육국 공지'), findsOneWidget);
      expect(find.text('공지 취소'), director ? findsOneWidget : findsNothing);
      if (director) {
        // 한 번 더 묻고, 그대로 두기를 누르면 남아 있어요
        await tester.tap(find.text('공지 취소'));
        await tester.pumpAndSettle();
        expect(find.text('공지를 취소할까요?'), findsOneWidget);
        expect(find.text('취소'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('그대로 두기'));
        await tester.pumpAndSettle();
        expect(find.text('이번 주 교재'), findsOneWidget);
        continue;
      }
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.text('양육국 공지'), findsNothing);
    }
  });

  testWidgets('받은 피드백: 이름과 반, 새 피드백 표시, 비었을 때 안내', (tester) async {
    await _pump(
      tester,
      const FeedbackListScreen(),
      overrides: [
        feedbackListProvider.overrideWith(
          (ref) =>
              Stream.value([(id: 'f', text: '글자를 키워 주세요', name: '정약용', course: '양육A반', at: DateTime(2026, 10, 13))]),
        ),
      ],
    );
    expect(find.text('글자를 키워 주세요'), findsOneWidget);
    expect(find.text('양육A반, 10월 13일'), findsOneWidget);
    expect(find.text('새 피드백'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      const FeedbackListScreen(),
      overrides: [feedbackListProvider.overrideWith((ref) => Stream.value(const []))],
    );
    expect(find.text('아직 받은 피드백이 없어요'), findsOneWidget);
  });
}
