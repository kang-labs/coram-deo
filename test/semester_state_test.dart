import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/data/semester_state.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/fake_firestore.dart';

const _path = 'config/app';

void main() {
  SemesterState? read(Map<String, dynamic>? d, {bool cached = false, bool pending = false, bool missing = false}) =>
      SemesterState.of(d, fromCache: cached, pending: pending, knownMissing: missing);

  test('학기 읽기: 문서가 없으면 0학기 훈련 중, 끝낸 학기가 없으면 null(0이 아님)', () {
    final none = read(null)!;
    expect((none.semester, none.endedSemester, none.exists, none.onVacation), (0, null, false, false));
    // 0학기인데 끝낸 학기 칸이 없거나 이상하면 방학이 아니에요
    for (final v in [null, '0', double.nan, true]) {
      final s = read({'semester': 0, 'endedSemester': v})!;
      expect((s.endedSemester, s.onVacation), (null, false), reason: '$v');
    }
    expect(read({'semester': 0})!.onVacation, isFalse);
    expect(read({'semester': 0, 'endedSemester': 0})!.onVacation, isTrue);
    expect(read({'semester': 2, 'endedSemester': 1})!.onVacation, isFalse); // 지난 학기를 끝낸 표시
    expect(read({'semester': 2, 'endedSemester': 2.0})!.onVacation, isTrue);
  });

  test('학기 읽기: 폰에 남은 값과 서버 확인 전', () {
    expect(read(null, cached: true), isNull); // 정말 없는지 몰라요
    expect(read(null, cached: true, missing: true)!.semester, 0); // 없다고 확인한 뒤 연결만 끊김
    expect(read({'semester': 1, 'endedSemester': 1}, cached: true)!.onVacation, isTrue);
    // 새 학기 시작은 서버가 확인할 때까지 모름, 종료는 바로 믿어요
    expect(read({'semester': 2, 'startedAt': null}, pending: true), isNull);
    final at = Timestamp(1, 0);
    final ending = read({'semester': 1, 'startedAt': at, 'endedSemester': 1, 'endedAt': null}, pending: true)!;
    expect((ending.onVacation, ending.endedAt), (true, null));
  });

  test('훈련 중인 반: 지금 학기이고 끝내지 않았을 때만', () {
    const training = SemesterState(semester: 1), vacation = SemesterState(semester: 1, endedSemester: 1);
    expect(
      [
        for (final s in [0, 1, 2]) training.isTraining(s),
      ],
      [false, true, false],
    );
    expect(
      [
        for (final s in [0, 1, 2]) vacation.isTraining(s),
      ],
      [false, false, false],
    );
  });

  test('종료·다시 열기·새 학기: 서버에 쓰는 값', () async {
    final db = FakeFirestore();
    final repo = CourseRepository(db);
    Future<SemesterState> now() async => (await repo.watchSemesterState().first)!;

    // 문서가 없으면 0학기로 만들어요
    await repo.endSemester(await now());
    expect(db.docs[_path]!.keys, unorderedEquals(['semester', 'endedSemester', 'endedAt']));
    expect((db.docs[_path]!['semester'], db.docs[_path]!['endedSemester']), (0, 0));
    expect((await now()).onVacation, isTrue);
    await repo.reopenSemester();
    expect(db.docs[_path], {'semester': 0});
    expect((await now()).onVacation, isFalse);

    // 방학에 새 학기를 시작하면 방학 표시가 남지 않아요
    await repo.endSemester(await now());
    await repo.startSemester([fakeCourse().copyWith(semester: 1, visible: false)], 1);
    expect(db.docs[_path]!.keys, unorderedEquals(['semester', 'startedAt']));
    expect((await now()).onVacation, isFalse);

    // 문서가 있으면 두 값만 바꿔요
    final started = db.docs[_path]!['startedAt'];
    await repo.endSemester(await now());
    expect(db.docs[_path]!['startedAt'], started);
    expect((db.docs[_path]!['semester'], db.docs[_path]!['endedSemester']), (1, 1));
  });

  test('학기 지켜보기: 문서가 없다고 확인한 뒤 연결이 끊겨도 그대로, 인터넷 없이 끝내면 바로 방학', () async {
    final db = FakeFirestore();
    final repo = CourseRepository(db);
    final seen = <SemesterState?>[];
    final sub = repo.watchSemesterState().listen(seen.add);
    await pumpEventQueue();
    expect((seen.last!.exists, seen.last!.fromCache), (false, false));
    db.server = FakeServer.offline;
    expect(
      await CourseRepository.confirmedWithin(repo.endSemester(seen.last!), wait: const Duration(milliseconds: 10)),
      isFalse,
    );
    await pumpEventQueue();
    expect((seen.last!.onVacation, seen.last!.fromCache), (true, true));
    await sub.cancel();
    // 처음부터 오프라인이고 받아 둔 적도 없으면 몰라요
    expect(await CourseRepository(FakeFirestore()..server = FakeServer.offline).watchSemesterState().first, isNull);
  });

  Future<ProviderContainer> container(Stream<SemesterState?> state, {Course? course}) async {
    SharedPreferences.setMockInitialValues({'courseId': 'now', 'name': '홍길동'});
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        semesterStateProvider.overrideWith((ref) => state),
        memberUidProvider.overrideWith((ref) async => 'me'),
        currentCourseProvider.overrideWith((ref) => Stream.value(course)),
        allCoursesProvider.overrideWith((ref) => Stream.value([fakeCourse().copyWith(id: 'now', semester: 1)])),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('방학인지: 처음에는 기다리고, 모르거나 못 읽으면 훈련 중', () async {
    Future<AsyncValue<bool>> of(Stream<SemesterState?> s) async {
      final c = await container(s);
      c.listen(vacationProvider, (_, _) {});
      await pumpEventQueue();
      return c.read(vacationProvider);
    }

    final waiting = StreamController<SemesterState?>();
    addTearDown(waiting.close);
    expect((await of(waiting.stream)).hasValue, isFalse);
    expect((await of(Stream.value(null))).hasValue, isFalse); // 1초까지 기다려요
    expect((await of(Stream.value(const SemesterState(semester: 0, fromCache: true)))).hasValue, isFalse);
    expect((await of(Stream.value(const SemesterState(semester: 0)))).value, isFalse);
    expect((await of(Stream.error('읽기 실패'))).value, isFalse);
    expect((await of(Stream.value(const SemesterState(semester: 0, endedSemester: 0)))).value, isTrue);
  });

  testWidgets('등록 알림을 눌렀을 때: 폰에 남은 값 말고 서버 답을 봐요, 5초까지', (tester) async {
    Future<(bool?, bool)> tap(List<(int, SemesterState)> events, {int seconds = 1}) async {
      final state = StreamController<SemesterState?>();
      final c = await container(state.stream);
      bool? answer;
      confirmedVacation(c).then((v) => answer = v);
      for (final (ms, s) in events) {
        await tester.pump(Duration(milliseconds: ms));
        state.add(s);
      }
      await tester.pump(const Duration(milliseconds: 100));
      final early = answer;
      await tester.pump(Duration(seconds: seconds));
      await tester.pump();
      state.close().ignore();
      return (early, answer ?? false);
    }

    const cached = SemesterState(semester: 0, fromCache: true);
    const ended = SemesterState(semester: 0, endedSemester: 0);
    expect(await tap([(0, cached), (500, ended)]), (true, true)); // 그사이 끝났어요
    expect(await tap([(0, cached), (500, const SemesterState(semester: 0))]), (false, false));
    expect(await tap([(0, cached)], seconds: 5), (null, false)); // 답이 없으면 아는 값으로
    const cachedEnd = SemesterState(semester: 0, endedSemester: 0, fromCache: true);
    expect(await tap([(0, cachedEnd)], seconds: 5), (null, true));
  });

  test('반장 화면: 지정된 사람이라도 지금 학기 훈련 중에만', () async {
    final course = fakeCourse().copyWith(id: 'now', semester: 1, chief: '홍길동', chiefUid: 'me');
    Future<bool> leader(SemesterState? s) async {
      final c = await container(Stream.value(s), course: course);
      c.listen(leaderNamedProvider, (_, _) {});
      await pumpEventQueue();
      return c.read(leaderNamedProvider);
    }

    expect(await leader(const SemesterState(semester: 1)), isTrue);
    expect(await leader(const SemesterState(semester: 1, endedSemester: 1)), isFalse);
    expect(await leader(const SemesterState(semester: 2)), isFalse);
    expect(await leader(null), isTrue); // 모르면 서버 규칙에 맡겨요
  });

  test('지난 출석부: 방학에는 방금 마친 반이 맨 앞에', () async {
    Future<List<(String, bool)>> books(SemesterState s) async {
      final c = await container(Stream.value(s));
      final store = c.read(localStoreProvider);
      await store.saveRecord('now', CourseRecord.empty.withValue(1, 'qt', 'main', 4));
      await store.saveRecord('newer', CourseRecord.empty.withValue(1, 'qt', 'main', 4));
      await store.saveSnapshot(fakeCourse().copyWith(id: 'newer', semester: 9));
      c.listen(pastBooksProvider, (_, _) {});
      await pumpEventQueue();
      return [for (final b in c.read(pastBooksProvider)) (b.course.id, b.justEnded)];
    }

    expect(await books(const SemesterState(semester: 1)), [('newer', false)]);
    expect(await books(const SemesterState(semester: 1, endedSemester: 1)), [('now', true), ('newer', false)]);
  });

  test('시험용 저장소도 실제 저장소와 같은 자리를 읽어요', () async {
    final c = ProviderContainer(
      overrides: [
        firestoreProvider.overrideWithValue(
          FakeFirestore({
            _path: {'semester': 3, 'endedSemester': 3},
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    expect((await c.read(semesterStateProvider.future))!.onVacation, isTrue);
    expect(await c.read(semesterProvider.future), 3);
  });
}
