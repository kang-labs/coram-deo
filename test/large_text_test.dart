// 글자를 크게 키워도 넘치거나 낱말 가운데에서 끊기지 않는지
import 'dart:async';

import 'package:coram_deo/app/app.dart';
import 'package:coram_deo/app/text/keep_all.dart';
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_template.dart';
import 'package:coram_deo/core/models/program.dart';
import 'package:coram_deo/features/admin/logic/admin_providers.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/feedback/logic/feedback_providers.dart';
import 'package:coram_deo/features/home/logic/home_providers.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/newcomer/logic/newcomer_providers.dart';
import 'package:coram_deo/features/newcomer/logic/roll_providers.dart';
import 'package:coram_deo/features/newcomer/ui/letter_dialog.dart';
import 'package:coram_deo/features/newcomer/ui/newcomer_sheet.dart';
import 'package:coram_deo/features/newcomer/ui/waiting_icon.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/roster/ui/member_sheet.dart';
import 'package:coram_deo/features/roster/ui/roster_tab.dart';
import 'package:coram_deo/features/roster/ui/users_screen.dart';
import 'package:coram_deo/features/schedule/ui/schedule_tab.dart';
import 'package:coram_deo/features/settings/ui/guide_sheet.dart';
import 'package:coram_deo/features/settings/ui/settings_screen.dart';
import 'package:coram_deo/features/score/ui/template_screens.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/staff/ui/staff_tab.dart';
import 'package:coram_deo/features/table/logic/table_view_provider.dart';
import 'package:coram_deo/features/table/ui/check_table_tab.dart';
import 'package:coram_deo/features/week/logic/week_providers.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/kr_finders.dart';

const _sizes = {'320': Size(320, 700), '360': Size(360, 780), '가로': Size(780, 360), '펼친 화면': Size(884, 1104)};
const _scales = [1.0, 1.3, 1.5, 2.0];

class _GridPicked extends TableViewController {
  @override
  TableView build() => TableView.grid;
}

class _FixedToday extends TodayController {
  @override
  DateTime build() => DateTime.utc(2026, 10, 14); // 6주차
}

class _LongName extends MyNameController {
  @override
  String build() => _longName;
}

final _members = [
  const Member(uid: 'a', name: '이순신', record: CourseRecord.empty),
  Member(uid: 'b', name: '이순신', record: CourseRecord.empty.withValue(6, 'attend', 'att', 'o')),
];

final _kims = [
  Member(uid: 'k1', name: '김철수A', record: _members[1].record, updatedAt: DateTime(2026, 11, 2)),
  Member(uid: 'k2', name: '김철수B', record: _members[1].record, updatedAt: DateTime(2026, 11, 3)),
  Member(uid: 'n1', name: '김철수', record: _members[1].record, updatedAt: DateTime(2026, 11, 5)),
  const Member(uid: 'n2', name: '이새롬', record: CourseRecord.empty),
];

final List<Newcomer> _newcomers = [
  (course: fakeCourse(), member: _kims[2], same: [_kims[0], _kims[1]]),
  for (var i = 0; i < 11; i++)
    (course: fakeCourse(), member: Member(uid: 'm$i', name: _kims[3].name, record: CourseRecord.empty), same: const []),
];

final ClassScores _scores = (template: CourseTemplate.standard, changes: const {}, reviews: const {});

Future<void> _pump(
  WidgetTester tester,
  Widget home,
  Size size,
  double scale, {
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({'name': '홍길동'});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final course = fakeCourse();
  await tester.pumpWidget(
    ProviderScope(
      // 같은 시험에서 다시 그려도 새 설정이 먹게
      key: UniqueKey(),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        todayProvider.overrideWith(_FixedToday.new),
        currentCourseProvider.overrideWith((ref) => Stream.value(course)),
        templatesProvider.overrideWith((ref) => Stream.value(const {})),
        visibleCoursesProvider.overrideWithValue(AsyncData([course])),
        allCoursesProvider.overrideWith((ref) => Stream.value([course])),
        classBooksProvider.overrideWith((ref) async => [(course: course, members: _members, scores: _scores)]),
        adminClassMembersProvider.overrideWith((ref, cid) => Stream.value(_members)),
        classScoresProvider.overrideWith((ref, key) => AsyncData(_scores)),
        adminUsersProvider.overrideWith(
          (ref) async => sortUsers([
            (
              course: course,
              member: Member(uid: '1', name: '김철수', record: _members[1].record, older: [_members[0]]),
              phoneCid: null,
            ),
          ]),
        ),
        isManagerProvider.overrideWithValue(true),
        isDirectorProvider.overrideWithValue(true),
        isAdminProvider.overrideWithValue(true),
        staffRequestsProvider.overrideWith((ref) => Stream.value(const [])),
        newFeedbackProvider.overrideWithValue(0),
        ...overrides,
      ],
      child: MaterialApp(theme: AppTheme.of(AppThemeId.fallback), home: home),
    ),
  );
  await tester.pumpAndSettle();
}

