import 'package:coram_deo/app/theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:coram_deo/features/admin/logic/admin_providers.dart';
import 'package:coram_deo/features/admin/ui/admin_screen.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/staff/data/staff_repository.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/staff/ui/staff_login_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_course.dart';
import 'helpers/kr_finders.dart';

Widget _app(List<Override> overrides, [Widget home = const AdminScreen()]) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(theme: AppTheme.of(AppThemeId.fallback), home: home),
);

/// 로그인한 관리자 흉내 (이메일만)
class _FakeUser implements User {
  @override
  String? get email => 'bible4217@gmail.com';

  @override
  bool get emailVerified => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('양육국 로그인: 로그인 전에는 구글 단추만, 관리자로 로그인하면 계정과 로그아웃', (tester) async {
    await tester.pumpWidget(
      _app([authStateProvider.overrideWith((ref) => Stream.value(null))], const StaffLoginScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('구글 계정으로 로그인'), findsOneWidget);
    expect(find.byType(TextField), findsNothing); // 숫자 비밀번호는 없앴어요

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app([authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser()))], const StaffLoginScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('관리자예요'), findsOneWidget);
    expect(find.textContaining('bible4217@gmail.com'), findsOneWidget);
    expect(find.text('로그아웃'), findsOneWidget);
  });

  test('권한: 관리자는 등록 없이 모두, 국장은 등록까지, 국원은 등록만 빼고, 등록 전은 없음', () async {
    Future<(bool, bool, bool)> of(User? user, StaffRole? role) async {
      final c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream<User?>.value(user)),
          myStaffRoleProvider.overrideWith((ref) => Stream.value(role)),
        ],
      );
      addTearDown(c.dispose);
      c.listen(isDirectorProvider, (_, _) {});
      await c.read(authStateProvider.future);
      await c.read(myStaffRoleProvider.future);
      return (c.read(isAdminProvider), c.read(isDirectorProvider), c.read(isManagerProvider));
    }

    expect(await of(_FakeUser(), null), (true, true, true));
    expect(await of(null, StaffRole.director), (false, true, true));
    expect(await of(null, StaffRole.member), (false, false, true));
    expect(await of(null, null), (false, false, false));
  });

  testWidgets('관리자: 반 목록(숨김 표시)과 메뉴', (tester) async {
    final hidden = fakeCourse().copyWith(id: 'b', name: '숨긴 반', visible: false, order: 8);
    await tester.pumpWidget(
      _app([
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        allCoursesProvider.overrideWith((ref) => Stream.value([fakeCourse(), hidden])),
        semesterStateProvider.overrideWith((ref) => Stream.value(const SemesterState(semester: 0))),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('반 추가'), findsOneWidget);
    expect(findKr('다음 학기 준비하기'), findsOneWidget);
    expect(find.text('제자대학2학기'), findsOneWidget);
    expect(find.text('숨김'), findsOneWidget);
    await tester.tap(find.byTooltip('더 보기').last);
    await tester.pumpAndSettle();
    expect(find.text('보이기'), findsOneWidget);
    expect(find.text('다음 기수로 복사'), findsOneWidget);
  });

  testWidgets('반 삭제: 사람 기록이 있으면 막고 숨기기 안내, 없으면 확인하고 삭제', (tester) async {
    final db = FakeFirebaseFirestore();
    final repo = CourseRepository(db);
    final doc = db.collection('courses').doc('jedae2');
    await repo.save(fakeCourse());
    await doc.collection('members').doc('u').set({'name': '이순신'});
    await tester.pumpWidget(
      _app([
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        allCoursesProvider.overrideWith((ref) => Stream.value([fakeCourse()])),
        semesterProvider.overrideWith((ref) => Stream.value(0)),
        adminCourseRepositoryProvider.overrideWithValue(repo),
      ]),
    );
    await tester.pumpAndSettle();
    Future<void> tapDelete() async {
      await tester.tap(find.byTooltip('더 보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
    }

    await tapDelete();
    expect(find.text('사람 기록이 있어서 삭제할 수 없어요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect((await doc.get()).exists, isTrue);

    await doc.collection('members').doc('u').delete();
    await tapDelete();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect((await doc.get()).exists, isFalse);
  });
}
