// '해당 없는 항목' 화면: 현황 카드, 고르는 창, 훈련생 칸, 고치기 창
import 'dart:async';

import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/app/widgets.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_defaults.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/home/logic/home_providers.dart';
import 'package:coram_deo/features/newcomer/logic/newcomer_providers.dart';
import 'package:coram_deo/features/not_applicable/data/na_repository.dart';
import 'package:coram_deo/features/not_applicable/logic/na_providers.dart';
import 'package:coram_deo/features/not_applicable/ui/na_card.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/data/fixes.dart';
import 'package:coram_deo/features/record/data/local_store.dart';
import 'package:coram_deo/features/record/ui/mark_glyph.dart';
import 'package:coram_deo/features/record/ui/part_inputs.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/roster/ui/roster_view.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/staff/ui/staff_tab.dart';
import 'package:coram_deo/features/table/ui/big_value.dart';
import 'package:coram_deo/features/table/ui/record_grid.dart';
import 'package:coram_deo/features/week/logic/week_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_server.dart';
import 'helpers/kr_finders.dart';

class _Today extends TodayController {
  @override
  DateTime build() => DateTime.utc(2026, 11, 9); // 10주차 (11/8 주간)
}

/// 정해 준 만큼 실패하는 저장소
class _Repo extends NaRepository {
  _Repo(super.db);

  bool fail = false;
  int saves = 0;

  /// 있으면 끝날 때까지 저장이 안 끝나요
  Completer<void>? wait;

  /// 있으면 저장은 시간 초과로 실패하고, 끝난 뒤에야 서버에 저장돼요
  Completer<void>? late;

  @override
  Future<List<NaChange>> save(
    Iterable<String> cids,
    Map<NaCell, bool> want, {
    void Function(List<NaChange>)? onTry,
  }) async {
    saves++;
    await wait?.future;
    if (fail) throw StateError('인터넷 없음');
    if (late case final late?) {
      unawaited(late.future.then((_) => super.save(cids, want, onTry: onTry)));
      throw TimeoutException('저장');
    }
    return super.save(cids, want, onTry: onTry);
  }
}

Course _course(String id, String name, DateTime first) =>
    Course(id: id, name: name, weekday: first.weekday, weeks: fillWeeks(first, 12, const []), items: defaultItems);

final _courses = [
  _course('tue', '양육A반', DateTime.utc(2026, 9, 8)),
  _course('thu', '양육B반', DateTime.utc(2026, 9, 10)),
  _course('sat', '제자학교A반', DateTime.utc(2026, 9, 12)),
];

final _members = [
  Member(uid: 'a', name: '이순신', record: CourseRecord.empty.withValue(10, 'attend', 'att', 'x')),
  const Member(uid: 'b', name: '정약용', record: CourseRecord.empty),
];

late FakeServerDb _db;
late _Repo _repo;

Future<Set<NaCell>> _saved(String cid) async => Course.fromMap(cid, (await _db.doc('courses/$cid').get()).data()!).na;