const _longName = '김수한무거북이와두루미삼천갑자동방삭제A';
const _longClass = '25기 양육훈련 토요일 저녁 B,C반';

class _StaffUser extends Fake implements User {
  @override
  String? get email => 'hanaleum.yangyuk.staff2026@gmail.com';
  @override
  String get uid => 'staff';
}

/// 사용자가 적는 글(훈련 내용, 긴 이름)은 대상이 아니에요
final _userTexts = {
  keepAll(_longName),
  keepAll(_longClass),
  // 반 이름도 적는 사람이 정해요 (320폭에서 크게 키우면 글자 단위로 꺾여요)
  keepAll('제자대학2학기'),
  for (final w in fakeCourse().weeks) ...[
    w.title,
    w.book,
    for (final v in w.verses) v.ref,
    for (final v in w.verses) '${v.text} (${v.ref})',
  ],
};

/// 낱말 가운데에서 줄이 바뀐 곳
List<String> _brokenWords(WidgetTester tester) {
  final broken = <String>[];
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (!p.softWrap || p.maxLines == 1) continue;
    final text = p.text.toPlainText();
    if (_userTexts.contains(text)) continue;
    Rect? before;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '\u2060') continue;
      if ((c.trim().isEmpty && c != '\u00A0') || c == '\u200B') {
        before = null;
        continue;
      }
      final boxes = p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
      if (boxes.isEmpty) continue;
      final box = boxes.first.toRect();
      final hangul = c.codeUnitAt(0) >= 0xAC00 && c.codeUnitAt(0) <= 0xD7A3;
      if (before != null && hangul && box.top > before.top + before.height / 2) {
        broken.add(text.replaceAll('\u2060', ''));
        break;
      }
      before = box;
    }
  }
  return broken;
}

void _expectClean(WidgetTester tester, String where) {
  expect(tester.takeException(), isNull, reason: where);
  expect(_brokenWords(tester), isEmpty, reason: where);
}

/// 제목줄 글이 제목줄 안에 다 들어가는지
void _expectTitleInToolbar(WidgetTester tester, String where) {
  final bar = tester.getRect(find.byType(AppBar).first);
  final texts = find.descendant(of: find.byType(AppBar).first, matching: find.byType(RichText));
  for (var i = 0; i < texts.evaluate().length; i++) {
    final r = tester.getRect(texts.at(i));
    expect(r.top, greaterThanOrEqualTo(bar.top), reason: where);
    expect(r.bottom, lessThanOrEqualTo(bar.bottom), reason: where);
  }
}

void _everyCase(String name, Future<void> Function(WidgetTester, Size, double, String) body) {
  for (final MapEntry(key: label, value: size) in _sizes.entries) {
    testWidgets('$name ($label, 글자 1.0~2.0배)', (tester) async {
      for (final scale in _scales) {
        await body(tester, size, scale, '$name $label x$scale');
      }
    });
  }
}

