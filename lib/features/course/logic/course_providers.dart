import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/models/course.dart';
import '../../record/data/course_record.dart';
import '../../record/logic/record_providers.dart';
import '../data/course_repository.dart';
import '../data/semester_state.dart';

final courseRepositoryProvider = Provider<CourseRepository>((ref) => CourseRepository(ref.watch(firestoreProvider)));

/// 관리자·양육국이 쓰기에 쓰는 저장소
final adminCourseRepositoryProvider = Provider<CourseRepository>(
  (ref) => CourseRepository(ref.watch(adminFirestoreProvider)),
);

/// 모든 반 (관리자 화면용, 숨긴 반·지난 학기 포함)
final allCoursesProvider = StreamProvider<List<Course>>((ref) => ref.watch(courseRepositoryProvider).watchAll());

/// 지금 학기 번호 (관리자가 '새 학기 시작하기'를 누를 때마다 1씩 올라가요). 아직 모르면 null.
final semesterProvider = StreamProvider<int?>((ref) => ref.watch(courseRepositoryProvider).watchSemester());

/// 지금 학기와 방학 여부. 아직 모르면 null.
final semesterStateProvider = StreamProvider<SemesterState?>(
  (ref) => ref.watch(courseRepositoryProvider).watchSemesterState(),
);

/// 앱을 열 때 서버 답을 기다리는 시간. 지나면 폰에 남은 값으로 시작해요(인터넷이 없어도 오래 안 멈추게).
const vacationWait = Duration(seconds: 1);

/// 지금 방학인지. 처음에는 loading이고, 끝내 모르면(오프라인·오류) 훈련 중으로 봐요(전과 같게).
final vacationProvider = NotifierProvider<VacationController, AsyncValue<bool>>(VacationController.new);

/// 폰에 남은 값이 '훈련 중'이면 그사이 끝났을 수 있어서, 서버 답을 [vacationWait]까지만 기다려요
/// (체크 화면이 먼저 보였다가 방학으로 바뀌지 않게). 한 번 정해진 뒤에는 loading으로 돌아가지 않아요.
class VacationController extends Notifier<AsyncValue<bool>> {
  @override
  AsyncValue<bool> build() {
    var decided = false;
    Timer? timer;
    AsyncValue<bool> read() {
      final async = ref.read(semesterStateProvider);
      final now = async.valueOrNull;
      final vacation = now?.onVacation ?? false;
      decided = decided || vacation || async.hasError || (now != null && !now.fromCache);
      if (!decided) return const AsyncLoading();
      timer?.cancel();
      return AsyncData(vacation);
    }

    ref.listen(semesterStateProvider, (_, _) => state = read());
    final first = read();
    if (!decided) {
      timer = Timer(vacationWait, () {
        decided = true;
        state = read();
      });
    }
    ref.onDispose(() => timer?.cancel());
    return first;
  }
}

/// 서버가 확인해 준 방학 여부 (알림을 눌러 앱이 막 켜졌을 때). [limit]까지 답이 없으면 지금 아는 값, 모르면 false.
Future<bool> confirmedVacation(ProviderContainer container, {Duration limit = const Duration(seconds: 5)}) async {
  final answer = Completer<void>();
  final sub = container.listen(semesterStateProvider, (_, s) {
    final sure = s.hasError || s.valueOrNull?.fromCache == false;
    if (sure && !answer.isCompleted) answer.complete();
  }, fireImmediately: true);
  await answer.future.timeout(limit, onTimeout: () {});
  final vacation = sub.read().valueOrNull?.onVacation ?? false;
  sub.close();
  return vacation;
}

final _adminSemesterStateProvider = StreamProvider.autoDispose<SemesterState?>(
  (ref) => ref.watch(adminCourseRepositoryProvider).watchSemesterState(),
);

/// 양육국 화면이 보는 학기. 쓰기에 쓰는 저장소를 봐서, 인터넷 없이 끝내거나 다시 열어도 화면이 바로 바뀌어요.
/// 그 저장소가 '아직 모름'(null)이라고 하면 그대로 null이에요: 인터넷 없이 새 학기를 시작한 뒤에
/// 지난 학기 카드가 남아 종료를 누르는 일이 없게. 아직 답이 없거나 못 읽을 때만 훈련생 쪽 값을 빌려요.
final staffSemesterProvider = Provider.autoDispose<SemesterState?>((ref) {
  final admin = ref.watch(_adminSemesterStateProvider);
  return admin.hasValue && !admin.hasError ? admin.requireValue : ref.watch(semesterStateProvider).valueOrNull;
});

