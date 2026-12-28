// 설정 화면: 줄마다 누르면 하던 일을 하는지, 안 정한 상태, 큰 글자·좁은 화면에서 넘치지 않는지
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/admin/logic/admin_providers.dart';
import 'package:coram_deo/features/archive/ui/past_books_screen.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/feedback/ui/feedback_screens.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/settings/ui/settings_screen.dart';
import 'package:coram_deo/features/staff/ui/staff_login_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/kr_finders.dart';

class _User extends Fake implements User {
  _User(this.email);

  @override
  final String email;
  @override
  String get uid => 'staff';
  @override
  bool get isAnonymous => false;
  @override
  String? get displayName => null;
}

Future<void> _pump(
  WidgetTester tester, {
  String name = '홍길동',
  Course? course,
  bool noCourse = false,
  String? email,
  int past = 2,
  bool web = true,
  Size size = const Size(360, 780),
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({if (name.isNotEmpty) 'name': name});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final current = noCourse ? null : course ?? fakeCourse();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentCourseProvider.overrideWith((ref) => Stream.value(current)),
        visibleCoursesProvider.overrideWithValue(AsyncData([?current])),
        pastBooksProvider.overrideWith(
          (ref) => [
            for (var i = 0; i < past; i++) (course: fakeCourse(), record: CourseRecord.empty, justEnded: false),
          ],
        ),
        authStateProvider.overrideWith((ref) => Stream.value(email == null ? null : _User(email))),
      ],
      child: MaterialApp(
        theme: AppTheme.of(AppThemeId.fallback),
        home: SettingsScreen(web: web),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(IconData icon) => find.ancestor(of: find.byIcon(icon), matching: find.byType(InkWell));

Future<void> _tap(WidgetTester tester, IconData icon) async {
  await tester.scrollUntilVisible(find.byIcon(icon), 100, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(icon));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('설명 문장 없이 줄과 지금 값만 보여요', (tester) async {
    await _pump(tester, email: 'staff@gmail.com');
    for (final t in ['홍길동', '제자대학2학기', '기록요령', '지난 출석부', '기록 저장·불러오기', '테마', '홈 화면에 추가', '피드백 보내기', '양육국 로그인']) {
      await tester.scrollUntilVisible(findKr(t), 100, scrollable: find.byType(Scrollable).first);
      expect(findKr(t), findsOneWidget, reason: t);
    }
    expect(findKr('2개'), findsOneWidget);
    expect(findKr('슬레이트'), findsOneWidget);
    expect(find.textContaining('gmail.com'), findsOneWidget);
    expect(findKr('출석·성경·새벽기도 등 적는 방법'), findsNothing);
  });

  testWidgets('이름과 반을 안 정했으면 흐린 색 "이름"·"반", 지난 출석부 수는 0이면 안 보여요', (tester) async {
    await _pump(tester, name: '', noCourse: true, past: 0, web: false);
    final soft = AppThemeId.fallback.palette.inkSoft;
    for (final t in ['이름', '반']) {
      expect(tester.widget<Text>(findKr(t)).style?.color, soft, reason: t);
    }
    expect(find.textContaining('개'), findsNothing);
    expect(findKr('홈 화면에 추가'), findsNothing);
    expect(find.bySemanticsLabel('내 이름 바꾸기, 아직 안 적었어요'), findsOneWidget);
    expect(find.bySemanticsLabel('반 바꾸기, 아직 안 골랐어요'), findsOneWidget);
  });

  testWidgets('줄마다 낭독 항목 하나, 버튼이고 눌러져요', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    for (final label in ['내 이름 바꾸기, 홍길동', '반 바꾸기, 제자대학2학기']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        matchesSemantics(label: label, isButton: true, isFocusable: true, hasTapAction: true, hasFocusAction: true),
        reason: label,
      );
    }
    final past = tester.getSemantics(find.text('2개'));
    expect(past.label, contains('지난 출석부'));
    expect(past.label, contains('2개'));
    handle.dispose();
  });

  testWidgets('줄은 높이 48 이상이고 빈 곳을 눌러도 돼요', (tester) async {
    await _pump(tester);
    final rows = find.byType(InkWell);
    for (var i = 0; i < rows.evaluate().length; i++) {
      expect(tester.getSize(rows.at(i)).height, greaterThanOrEqualTo(48));
    }
    final rect = tester.getRect(_row(LucideIcons.pencil));
    await tester.tapAt(rect.topLeft + const Offset(150, 4));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('이름 줄: 이름 고치기 창에서 저장해요', (tester) async {
    await _pump(tester);
    await _tap(tester, LucideIcons.pencil);
    await tester.enterText(find.byType(TextField), '이순신');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(findKr('이순신'), findsOneWidget);
  });

  for (final (icon, found) in [
    (LucideIcons.arrowLeftRight, () => find.textContaining('출석부에서 이름이 빠져요')),
    (LucideIcons.fileText, () => find.byType(SelectableText)),
    (LucideIcons.history, () => find.byType(PastBooksScreen)),
    (LucideIcons.save, () => find.byType(BottomSheet)),
    (LucideIcons.palette, () => find.text('블러썸')),
    (LucideIcons.squarePlus, () => find.text('앱처럼 아이콘으로 열어요.')),
    (LucideIcons.messageSquare, () => find.byType(FeedbackWriteScreen)),
    (LucideIcons.users, () => find.byType(StaffLoginScreen)),
  ]) {
    testWidgets('줄을 누르면 하던 일을 해요 ($icon)', (tester) async {
      await _pump(tester);
      await _tap(tester, icon);
      expect(found(), findsOneWidget);
    });
  }
}