NaCell _cell(String item, String part, [String sunday = '2026-11-08']) => (sunday: sunday, itemId: item, partId: part);

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(411, 1600),
  double scale = 1,
  AppThemeId theme = AppThemeId.fallback,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({'name': '김은혜'});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        todayProvider.overrideWith(_Today.new),
        homeTabProvider.overrideWith((ref) => HomeTab.staff),
        isManagerProvider.overrideWithValue(true),
        semesterProvider.overrideWith((ref) => Stream.value(0)),
        allCoursesProvider.overrideWith((ref) => CourseRepository(_db).watchAll()),
        naRepositoryProvider.overrideWithValue(_repo),
        staffOfflineProvider.overrideWith((ref) => Stream.value(false)),
        classBooksProvider.overrideWith(
          (ref) async => [
            for (final c in ref.watch(visibleCoursesProvider).valueOrNull ?? _courses)
              (
                course: c,
                members: _members,
                scores: (template: CourseTemplate.standard, changes: const {}, reviews: const {}),
              ),
          ],
        ),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.of(theme),
        home: const Scaffold(body: StaffTab()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder get _sheet => find.byType(BottomSheet);
Finder _tile(String title) => find.descendant(of: _sheet, matching: findKr(title)).last;

/// 고른 칸 (안 고른 칸에도 자리만 잡는 숨은 글이 있어서 화면 읽기 이름으로 세요)
Finder get _chosenTiles => find.descendant(
  of: _sheet,
  matching: find.byWidgetPredicate((w) => w is Semantics && (w.properties.label?.endsWith(' 해당 없음') ?? false)),
);
Finder _inCard(String text) => find.descendant(of: find.byType(NaCard), matching: findKr(text));

void main() {
  setUp(() async {
    _db = FakeServerDb();
    _repo = _Repo(_db);
    for (final c in _courses) {
      await CourseRepository(_db).save(c);
    }
  });

  testWidgets('골라서 저장하면 모든 반에 저장, 카드에 보이고 실행 취소로 되돌림', (tester) async {
    await _pump(tester);
    expect(_inCard('10주차 해당 없는 항목'), findsOneWidget);
    await _tap(tester, findKr('고르기'));
    expect(findKr('11/8 주간'), findsOneWidget);
    expect(findKr('모든 반에 저장'), findsOneWidget);

    final before = tester.getSize(find.ancestor(of: _tile('축제예배 후기'), matching: find.byType(InkWell)).first);
    await _tap(tester, _tile('축제예배 후기'));
    expect(tester.getSize(find.ancestor(of: _tile('축제예배 후기'), matching: find.byType(InkWell)).first), before);
    await _tap(tester, _tile('훈련 출석'));
    await _tap(tester, findKr('모든 반에 저장'));

    expect(_sheet, findsNothing);
    expect(findKr('모든 반에 저장했어요'), findsOneWidget);
    for (final c in _courses) {
      expect(await _saved(c.id), {_cell('festival', 'review'), _cell('attend', 'att')});
    }
    expect(_inCard('축제예배 후기'), findsOneWidget);
    // 훈련 출석이 해당 없음이면 반 카드에 숫자 대신
    expect(find.descendant(of: find.byType(ClassCard), matching: findKr('해당 없음')), findsNWidgets(3));
    expect(find.byType(CountRow), findsNothing);
    // 보던 주를 저장하면 그대로 이번 주
    expect(findKr('이번 주 훈련 현황'), findsOneWidget);

    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();
    expect(await _saved('tue'), isEmpty);
    expect(_inCard('축제예배 후기'), findsNothing);
    expect(find.byType(CountRow), findsNWidgets(3));
  });

  testWidgets('두 주를 오가며 골라 한 번에 저장, 다음 주로 옮겨 가고 그 뒤 주에는 카드 없음', (tester) async {
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, find.descendant(of: _sheet, matching: find.byTooltip('다음 주')));
    expect(findKr('11/15 주간'), findsOneWidget);
    IconButton next() => tester.widget<IconButton>(
      find.ancestor(
        of: find.descendant(of: _sheet, matching: find.byIcon(LucideIcons.chevronRight)),
        matching: find.byType(IconButton),
      ),
    );
    expect(next().onPressed, isNull);
    await _tap(tester, _tile('셀가족모임'));
    await _tap(tester, find.descendant(of: _sheet, matching: find.byTooltip('지난 주')));
    expect(next().onPressed, isNotNull);
    await _tap(tester, findKr('모든 반에 저장'));

    expect(_repo.saves, 1);
    expect((await _saved('sat')).map((c) => c.sunday).toSet(), {'2026-11-08', '2026-11-15'});
    expect(findKr('11주차 훈련 현황'), findsOneWidget);
    expect(_inCard('11주차 해당 없는 항목'), findsOneWidget);
    expect(_inCard('셀가족모임'), findsOneWidget);
    await _tap(tester, find.byTooltip('다음 주'));
    expect(findKr('12주차 훈련 현황'), findsOneWidget);
    expect(_inCard('12주차 해당 없는 항목'), findsNothing);
    await _tap(tester, findKr('이번 주로'));
    expect(_inCard('큐티'), findsOneWidget);
  });

  testWidgets('바꾼 것이 있을 때만 닫기 전에 물음: 바깥은 계속, 저장 안 함, 저장', (tester) async {
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    // 눌렀다 다시 끄면 바꾼 것이 아니에요
    await _tap(tester, _tile('큐티'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, find.byTooltip('닫기'));
    expect(_sheet, findsNothing);
    expect(findKr('저장할까요?'), findsNothing);

    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    // 끌어내려도 물어요
    await tester.fling(find.byTooltip('닫기'), const Offset(0, 200), 1000);
    await tester.pumpAndSettle();
    expect(findKr('저장할까요?'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(findKr('저장할까요?'), findsNothing);
    expect(_sheet, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('저장 안 함'));
    expect(_sheet, findsNothing);
    expect(_repo.saves, 0);

    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, find.byTooltip('닫기'));
    await _tap(tester, find.text('저장'));
    expect(_sheet, findsNothing);
    expect(await _saved('thu'), {_cell('qt', 'main')});
  });

  testWidgets('바꾼 것 없이 저장하면 그냥 닫음', (tester) async {
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    await _tap(tester, findKr('모든 반에 저장'));
    expect(_sheet, findsNothing);
    expect(_repo.saves, 0);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('저장 실패: 고른 것을 그대로 두고 다시 저장. 저장하는 동안 두 번 안 눌림', (tester) async {
    _repo.fail = true;
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, findKr('모든 반에 저장'));
    expect(findKr('저장하지 못했어요'), findsOneWidget);
    expect(_chosenTiles, findsOneWidget);
    expect(await _saved('tue'), isEmpty);

    _repo
      ..fail = false
      ..wait = Completer();
    await tester.tap(find.text('다시 저장'));
    await tester.pump();
    await tester.tap(find.text('다시 저장'), warnIfMissed: false);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_sheet, findsOneWidget);
    _repo.wait!.complete();
    await tester.pumpAndSettle();
    expect(_repo.saves, 2);
    expect(_sheet, findsNothing);
    expect(await _saved('tue'), {_cell('qt', 'main')});
  });

  testWidgets('창을 연 사이 그 주간이 모든 반에서 없어져도 멈추지 않고 닫힘', (tester) async {
    Future<void> cut(int weeks) async {
      for (final c in _courses) {
        await CourseRepository(_db).save(c.copyWith(weeks: c.weeks.take(weeks).toList()));
      }
    }

    await _pump(tester);
    // 저장하는 사이 없어짐
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    _repo.wait = Completer();
    await tester.tap(findKr('모든 반에 저장'));
    await tester.pump();
    await cut(8);
    await tester.pump();
    _repo.wait!.complete();
    _repo.wait = null;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_sheet, findsNothing);
    expect(findKr('모든 반에 저장했어요'), findsOneWidget);

    // 고른 뒤 없어지면 그 칸은 저장할 것에서 빠짐
    await cut(12);
    await tester.pumpAndSettle();
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('셀가족모임'));
    await cut(8);
    await tester.pumpAndSettle();
    final saves = _repo.saves;
    await _tap(tester, find.byTooltip('닫기'));
    expect(findKr('저장할까요?'), findsNothing);
    expect(_sheet, findsNothing);
    expect(_repo.saves, saves);
  });

  testWidgets('보여 줄 주가 하나도 없으면 저장 단추를 막고 닫기는 됨', (tester) async {
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    for (final c in _courses) {
      await CourseRepository(_db).save(c.copyWith(weeks: const []));
    }
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.descendant(of: _sheet, matching: find.byType(FilledButton))).onPressed,
      isNull,
    );
    await _tap(tester, find.byTooltip('닫기'));
    expect(_sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('나중에 더한 반: 켜진 것으로 보이고, 다시 누르지 않고 저장하면 그 반도. 취소는 그 반만', (tester) async {
    for (final id in ['tue', 'thu']) {
      await _db.doc('courses/$id').update({'na.2026-11-08.qt.main': true, 'na.2026-11-15.verse.main': true});
    }
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    expect(_chosenTiles, findsOneWidget);
    // 사람이 바꾼 것이 아니라 닫을 때 묻지 않아요
    await _tap(tester, find.byTooltip('닫기'));
    expect(_sheet, findsNothing);
    expect(findKr('저장할까요?'), findsNothing);

    await _tap(tester, findKr('고르기'));
    await _tap(tester, findKr('모든 반에 저장'));
    expect(_sheet, findsNothing);
    // 보지 않은 다음 주는 그대로
    expect(await _saved('sat'), {_cell('qt', 'main')});
    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();
    expect(await _saved('sat'), isEmpty);
    expect(await _saved('tue'), contains(_cell('qt', 'main')));

    // 끄면 켜진 반에서 모두 꺼지고, 남은 반을 켜지 않아요
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, findKr('모든 반에 저장'));
    for (final c in _courses) {
      expect(await _saved(c.id), isNot(contains(_cell('qt', 'main'))));
    }
  });

  for (final how in ['닫기', '저장', '바로 다시 저장']) {
    testWidgets('시간이 지나 실패로 보인 뒤 저장됐으면 저장된 것으로 알리고 실행 취소: $how', (tester) async {
      final late = _repo.late = Completer();
      await _pump(tester);
      await _tap(tester, findKr('고르기'));
      await _tap(tester, _tile('큐티'));
      await _tap(tester, findKr('모든 반에 저장'));
      expect(findKr('저장하지 못했어요'), findsOneWidget);
      _repo.late = null;
      late.complete();
      if (how == '바로 다시 저장') {
        // 아직 화면에 돌아오기 전에 눌러 서버에는 바꿀 것이 없어요
        await tester.tap(find.text('다시 저장'));
        await tester.pumpAndSettle();
      } else {
        await tester.pumpAndSettle();
        expect(await _saved('tue'), {_cell('qt', 'main')});
        expect(findKr('저장하지 못했어요'), findsNothing);
        await _tap(tester, how == '닫기' ? find.byTooltip('닫기') : findKr('모든 반에 저장'));
        expect(findKr('저장할까요?'), findsNothing);
        expect(_repo.saves, 1);
      }
      expect(_sheet, findsNothing);
      expect(findKr('모든 반에 저장했어요'), findsOneWidget);
      await tester.tap(find.text('실행 취소'));
      await tester.pumpAndSettle();
      for (final c in _courses) {
        expect(await _saved(c.id), isEmpty);
      }
    });
  }

  testWidgets('뒤늦게 저장된 것 위에 더 고르고 저장 안 함: 저장된 것만 알리고 되돌림', (tester) async {
    final late = _repo.late = Completer();
    await _pump(tester);
    await _tap(tester, findKr('고르기'));
    await _tap(tester, _tile('큐티'));
    await _tap(tester, findKr('모든 반에 저장'));
    _repo.late = null;
    late.complete();
    await tester.pumpAndSettle();
    await _tap(tester, _tile('셀가족모임'));
    await _tap(tester, find.byTooltip('닫기'));
    await _tap(tester, find.text('저장 안 함'));
    expect(_sheet, findsNothing);
    expect(await _saved('tue'), {_cell('qt', 'main')});
    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();
    expect(await _saved('tue'), isEmpty);
  });

  testWidgets('인터넷 없음: 고르기와 저장은 막고 주 넘기기와 닫기는 됨', (tester) async {
    await _db.doc('courses/tue').update({'na.2026-11-08.festival.review': true});
    await _pump(tester, overrides: [staffOfflineProvider.overrideWith((ref) => Stream.value(true))]);
    await _tap(tester, findKr('고르기'));
    expect(findKr('인터넷이 연결되면 할 수 있어요'), findsOneWidget);
    expect(_chosenTiles, findsOneWidget);
    await _tap(tester, _tile('큐티'));
    expect(_chosenTiles, findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.descendant(of: _sheet, matching: find.byType(FilledButton))).onPressed,
      isNull,
    );
    await _tap(tester, find.descendant(of: _sheet, matching: find.byTooltip('다음 주')));
    expect(findKr('11/15 주간'), findsOneWidget);
    await _tap(tester, find.byTooltip('닫기'));
    expect(_sheet, findsNothing);
  });

  testWidgets('불러오는 중과 못 불러왔을 때(다시 시도)', (tester) async {
    await _pump(tester, overrides: [visibleCoursesProvider.overrideWithValue(const AsyncLoading())]);
    expect(find.byType(NaCardLoading), findsOneWidget);
    expect(findKr('고르기'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    var asked = 0;
    await _pump(
      tester,
      overrides: [
        allCoursesProvider.overrideWith((ref) {
          asked++;
          return asked == 1 ? Stream.error('실패') : Stream.value(_courses);
        }),
      ],
    );
    expect(_inCard('10주차 해당 없는 항목'), findsOneWidget);
    expect(_inCard('불러오지 못했어요'), findsOneWidget);
    await _tap(tester, find.text('다시 시도'));
    expect(asked, 2);
    expect(findKr('고르기'), findsOneWidget);
    expect(findKr('불러오지 못했어요'), findsNothing);
  });

  testWidgets('방학에는 카드가 없음', (tester) async {
    await _pump(
      tester,
      overrides: [
        staffSemesterProvider.overrideWithValue(
          SemesterState(semester: 0, endedSemester: 0, endedAt: DateTime.utc(2026, 11, 9)),
        ),
      ],
    );
    expect(findKr('지금은 방학이에요'), findsOneWidget);
    expect(find.byType(NaCard), findsNothing);
  });

  for (final MapEntry(key: name, value: size) in const {
    '360': Size(360, 780),
    '411': Size(411, 846),
    '884': Size(884, 800),
    '가로': Size(846, 411),
  }.entries) {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('넘침 없음: $name, 글자 $scale배', (tester) async {
        await _pump(tester, size: size, scale: scale);
        expect(tester.takeException(), isNull);
        await _tap(tester, findKr('고르기'));
        expect(tester.takeException(), isNull);
        // 저장 단추는 늘 화면 안에
        expect(tester.getRect(findKr('모든 반에 저장')).bottom, lessThanOrEqualTo(size.height));
        for (final t in ['훈련 출석', '금요기도회 강단기도', '월요목회 도고기도', '행복모임 인도']) {
          await _tap(tester, _tile(t));
        }
        _repo.fail = true;
        await _tap(tester, findKr('모든 반에 저장'));
        expect(findKr('저장하지 못했어요'), findsOneWidget);
        expect(tester.takeException(), isNull);
        _repo.fail = false;
        await _tap(tester, find.text('다시 저장'));
        expect(tester.takeException(), isNull);
        expect(_sheet, findsNothing);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        // 알림이 정한 항목을 가리지 않아요 (카드가 화면보다 길 때는 제목부터 보여요)
        final card = tester.getRect(find.byType(NaCard)), snack = tester.getRect(find.byType(SnackBar));
        final list = tester.getRect(find.byType(ListView));
        expect(card.bottom <= snack.top || card.top <= list.top + 1, isTrue, reason: '$card $snack');
      });
    }
  }

  testWidgets('가장 긴 낱말이 두 줄에 안 들어가면 한 줄로, 다크에서도 글이 보임', (tester) async {
    await _pump(tester, size: const Size(320, 780), scale: 2, theme: AppThemeId.values.last);
    await _tap(tester, findKr('고르기'));
    expect(tester.getTopLeft(_tile('훈련 후기')).dy, greaterThan(tester.getBottomLeft(_tile('훈련 출석')).dy));
    expect(tester.takeException(), isNull);
  });

  group('훈련생', () {
    Future<SharedPreferences> pumpItems(WidgetTester tester, Course course, CourseRecord record, {Fixes? fixes}) async {
      SharedPreferences.setMockInitialValues({
        LocalStore.courseIdKey: course.id,
        LocalStore.nameKey: '홍길동',
        'rec.${course.id}': record.toJson(),
      });
      final prefs = await SharedPreferences.getInstance();
      if (fixes != null) await LocalStore(prefs).saveFixes(course.id, fixes);
      tester.view.physicalSize = const Size(360, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            todayProvider.overrideWith(_Today.new),
            currentCourseProvider.overrideWith((ref) => Stream.value(course)),
          ],
          child: MaterialApp(
            theme: AppTheme.of(AppThemeId.fallback),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final i in course.items) ItemCard(item: i, week: 10, classDate: course.classDates[9]!),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return prefs;
    }

    final record = CourseRecord.empty
        .withValue(10, 'attend', 'att', 'x')
        .withValue(10, 'attend', 'review', 'dot', note: '출장')
        .withValue(10, 'bible', 'main', 3)
        .withValue(10, 'task', 'main', 5);
    final all = {
      for (final i in defaultItems)
        for (final p in i.parts) _cell(i.id, p.id),
    };

    testWidgets('모든 칸 종류가 해당 없음 글자만, 단추·사유·잠금 글 없음', (tester) async {
      final course = _courses.first.copyWith(na: all);
      final prefs = await pumpItems(
        tester,
        course,
        record,
        fixes: const Fixes({(10, 'qt', 'main'): (value: 7, by: '김국원', at: 1, old: null)}),
      );
      expect(findKr('해당 없음'), findsNWidgets(all.length));
      for (final type in [SelectPills<String>, DayChip, MarkGlyph, FilledButton, OutlinedButton]) {
        expect(find.byType(type), findsNothing, reason: '$type');
      }
      expect(find.byIcon(LucideIcons.lock), findsNothing);
      expect(findKrContaining('출장'), findsNothing);
      expect(prefs.getString('rec.tue'), record.toJson());
    });

    testWidgets('되돌리면 적은 값이 그대로', (tester) async {
      await pumpItems(tester, _courses.first, record);
      expect(findKrContaining('출장'), findsOneWidget);
      expect(find.text('2/7'), findsOneWidget);
      expect(find.text('+5'), findsOneWidget);
      expect(find.byType(NaLabel), findsNothing);
    });
  });

  testWidgets('표와 주별 보기: 요일·점수 칸도 점', (tester) async {
    for (final type in PartType.values) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [shownRecordProvider.overrideWithValue(CourseRecord.empty.withValue(1, 'i', 'main', 'dot'))],
          child: MaterialApp(
            theme: AppTheme.of(AppThemeId.fallback),
            home: Row(
              children: [
                RecordCellView(entry: (value: 'dot', note: null), type: type, noteTitle: '', started: true),
                BigValue(
                  part: PartDef(id: 'main', label: '', type: type),
                  week: 1,
                  itemId: 'i',
                ),
              ],
            ),
          ),
        ),
      );
      final glyphs = tester.widgetList<MarkGlyph>(find.byType(MarkGlyph));
      expect(glyphs.map((g) => (g.value, g.hasNote)), [
        (MarkValue.dot, false),
        (MarkValue.dot, false),
      ], reason: '$type');
      expect(find.text('0'), findsNothing);
    }
  });

  testWidgets('양육국 출석부: 연필 없이 점, 고치기 창은 해당 없음만', (tester) async {
    tester.view.physicalSize = const Size(411, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final member = Member(
      uid: 'a',
      name: '이순신',
      record: _members.first.record,
      fixes: const Fixes({(10, 'attend', 'att'): (value: 'late', by: '김국원', at: 1, old: 'x')}),
    );
    for (final na in [
      <NaCell>{},
      {_cell('attend', 'att')},
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            todayProvider.overrideWith(_Today.new),
            adminRosterRepositoryProvider.overrideWithValue(RosterRepository(_db)),
          ],
          child: MaterialApp(
            theme: AppTheme.of(AppThemeId.fallback),
            home: Scaffold(
              body: RosterView(
                course: _courses.first.copyWith(na: na),
                members: AsyncData([member]),
                manage: true,
                week: 10,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(LucideIcons.pencil), na.isEmpty ? findsOneWidget : findsNothing);
      expect(find.byIcon(LucideIcons.clock3), na.isEmpty ? findsOneWidget : findsNothing);
      await tester.tap(find.bySemanticsLabel(RegExp('이순신 훈련 출석')).first);
      await tester.pumpAndSettle();
      expect(findKr('이순신 님'), findsOneWidget);
      expect(find.text('이 값으로 고치기'), na.isEmpty ? findsOneWidget : findsNothing);
      expect(find.byType(NaLabel), na.isEmpty ? findsNothing : findsOneWidget);
      expect(find.text('고치기 전으로 되돌리기'), na.isEmpty ? findsOneWidget : findsNothing);
    }
  });
}
