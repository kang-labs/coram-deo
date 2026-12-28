import 'dart:async';

import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/admin/ui/leaders_sheet.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/roster/ui/link_records.dart';
import 'package:coram_deo/features/roster/ui/member_sheet.dart';
import 'package:coram_deo/features/roster/ui/users_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/fake_firestore.dart';
import 'helpers/kr_finders.dart';

final _record = CourseRecord.empty.withValue(1, 'attend', 'att', 'o');

Member _m(String uid, String name, int day) =>
    Member(uid: uid, name: name, record: _record, updatedAt: DateTime(2026, 10, day));

Course _course({String chief = '', String treasurer = '', List<String> staff = const []}) => fakeCourse().copyWith(
  chief: chief.isEmpty ? '' : '이순신',
  chiefUid: chief,
  treasurer: treasurer.isEmpty ? '' : '이순신',
  treasurerUid: treasurer,
  staff: [for (final u in staff) StaffRef(uid: u, name: '이순신')],
);

FakeFirestore _db(Course c) => FakeFirestore({
  'courses/${c.id}': c.toMap(),
  for (final (uid, name) in [('old', '이순신'), ('new', '이순신'), ('kim', '김철수')])
    'courses/${c.id}/members/$uid': {'name': name, 'record': <String, dynamic>{}},
  'courses/${c.id}/leaders/old': {'name': '이순신', 'role': 'chief'},
  'courses/${c.id}/leaders/kim': {'name': '김철수', 'role': 'treasurer'},
});

/// 폰이 있는 반을 [phone]이 끝나야 알려 주는 저장소
class _SlowMove extends Fake implements RosterRepository {
  final phone = Completer<String?>();
  int asked = 0;
  String? movedFrom;

  @override
  Future<String?> fetchPhoneCourse(String uid) {
    asked++;
    return phone.future;
  }

  @override
  Future<void> moveMember(Course from, Member m, Course to, {String? phoneCid}) async => movedFrom = phoneCid;
}