/// 양육국 쪽이 학기를 '아직 모름'이라고 답했는지 (인터넷 없이 새 학기를 시작한 뒤 등).
/// 이때 학기 번호로 새 반을 만들면 지난 학기 반이 될 수 있어서 막아요. 아직 답이 없거나 오류면 false.
final staffSemesterUnknownProvider = Provider.autoDispose<bool>((ref) {
  final admin = ref.watch(_adminSemesterStateProvider);
  return admin.hasValue && !admin.hasError && admin.requireValue == null;
});

/// 고를 수 있는 반: 지금 학기 + 보이기 켠 것만.
/// 학기 번호를 처음 받는 중이면 기다리고, 끝내 모르면(오프라인·오류) 보이기만 봐요(예전 앱과 같게).
final visibleCoursesProvider = Provider<AsyncValue<List<Course>>>((ref) {
  final sem = ref.watch(semesterProvider);
  if (sem.isLoading && !sem.hasValue) return const AsyncLoading();
  final semester = sem.valueOrNull;
  return ref
      .watch(allCoursesProvider)
      .whenData(
        (list) => [
          for (final c in list)
            if (c.visible && (semester == null || c.semester == semester)) c,
        ],
      );
});

/// 고른 반이 지난 학기 반인지 (관리자가 새 학기를 시작했으면 true → 반 고르기부터 다시).
/// 반 문서의 학기는 바뀌지 않으므로, 늦게 업데이트한 폰도 이걸로 알아차려요.
final selectedCourseOutdatedProvider = Provider<bool>((ref) {
  final semester = ref.watch(semesterProvider).valueOrNull;
  final course = ref.watch(currentCourseProvider).valueOrNull;
  return semester != null && course != null && course.semester < semester;
});

/// 지금 고른 반. 고른 반이 없거나 지워졌으면 null.
/// 받을 때마다 폰에 사본을 남겨서, 나중에 지난 출석부로 볼 수 있게 해요.
/// 서버 답이 오기 전에는 그 사본을 먼저 보여 줘요(인터넷이 느려도 '반을 찾을 수 없어요'가 안 나오게).
final currentCourseProvider = StreamProvider<Course?>((ref) async* {
  final id = ref.watch(selectedCourseIdProvider);
  final store = ref.watch(localStoreProvider);
  final repo = ref.watch(courseRepositoryProvider);
  if (id == null) {
    yield null;
    return;
  }
  if (store.snapshot(id) case final saved?) yield saved;
  yield* repo.watch(id).map((c) {
    if (c != null) store.saveSnapshot(c);
    return c;
  });
});

/// 지난 출석부 한 권 (반 사본 + 내 기록). justEnded = 방학이라 방금 마친 지금 반.
typedef PastBook = ({Course course, CourseRecord record, bool justEnded});

/// 지난 출석부: 기록이 있는 반 중 지금 반이 아닌 것. 방학에는 지금 반도 맨 앞에 넣어요. 그다음은 최근 학기·기수 먼저.
/// 사본이 없는 예전 기록은 서버에 반이 남아 있으면 그걸로 보여요.
final pastBooksProvider = Provider.autoDispose<List<PastBook>>((ref) {
  final store = ref.watch(localStoreProvider);
  final current = ref.watch(selectedCourseIdProvider);
  final server = {for (final c in ref.watch(allCoursesProvider).valueOrNull ?? const <Course>[]) c.id: c};
  final vacation = ref.watch(vacationProvider).valueOrNull ?? false;
  final books = <PastBook>[
    for (final id in store.recordCourseIds())
      if (id != current)
        if (store.snapshot(id) ?? server[id] case final course?)
          (course: course, record: store.fixes(id).applyTo(store.record(id)).withNa(course), justEnded: false),
  ];
  if (vacation && current != null) {
    // 양육국이 채워 준 칸만 있어도 보여요. 비었는지는 '해당 없음'을 겹치기 전에 봐요.
    final record = store.fixes(current).applyTo(ref.watch(courseRecordProvider));
    if (!record.isEmpty) {
      if (store.snapshot(current) ?? server[current] case final course?) {
        books.add((course: course, record: record.withNa(course), justEnded: true));
      }
    }
  }
  books.sort((a, b) {
    if (a.justEnded != b.justEnded) return a.justEnded ? -1 : 1;
    final s = b.course.semester.compareTo(a.course.semester);
    return s != 0 ? s : b.course.cohort.compareTo(a.course.cohort);
  });
  return books;
});