void main() {
  testWidgets('설정: 긴 이름·반 이름·이메일 (320·360·가로·펼친 화면·900, 글자 1.0~2.0배)', (tester) async {
    final course = fakeCourse().copyWith(name: _longClass);
    for (final size in [..._sizes.values, const Size(900, 412), const Size(900, 1100)]) {
      for (final scale in _scales) {
        for (final long in [false, true]) {
          final where = '설정 $size x$scale long=$long';
          await _pump(
            tester,
            SettingsScreen(web: true),
            size,
            scale,
            overrides: [
              if (long) ...[
                myNameProvider.overrideWith(_LongName.new),
                currentCourseProvider.overrideWith((ref) => Stream.value(course)),
                authStateProvider.overrideWith((ref) => Stream.value(_StaffUser())),
              ] else
                authStateProvider.overrideWith((ref) => Stream.value(null)),
              pastBooksProvider.overrideWith((ref) => [(course: course, record: CourseRecord.empty, justEnded: false)]),
            ],
          );
          _expectClean(tester, where);
          await tester.drag(find.byType(ListView), const Offset(0, -3000));
          await tester.pumpAndSettle();
          _expectClean(tester, '$where 아래');
        }
      }
    }
  });

  testWidgets('기록요령 시트 (320·360·가로·펼친 화면·900, 글자 1.0~2.0배)', (tester) async {
    final course = fakeCourse().copyWith(guide: '필독서 나눔은 한 사람 3분씩');
    for (final size in [..._sizes.values, const Size(900, 412), const Size(900, 1100)]) {
      for (final scale in _scales) {
        final where = '기록요령 $size x$scale';
        await _pump(
          tester,
          Builder(
            builder: (context) => TextButton(onPressed: () => showGuideSheet(context), child: const Text('열기')),
          ),
          size,
          scale,
          overrides: [currentCourseProvider.overrideWith((ref) => Stream.value(course))],
        );
        await tester.tap(find.text('열기'));
        await tester.pumpAndSettle();
        _expectClean(tester, where);
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        _expectClean(tester, '$where 아래');
      }
    }
  });

  _everyCase('양육국 탭', (tester, size, scale, where) async {
    await _pump(
      tester,
      const Scaffold(body: StaffTab()),
      size,
      scale,
      overrides: [homeTabProvider.overrideWith((ref) => HomeTab.staff)],
    );
    _expectClean(tester, where);
    // 지난 주로 가면 '이번 주로'가 생겨요
    await tester.tap(find.byTooltip('지난 주'));
    await tester.pumpAndSettle();
    _expectClean(tester, '$where 지난 주');
    await tester.scrollUntilVisible(findKr('전체 엑셀'), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    _expectClean(tester, '$where 아래');
    await tester.tap(find.text('관리'));
    await tester.pumpAndSettle();
    _expectClean(tester, '$where 관리');
  });

  /// 단추를 눌러 [open]을 열어요
  Future<void> pumpOpen(
    WidgetTester tester,
    void Function(BuildContext) open,
    Size size,
    double scale, {
    List<Override> overrides = const [],
  }) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(onPressed: () => open(context), child: const Text('열기')),
      ),
      size,
      scale,
      overrides: [
        adminFirestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
        rollProvider.overrideWith((ref) => Stream.value({'k1', 'k2'})),
        newcomersProvider.overrideWith((ref) async => _newcomers),
        outPeopleProvider.overrideWith(
          (ref) => Stream.value([(uid: 'o', name: '박하늘', courseId: 'jedae2', at: DateTime(2026, 10, 1))]),
        ),
        freshDocsProvider.overrideWith((ref, cid) async => _kims),
        ...overrides,
      ],
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKr(WidgetTester tester, String text) async {
    // 낮은 화면에서는 아래쪽이 아직 안 만들어졌을 수 있어요
    if (findKr(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(findKr(text), 100, scrollable: find.byType(Scrollable).last);
    }
    await tester.ensureVisible(findKr(text).first);
    await tester.pumpAndSettle();
    await tester.tap(findKr(text).first);
    await tester.pumpAndSettle();
  }

  _everyCase('새로 들어온 사람 창', (tester, size, scale, where) async {
    await pumpOpen(tester, showNewcomerSheet, size, scale);
    _expectClean(tester, where);
    await tapKr(tester, '누군지 보기');
    _expectClean(tester, '$where 같은 이름');
    await tapKr(tester, '같은 사람이에요');
    _expectClean(tester, '$where 어느 폰');
    await tapKr(tester, '이 폰');
    _expectClean(tester, '$where 같은 이름 묻기');
    await tapKr(tester, '취소');
    await tapKr(tester, '이름을 직접 정하기');
    _expectClean(tester, '$where 이름 나누기');
    await tester.binding.handlePopRoute(); // 폰의 뒤로 가기
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // 폰의 뒤로 가기
    await tester.pumpAndSettle();
    await tapKr(tester, '내보낸 사람 1명');
    _expectClean(tester, '$where 내보낸 사람');
  });

  _everyCase('새로 들어온 사람: 불러오는 중·실패·인터넷 없음', (tester, size, scale, where) async {
    await pumpOpen(
      tester,
      showNewcomerSheet,
      size,
      scale,
      overrides: [newcomersProvider.overrideWith((ref) => Completer<List<Newcomer>>().future)],
    );
    _expectClean(tester, '$where 불러오는 중');
    await pumpOpen(
      tester,
      showNewcomerSheet,
      size,
      scale,
      overrides: [newcomersProvider.overrideWith((ref) async => throw StateError('실패'))],
    );
    _expectClean(tester, '$where 실패');
    await pumpOpen(
      tester,
      showNewcomerSheet,
      size,
      scale,
      overrides: [staffOfflineProvider.overrideWith((ref) => Stream.value(true))],
    );
    _expectClean(tester, '$where 인터넷 없음');
  });

  _everyCase('사람 창과 이름 바꾸기', (tester, size, scale, where) async {
    await pumpOpen(tester, (context) => showMemberSheet(context, fakeCourse(), _kims[0], _kims), size, scale);
    _expectClean(tester, where);
    await tapKr(tester, '이름 바꾸기');
    _expectClean(tester, '$where 이름 바꾸기');
    await tapKr(tester, '김철수B');
    _expectClean(tester, '$where 서로 바꾸기');
  });

  _everyCase('글자 고르는 창', (tester, size, scale, where) async {
    for (final name in ['김철수', '남궁아름']) {
      final q = (cid: 'jedae2', id: 'n', uid: 'u', name: name, picked: '', used: {'A', 'B', 'C'});
      await pumpOpen(tester, (context) => showLetterDialog(context, q), size, scale);
      _expectClean(tester, '$where $name');
      await tapKr(tester, '${name}E');
      _expectClean(tester, '$where $name 맞으세요');
    }
  });

  _everyCase('느낌표 말풍선', (tester, size, scale, where) async {
    await _pump(
      tester,
      Scaffold(appBar: AppBar(actions: const [WaitingIcon(), SizedBox(width: 48)])),
      size,
      scale,
      overrides: [
        waitingProvider.overrideWith((ref) async => true),
        memberUidProvider.overrideWith((ref) async => 'u'),
      ],
    );
    await tester.tap(find.byTooltip('출석부 안내'));
    await tester.pumpAndSettle();
    _expectClean(tester, where);
    final text = tester.getRect(findKr('양육국이 확인하면 출석부에 올라가요'));
    expect(text.left >= 0 && text.right <= size.width, isTrue, reason: where);
  });

  _everyCase('사용자 관리', (tester, size, scale, where) async {
    await _pump(tester, const UsersScreen(), size, scale);
    _expectClean(tester, where);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    _expectClean(tester, '$where 아래');
  });

  _everyCase('일정표', (tester, size, scale, where) async {
    await _pump(tester, Scaffold(body: ScheduleTab(course: fakeCourse())), size, scale);
    _expectClean(tester, where);
    await tester.scrollUntilVisible(findKr('암송구절'), 200, scrollable: find.byType(Scrollable).first);
    _expectClean(tester, '$where 암송구절');
  });

  _everyCase('반 출석부 제목줄', (tester, size, scale, where) async {
    await _pump(tester, AdminRosterScreen(course: fakeCourse()), size, scale);
    _expectTitleInToolbar(tester, where);
    // 1.0배는 원래 높이 그대로
    if (scale == 1.0) expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight, reason: where);
    tester.takeException(); // 표 본문은 이 시험 대상이 아니에요
  });

  _everyCase('과정 틀 제목줄', (tester, size, scale, where) async {
    await _pump(tester, const TemplatesScreen(), size, scale);
    await tester.tap(find.text(Program.values.first.label).first);
    await tester.pumpAndSettle();
    _expectTitleInToolbar(tester, where);
    if (scale == 1.0) expect(tester.getSize(find.byType(AppBar).last).height, kToolbarHeight, reason: where);
    tester.takeException();
  });

  _everyCase('홈 제목줄', (tester, size, scale, where) async {
    await _pump(tester, const SizedBox(), size, scale);
    // 홈 화면은 앱 전체로
    SharedPreferences.setMockInitialValues({'name': '홍길동', 'courseId': 'jedae2'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentCourseProvider.overrideWith((ref) => Stream.value(fakeCourse())),
          todayProvider.overrideWith(_FixedToday.new),
        ],
        child: const CoramDeoApp(),
      ),
    );
    await tester.pumpAndSettle();
    _expectTitleInToolbar(tester, where);
    final base = size.width > size.height ? 44.0 : 64.0;
    if (scale == 1.0) expect(tester.getSize(find.byType(AppBar)).height, base, reason: where);
    tester.takeException(); // 본문은 이 시험 대상이 아니에요
  });

  for (final readOnly in [false, true]) {
    _everyCase('표 안내 (${readOnly ? '보기만' : '내 기록'})', (tester, size, scale, where) async {
      await _pump(
        tester,
        Scaffold(body: CheckTableTab(course: fakeCourse())),
        size,
        scale,
        overrides: [
          recordReadOnlyProvider.overrideWithValue(readOnly),
          tableViewProvider.overrideWith(_GridPicked.new),
        ],
      );
      tester.takeException(); // 표 본문은 이 시험 대상이 아니에요
      final wide = size.width > size.height || size.width >= 600;
      final tap = findKrContaining('주차 줄을 누르면', skipOffstage: false);
      final slide = findKrContaining('표를 옆으로 밀어', skipOffstage: false);
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tap, readOnly ? findsNothing : findsOneWidget, reason: where);
      expect(slide, wide ? findsNothing : findsOneWidget, reason: where);
    });
  }
}
