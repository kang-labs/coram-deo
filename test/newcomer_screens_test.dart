// 새 사람 확인 화면: 새로 들어온 사람 창, 같은 이름 창, 이름 바꾸기, 글자 고르기 창, 느낌표
import 'dart:async';

import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/newcomer/data/roll_repository.dart';
import 'package:coram_deo/features/newcomer/logic/newcomer_providers.dart';
import 'package:coram_deo/features/newcomer/logic/roll_providers.dart';
import 'package:coram_deo/features/newcomer/ui/letter_dialog.dart';
import 'package:coram_deo/features/newcomer/ui/newcomer_sheet.dart';
import 'package:coram_deo/features/newcomer/ui/out_people.dart';
import 'package:coram_deo/features/newcomer/ui/waiting_icon.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/roster/data/name_letters.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/roster/ui/member_sheet.dart';
import 'package:coram_deo/features/staff/logic/class_book.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/home/ui/home_shell.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/fake_server.dart';
import 'helpers/kr_finders.dart';

final _course = fakeCourse().copyWith(id: 'a', name: '양육A반');
final _rec = CourseRecord.empty.withValue(1, 'attend', 'att', 'o');

/// 진짜 저장소에 가짜 서버를 이은 화면
class _Screen {
  _Screen(this.tester);

  final WidgetTester tester;
  final db = FakeServerDb();
  late final roster = RosterRepository(db);
  late ProviderContainer container;

  Future<void> up(String uid, String name) => roster.upload('a', uid, name, _rec);

  Future<void> rollOn(List<String> uids) => db.doc('roll/ok').set({
    'uids': {for (final u in uids) u: 1},
  });

  Future<Set<String>> get roll async =>
      ((await db.doc('roll/ok').get()).data()!['uids'] as Map).keys.cast<String>().toSet();

  Future<Map<String, String>> get names async => {for (final m in await roster.fetchDocs('a')) m.uid: m.name};

  Future<void> show(void Function(BuildContext) open, {List<Override> overrides = const []}) async {
    await CourseRepository(db).save(_course);
    SharedPreferences.setMockInitialValues({'courseId': 'a', 'name': '김철수'});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        firestoreProvider.overrideWithValue(db),
        adminFirestoreProvider.overrideWithValue(db),
        adminRosterRepositoryProvider.overrideWithValue(roster),
        isManagerProvider.overrideWithValue(true),
        managerNameProvider.overrideWithValue('김국원'),
        visibleCoursesProvider.overrideWithValue(AsyncData([_course])),
        allCoursesProvider.overrideWith((ref) => Stream.value([_course])),
        rollProvider.overrideWith((ref) => RollRepository(db).watch()),
        outPeopleProvider.overrideWith((ref) => RollRepository(db).watchOut()),
        newcomersProvider.overrideWith((ref) async {
          final roll = await ref.watch(rollProvider.future);
          ref.watch(classDataProvider('a'));
          return newcomersOf(_course, await roster.fetchDocs('a'), roll);
        }),
        classDataProvider.overrideWith((ref, cid) => throw StateError('안 써요')),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.of(AppThemeId.fallback),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(onPressed: () => open(context), child: const Text('열기')),
            ),
          ),
        ),
      ),
    );
    await tap(find.text('열기'));
  }

  /// 글자를 고른 직후 단추가 잠깐 안 눌리는 시간
  Future<void> settle() => tester.pump(const Duration(milliseconds: 500));

  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
}

/// 폰에서는 목록이 먼저 바뀌고, 서버 확인은 [server]가 끝나야 와요
class _SlowRoll extends RollRepository {
  _SlowRoll(super.db);

  final server = Completer<void>();

  @override
  Future<void> confirm(Iterable<String> uids) async {
    await super.confirm(uids);
    await server.future;
  }
}