void main() {
  group('기록을 이어도 권한은 새 폰으로 안 넘어가요', () {
    for (final (role, course) in [
      ('반장', _course(chief: 'old')),
      ('총무', _course(treasurer: 'old')),
      ('반 양육국', _course(staff: ['old'])),
      ('셋 다', _course(chief: 'old', treasurer: 'old', staff: ['old'])),
      ('이름으로 정하던 예전 반장', fakeCourse().copyWith(chief: '이순신')),
    ]) {
      test(role, () async {
        final db = _db(course);
        await RosterRepository(db).giveBack(course.id, _m('new', '이순신', 9), [_m('old', '이순신', 1)]);
        final base = 'courses/${course.id}';
        expect(db.docs['$base/leaders/old'], isNull);
        expect(db.docs['$base/leaders/new'], isNull);
        expect(db.docs['$base/members/old'], isNull);
        expect(db.docs['$base/restores/new'], isNotNull); // 기록은 옮겨요
        final after = Course.fromMap(course.id, db.docs[base]!);
        expect((after.chief, after.chiefUid, after.treasurer, after.treasurerUid), ('', '', '', ''));
        expect(after.staff, isEmpty);
        expect(after.leaderRole('new', '이순신'), isNull);
      });
    }

    test('다른 사람 역할은 그대로', () async {
      final course = _course(chief: 'old').copyWith(treasurer: '김철수', treasurerUid: 'kim');
      final db = _db(course);
      await RosterRepository(db).giveBack(course.id, _m('new', '이순신', 9), [_m('old', '이순신', 1)]);
      final after = Course.fromMap(course.id, db.docs['courses/${course.id}']!);
      expect((after.chiefUid, after.treasurer, after.treasurerUid), ('', '김철수', 'kim'));
      expect(db.docs['courses/${course.id}/leaders/kim'], isNotNull);
      expect(RosterRepository.leadersWithout(after, {'old': '이순신'}), isNull); // 더 바꿀 것 없음
    });
  });

  test('안내 글: 역할과 조사', () {
    final old = [_m('old', '이순신', 1)];
    expect(lostRoles(_course(chief: 'old'), old), '반장');
    expect(lostRoles(_course(treasurer: 'old'), old), '총무');
    expect(lostRoles(_course(staff: ['old']), old), '');
    expect(lostRoles(_course(chief: 'new'), old), '');
    expect(lostRoles(_course(chief: 'old').copyWith(treasurerUid: 'b'), [...old, _m('b', '이순신', 2)]), '반장·총무');
    expect(linkWarning('본인인지 먼저 확인해 주세요.', '반장'), '본인인지 먼저 확인해 주세요.\n반장은 다시 정해야 해요.\n되돌릴 수 없어요.');
    expect(linkWarning('본인인지 먼저 확인해 주세요.', '총무'), contains('총무는 다시 정해야 해요.'));
    expect(linkWarning('본인인지 먼저 확인해 주세요.', ''), '본인인지 먼저 확인해 주세요.\n되돌릴 수 없어요.');
  });

  Future<FakeFirestore> pump(
    WidgetTester tester,
    Course course,
    Widget home, {
    Size size = const Size(400, 900),
    double scale = 1,
    String name = '이순신',
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final db = _db(course);
    final members = latestByName([_m('new', name, 9), _m('old', name, 1)]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          adminFirestoreProvider.overrideWithValue(db),
          semesterProvider.overrideWith((ref) => Stream.value(0)),
          semesterStateProvider.overrideWith((ref) => Stream.value(const SemesterState(semester: 0))),
          allCoursesProvider.overrideWith((ref) => Stream.value([course])),
          adminUsersProvider.overrideWith(
            (ref) async => [for (final m in members) (course: course, member: m, phoneCid: null)],
          ),
          adminClassMembersProvider.overrideWith((ref, _) => Stream.value([_m('new', name, 9)])),
        ],
        child: MaterialApp(theme: AppTheme.of(AppThemeId.fallback), home: home),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('같은 사람: 확인 창, 알림, 정하기로 반장·총무 창', (tester) async {
    final db = await pump(tester, _course(chief: 'old'), const UsersScreen());
    await tester.tap(findKr('같은 사람'));
    await tester.pumpAndSettle();
    expect(findKr('이순신 님 기록을 이을까요?'), findsOneWidget);
    expect(findKr('본인인지 먼저 확인해 주세요.\n반장은 다시 정해야 해요.\n되돌릴 수 없어요.'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(db.docs['courses/jedae2/leaders/old'], isNotNull);

    await tester.tap(findKr('같은 사람'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: findKr('같은 사람')));
    await tester.pumpAndSettle();
    expect(findKr('기록을 이었어요.\n반장을 다시 정해 주세요.'), findsOneWidget);
    expect(db.docs['courses/jedae2/leaders/new'], isNull);
    await tester.tap(find.text('정하기'));
    await tester.pumpAndSettle();
    expect(find.byType(LeadersForm), findsOneWidget);
    expect(
      find.descendant(of: find.byType(LeadersForm), matching: find.text('이순신')),
      findsNothing,
    ); // 새 폰이 저절로 골라져 있지 않아요
  });

  testWidgets('같은 사람: 역할이 없었으면 역할 이야기와 단추가 없어요', (tester) async {
    await pump(tester, _course(), const UsersScreen());
    await tester.tap(findKr('같은 사람'));
    await tester.pumpAndSettle();
    expect(findKr('본인인지 먼저 확인해 주세요.\n되돌릴 수 없어요.'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: findKr('같은 사람')));
    await tester.pumpAndSettle();
    expect(findKr('기록을 이었어요.'), findsOneWidget);
    expect(find.text('정하기'), findsNothing);
  });

  testWidgets('같은 사람: 그사이 예전 기록이 빠졌으면 인터넷 탓을 안 함', (tester) async {
    final db = await pump(tester, _course(), const UsersScreen());
    db.docs.remove('courses/jedae2/members/old');
    await tester.tap(findKr('같은 사람'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: findKr('같은 사람')));
    await tester.pumpAndSettle();
    expect(findKr(ScreenOutdated.message), findsOneWidget);
  });

  testWidgets('반 옮기기: 폰이 있는 반을 찾는 동안 옮기는 중이라고 알리고, 또 시작하지 않음', (tester) async {
    final course = _course(), member = _m('new', '이순신', 9);
    final next = course.copyWith(id: 'next', name: '다음반');
    final repo = _SlowMove();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminRosterRepositoryProvider.overrideWithValue(repo),
          allCoursesProvider.overrideWith((ref) => Stream.value([course, next])),
          semesterProvider.overrideWith((ref) => Stream.value(0)),
        ],
        child: MaterialApp(
          theme: AppTheme.of(AppThemeId.fallback),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMemberSheet(context, course, member, [member], phoneKnown: false),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('열기'));
    await tap(findKr('반 옮기기'));
    await tap(findKrContaining('다음반').last);
    await tap(findKr('옮기기'));
    expect(findKr('반을 옮기는 중이에요.'), findsOneWidget);
    expect(repo.asked, 1);

    await tap(find.text('열기'));
    await tap(findKr('반 옮기기'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap(find.text('확인'));
    expect(repo.asked, 1);
    Navigator.of(tester.element(findKr('반 옮기기'))).pop();
    await tester.pumpAndSettle();

    repo.phone.complete('here');
    await tester.pumpAndSettle();
    expect(repo.movedFrom, 'here');
    expect(findKr('반을 옮기는 중이에요.'), findsNothing);
    expect(find.textContaining('옮겼어요'), findsOneWidget);
  });

  testWidgets('가져와 주기: 창이 닫힌 뒤에도 알림의 정하기가 돼요, 8초 뒤 사라져요', (tester) async {
    final course = _course(treasurer: 'old');
    final all = [_m('new', '이순신', 9), _m('old', '이순신', 1)];
    final db = await pump(
      tester,
      course,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMemberSheet(context, course, latestByName(all).first, latestByName(all)),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    Future<void> import() async {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(findKr('데이터 가져와 주기'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('이순신')).first);
      await tester.pumpAndSettle();
      expect(findKr('이순신 님 기록을 가져와 줄까요?'), findsOneWidget);
      expect(findKr('본인인지 먼저 확인해 주세요.\n총무는 다시 정해야 해요.\n되돌릴 수 없어요.'), findsOneWidget);
      await tester.tap(findKr('가져와 주기'));
      await tester.pumpAndSettle();
      expect(findKr('기록을 가져와 줬어요.\n총무를 다시 정해 주세요.'), findsOneWidget);
    }

    await import();
    expect(db.docs['courses/jedae2/leaders/new'], isNull);
    await tester.tap(find.text('정하기'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    // 처음에 이은 예전 기록은 지워져서 다시 만들어요
    db.docs['courses/jedae2/members/old'] = {'name': '이순신', 'record': <String, dynamic>{}};
    await import();
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('정하기'), findsNothing);
  });

  for (final size in const [Size(360, 780), Size(780, 360), Size(768, 884)]) {
    for (final scale in const [0.8, 1.0, 1.3, 2.0]) {
      testWidgets('넘침 없음: 확인 창과 알림 ${size.width.toInt()}x${size.height.toInt()} 글자 $scale배', (tester) async {
        await pump(
          tester,
          _course(chief: 'old'),
          const UsersScreen(),
          size: size,
          scale: scale,
          name: '남궁가나다라',
        );
        await tester.ensureVisible(findKr('같은 사람'));
        await tester.pumpAndSettle();
        await tester.tap(findKr('같은 사람'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: findKr('같은 사람')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('정하기'), findsOneWidget);
      });
    }
  }
}