void main() {
  group('새로 들어온 사람 창', () {
    testWidgets('한 명씩 확인하고 그 자리에서 되돌리기, 모두 확인은 같은 이름을 빼고', (tester) async {
      final s = _Screen(tester);
      await s.up('real', '김철수');
      await s.up('new', '김철수');
      await s.up('p', '박하늘');
      await s.up('q', '이새롬');
      await s.rollOn(['real']);
      await s.show(showNewcomerSheet);
      expect(findKr('새로 들어온 사람 3명'), findsOneWidget);
      expect(findKr('누군지 보기'), findsOneWidget);
      expect(findKr('모두 확인 (2명)'), findsOneWidget);

      await s.tap(find.text('확인').first);
      expect(await s.roll, {'real', 'p'});
      expect(findKr('확인했어요'), findsOneWidget);
      await s.tap(find.text('실행 취소'));
      expect(await s.roll, {'real'});

      await s.tap(findKr('모두 확인 (2명)'));
      expect(await s.roll, {'real', 'p', 'q'});
      expect(findKr('2명을 확인했어요.'), findsOneWidget);
      await s.tap(find.text('실행 취소'));
      expect(await s.roll, {'real'});
    });

    testWidgets('서버 확인을 기다리는 동안에도 줄이 안 움직임', (tester) async {
      final s = _Screen(tester);
      await s.up('p', '박하늘');
      await s.up('q', '이새롬');
      await s.rollOn(['x']);
      final roll = _SlowRoll(s.db);
      await s.show(showNewcomerSheet, overrides: [rollRepositoryProvider.overrideWithValue(roll)]);
      final before = tester.getTopLeft(findKrContaining('이새롬'));
      await tester.tap(find.text('확인').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(s.container.read(newcomersProvider).valueOrNull, hasLength(1));
      expect(findKrContaining('박하늘'), findsOneWidget);
      expect(tester.getTopLeft(findKrContaining('이새롬')), before);
      roll.server.complete();
      await tester.pumpAndSettle();
      expect(findKr('확인했어요'), findsOneWidget);
      expect(tester.getTopLeft(findKrContaining('이새롬')), before);
    });

    testWidgets('내보내기는 한 번 묻고, 내보낸 사람에서 되돌리기', (tester) async {
      final s = _Screen(tester);
      await s.up('p', '박하늘');
      await s.up('q', '이새롬');
      await s.rollOn(['x']);
      await s.show(showNewcomerSheet);
      await s.tap(find.text('내보내기').first);
      expect(findKr('박하늘 님을 내보낼까요?'), findsOneWidget);
      await s.tap(findKr('내보내기').last);
      expect(await s.names, {'q': '이새롬'});
      expect(findKr('내보냈어요'), findsOneWidget);
      await s.tap(findKr('내보낸 사람 1명'));
      await s.tap(find.text('되돌리기'));
      expect(await s.names, {'p': '박하늘', 'q': '이새롬'});
      expect(await s.roll, {'x'});
      // 되돌린 사람은 다시 확인할 수 있어요
      expect(find.text('확인'), findsNWidgets(2));
    });

    testWidgets('불러오지 못했을 때, 인터넷이 없을 때, 아무도 없을 때', (tester) async {
      final failed = _Screen(tester);
      await failed.show(
        showNewcomerSheet,
        overrides: [newcomersProvider.overrideWith((ref) async => throw StateError('실패'))],
      );
      expect(findKr('명단을 불러오지 못했어요'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);

      final empty = _Screen(tester);
      await empty.show(showNewcomerSheet, overrides: [newcomersProvider.overrideWith((ref) async => const [])]);
      expect(findKr('기다리는 사람이 없어요.'), findsOneWidget);

      final offline = _Screen(tester);
      await offline.up('p', '박하늘');
      await offline.rollOn(['x']);
      await offline.show(
        showNewcomerSheet,
        overrides: [staffOfflineProvider.overrideWith((ref) => Stream.value(true))],
      );
      expect(findKr('인터넷이 연결되면 할 수 있어요.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '확인')).enabled, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    });
  });

  group('같은 이름', () {
    Future<_Screen> open(WidgetTester tester) async {
      final s = _Screen(tester);
      await s.up('old', '김철수');
      await s.up('new', '김철수');
      await s.rollOn(['old']);
      await s.show(showNewcomerSheet);
      await s.tap(find.text('누군지 보기'));
      expect(findKr('이름이 같아요'), findsOneWidget);
      return s;
    }

    testWidgets('다른 사람: 확인하고 두 폰에 묻기, 실행 취소', (tester) async {
      final s = await open(tester);
      await s.tap(findKr('다른 사람이에요'));
      expect(await s.roll, {'old', 'new'});
      final id = NameLetters.idOf('김철수');
      expect((await NameLetterRepository(s.db).fetch('a', id)).picks, {'old': '', 'new': ''});
      await s.tap(find.text('실행 취소'));
      expect(await s.roll, {'old'});
      expect((await NameLetterRepository(s.db).fetch('a', id)).picks, isEmpty);
    });

    testWidgets('같은 사람: 한 번 묻고 기록을 새 폰으로', (tester) async {
      final s = await open(tester);
      await s.tap(findKr('같은 사람이에요'));
      expect(findKr('기록을 새 폰으로 옮겨요'), findsOneWidget);
      await s.tap(findKr('옮기기'));
      expect(await s.names, {'new': '김철수'});
      expect((await s.roll).contains('new'), isTrue);
      // 아무에게도 안 물어요
      expect((await s.db.doc('courses/a/names/${NameLetters.idOf('김철수')}').get()).exists, isFalse);
    });

    testWidgets('이름을 직접 정하기: A, B가 미리 적혀 있고 똑같으면 막음', (tester) async {
      final s = await open(tester);
      await s.tap(findKr('이름을 직접 정하기'));
      await tester.enterText(find.byType(TextField).last, '김철수A');
      await s.tap(find.text('저장'));
      expect(await s.names, {'old': '김철수', 'new': '김철수'});
      await tester.enterText(find.byType(TextField).last, '김철수B');
      await s.tap(find.text('저장'));
      expect(await s.names, {'old': '김철수A', 'new': '김철수B'});
      expect(await s.roll, {'old', 'new'});
      await s.tap(find.text('실행 취소'));
      expect(await s.names, {'old': '김철수', 'new': '김철수'});
      expect(await s.roll, {'old'});
    });

    testWidgets('그사이 예전 폰이 빠졌으면 까닭을 알리고 명단도 다시 읽음', (tester) async {
      final s = await open(tester);
      expect(s.container.read(newcomersProvider).valueOrNull!.single.same, isNotEmpty);
      await s.db.doc('courses/a/members/old').delete();
      await s.tap(findKr('다른 사람이에요'));
      expect(findKr(ScreenOutdated.message), findsOneWidget);
      expect(s.container.read(newcomersProvider).valueOrNull!.single.same, isEmpty);
    });

    testWidgets('뒤로 가기는 창을 닫지 않고 목록으로', (tester) async {
      final s = await open(tester);
      await s.tap(find.byTooltip('뒤로'));
      expect(findKr('새로 들어온 사람 1명'), findsOneWidget);
    });
  });

  testWidgets('사람 창에서 이름 바꾸기: 남이 쓰는 글자를 누르면 서로 바꾸고 되돌리기', (tester) async {
    final s = _Screen(tester);
    await s.up('p', '김철수A');
    await s.up('q', '김철수B');
    final docs = await s.roster.fetchDocs('a');
    await s.show((context) => showMemberSheet(context, _course, docs.firstWhere((d) => d.uid == 'p'), docs));
    await s.tap(findKr('이름 바꾸기'));
    await s.tap(findKr('김철수B'));
    expect(findKr('김철수A → 김철수B'), findsOneWidget);
    await s.tap(find.text('바꾸기'));
    expect(await s.names, {'p': '김철수B', 'q': '김철수A'});
    expect(findKr('두 사람 이름을 바꿨어요.'), findsOneWidget);
    await s.tap(find.text('실행 취소'));
    expect(await s.names, {'p': '김철수A', 'q': '김철수B'});
  });

  testWidgets('같은 이름의 예전 기록: 지울 때와 이름 바꿀 때 그대로라고 알려 줌', (tester) async {
    final s = _Screen(tester);
    await s.up('old', '김철수');
    await s.up('new', '김철수');
    final docs = await s.roster.fetchDocs('a');
    final shown = docs.firstWhere((d) => d.uid == 'new').withOlder([docs.firstWhere((d) => d.uid == 'old')]);
    await s.show((context) => showMemberSheet(context, _course, shown, [shown]));
    await s.tap(findKr('이름 바꾸기'));
    expect(findKr('같은 이름의 예전 기록 1개는 그대로예요.'), findsOneWidget);
    await s.tap(find.byTooltip('뒤로'));
    await s.tap(findKr('출석부에서 지우기'));
    expect(findKrContaining('같은 이름의 예전 기록 1개는 남아요.'), findsOneWidget);
  });

  group('글자 고르는 창', () {
    Future<(_Screen, LetterQuestion)> ask(WidgetTester tester) async {
      final s = _Screen(tester);
      await s.up('p', '김철수');
      await s.up('q', '김철수');
      final docs = await s.roster.fetchDocs('a');
      await s.roster.askLetters('a', [for (final d in docs) d.uid]);
      return (s, (cid: 'a', id: NameLetters.idOf('김철수'), uid: 'p', name: '김철수', used: {'A'}));
    }

    testWidgets('쓰는 글자는 못 누르고, 다시 고르기와 맞아요', (tester) async {
      final (s, q) = await ask(tester);
      await s.show((context) => showLetterDialog(context, q));
      expect(findKr('이미 있어요'), findsOneWidget);
      await tester.tap(findKr('김철수A'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(findKr('맞으세요?'), findsNothing);
      await s.tap(findKr('김철수C'));
      await s.settle();
      await s.tap(findKr('다시 고르기'));
      await s.tap(findKr('김철수B'));
      expect(findKr('맞으세요?'), findsOneWidget);
      await s.settle();
      await s.tap(findKr('맞아요'));
      expect(s.container.read(myNameProvider), '김철수B');
      expect((await NameLetterRepository(s.db).fetch('a', q.id)).picks['p'], 'B');
    });

    testWidgets('글자를 빠르게 두 번 눌러도 맞아요가 안 눌림', (tester) async {
      final (s, q) = await ask(tester);
      await s.show((context) => showLetterDialog(context, q));
      await tester.tap(findKr('김철수B'));
      await tester.pump();
      await tester.tap(findKr('맞아요'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(findKr('맞으세요?'), findsOneWidget);
      expect((await NameLetterRepository(s.db).fetch('a', q.id)).picks['p'], '');
      await tester.pump(const Duration(milliseconds: 500));
      await s.tap(findKr('맞아요'));
      expect(s.container.read(myNameProvider), '김철수B');
    });

    testWidgets('그사이 다른 분이 골랐으면 다시 고르기', (tester) async {
      final (s, q) = await ask(tester);
      await s.show((context) => showLetterDialog(context, q));
      await s.tap(findKr('김철수B'));
      await NameLetterRepository(s.db).pick('a', q.id, 'q', 'B');
      await s.settle();
      await s.tap(findKr('맞아요'));
      expect(findKr('방금 다른 분이 골랐어요. 다시 골라 주세요.'), findsOneWidget);
      expect(findKr('이미 있어요'), findsNWidgets(2));
      expect(s.container.read(myNameProvider), '김철수');
    });
  });

  group('앱을 켤 때', () {
    setUpAll(() async {
      setupFirebaseCoreMocks();
      await Firebase.initializeApp();
    });

    /// 훈련생 p의 앱을 켜요
    Future<ProviderContainer> start(
      WidgetTester tester,
      FakeServerDb db,
      String name, {
      List<Override> overrides = const [],
    }) async {
      SharedPreferences.setMockInitialValues({'courseId': 'a', 'name': name});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          firestoreProvider.overrideWithValue(db),
          memberUidProvider.overrideWith((ref) async => 'p'),
          isManagerProvider.overrideWithValue(false),
          waitingProvider.overrideWith((ref) async => false),
          semesterStateProvider.overrideWith((ref) => Stream.value(const SemesterState(semester: 0))),
          allCoursesProvider.overrideWith((ref) => Stream.value([_course])),
          currentCourseProvider.overrideWith((ref) => Stream.value(_course)),
          ...overrides,
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(key: UniqueKey(), theme: AppTheme.of(AppThemeId.fallback), home: const HomeShell()),
        ),
      );
      await tester.pumpAndSettle();
      return c;
    }

    Future<void> stop(WidgetTester tester, ProviderContainer c) async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump(const Duration(milliseconds: 1));
    }

    Future<FakeServerDb> asked() async {
      final db = FakeServerDb();
      await CourseRepository(db).save(_course);
      final roster = RosterRepository(db);
      await roster.upload('a', 'p', '김철수', _rec);
      await roster.upload('a', 'q', '김철수', _rec);
      await roster.askLetters('a', ['p', 'q']);
      return db;
    }

    testWidgets('한 번만 묻고, 그냥 닫으면 다음에 켤 때 다시 물음. 고르면 알림 한 번', (tester) async {
      final db = await asked();
      var c = await start(tester, db, '김철수');
      expect(findKr('어느 쪽이세요?'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(findKr('어느 쪽이세요?'), findsNothing);
      c.invalidate(myNameTodoProvider);
      await tester.pumpAndSettle();
      expect(findKr('어느 쪽이세요?'), findsNothing);
      expect(c.read(myNameProvider), '김철수');
      await stop(tester, c);

      c = await start(tester, db, '김철수');
      await tester.tap(findKr('김철수B'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(findKr('맞아요'));
      await tester.pumpAndSettle();
      expect(c.read(myNameProvider), '김철수B');
      expect(findKr('김철수B(으)로 바꿨어요.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(HomeShell))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(findKr('김철수B(으)로 바꿨어요.'), findsNothing);
      await stop(tester, c);

      c = await start(tester, db, '김철수B');
      expect(findKr('어느 쪽이세요?'), findsNothing);
      await stop(tester, c);
    });

    testWidgets('직접 정한 김철수A를 되돌리고 다른 사람이라고 한 뒤 A를 고르면 김철수A로 끝, 알림 한 번', (tester) async {
      final db = FakeServerDb();
      await CourseRepository(db).save(_course);
      final roster = RosterRepository(db);
      await roster.upload('a', 'p', '김철수', _rec);
      await roster.upload('a', 'q', '김철수', _rec);
      final docs = await roster.fetchDocs('a');
      final back = await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'p'): '김철수A'});
      await roster.rename('a', back.docs, back.names);
      await roster.askLetters('a', ['p', 'q']);
      final c = await start(tester, db, '김철수');
      final names = <String>[];
      c.listen(myNameProvider, (_, n) => names.add(n));
      await tester.tap(findKr('김철수A'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(findKr('맞아요'));
      await tester.pumpAndSettle();
      expect(names, ['김철수A']);
      expect(findKr('김철수A(으)로 바꿨어요.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(HomeShell))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await stop(tester, c);
    });

    testWidgets('서버 값이 꼬여도 앱을 켠 동안 이름은 다섯 번까지만 바뀜', (tester) async {
      final names = <String>[];
      final c = await start(
        tester,
        await asked(),
        '김철수',
        overrides: [
          myNameTodoProvider.overrideWith((ref) async {
            names.add(ref.watch(myNameProvider));
            return (name: names.last == '김철수' ? '김철수A' : '김철수', ask: null);
          }),
        ],
      );
      expect(names, hasLength(6));
      await stop(tester, c);
    });

    for (final name in ['김철수', '김철수C']) {
      testWidgets('이미 A를 골랐는데 폰 이름이 $name이면 A로. 알림은 한 번', (tester) async {
        final db = await asked();
        await NameLetterRepository(db).pick('a', NameLetters.idOf('김철수'), 'p', 'A');
        final c = await start(tester, db, name);
        expect(c.read(myNameProvider), '김철수A');
        expect(findKr('어느 쪽이세요?'), findsNothing);
        expect(findKr('김철수A(으)로 바꿨어요.'), findsOneWidget);
        ScaffoldMessenger.of(tester.element(find.byType(HomeShell))).removeCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(findKr('김철수A(으)로 바꿨어요.'), findsNothing);
        await stop(tester, c);
      });
    }

    testWidgets('창이 떠 있을 때 앱 화면이 사라져도 오류 없음', (tester) async {
      final c = await start(tester, await asked(), '김철수');
      final dialog = tester.element(findKr('어느 쪽이세요?'));
      final navigator = Navigator.of(dialog, rootNavigator: true);
      final home = ModalRoute.of(tester.element(find.byType(HomeShell, skipOffstage: false)))!;
      navigator.removeRoute(home);
      await tester.pump();
      navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await stop(tester, c);
    });
  });

  testWidgets('느낌표: 기다리는 폰에만 보이고, 누르면 말풍선', (tester) async {
    for (final waiting in [false, true]) {
      final s = _Screen(tester);
      await s.show(
        (context) => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(appBar: AppBar(actions: const [WaitingIcon(), SizedBox(width: 48)])),
          ),
        ),
        overrides: [
          waitingProvider.overrideWith((ref) async => waiting),
          memberUidProvider.overrideWith((ref) async => 'p'),
        ],
      );
      expect(find.byTooltip('출석부 안내'), waiting ? findsOneWidget : findsNothing);
      if (!waiting) continue;
      s.container.listen(memberUidProvider, (_, _) {});
      await tester.pumpAndSettle();
      await s.tap(find.byTooltip('출석부 안내'));
      expect(findKr('양육국이 확인하면 출석부에 올라가요'), findsOneWidget);
      expect(findKrContaining('내 폰 코드'), findsOneWidget);
    }
  });

  testWidgets('내보낸 사람 창: 되돌리면 창이 닫히고 알림', (tester) async {
    final s = _Screen(tester);
    await s.up('p', '박하늘');
    await s.rollOn(['x']);
    await s.roster.expel('a', (await s.roster.fetchDocs('a')).single, '김국원');
    await s.show(showOutPeopleSheet);
    await s.tap(find.text('되돌리기'));
    expect(findKr('박하늘 님을 되돌렸어요.'), findsOneWidget);
    expect(await s.names, {'p': '박하늘'});
  });
}
