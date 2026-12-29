import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_template.dart';
import '../../course/logic/course_providers.dart';
import '../../newcomer/logic/roll_providers.dart';
import '../../roster/data/roster_repository.dart';
import '../../roster/logic/roster_providers.dart';
import '../../score/data/score_repository.dart';
import '../../score/logic/score_math.dart';
import 'staff_providers.dart';

/// 반 하나의 점수 자료 (양육국만 읽어요): 과정 틀, 사람별로 바꾼 주 총점, 주차별 검토
typedef ClassScores = ({CourseTemplate template, Map<String, Map<int, ScoreChange>> changes, Map<int, Review> reviews});

/// 반 하나를 통째로 (현황·출석부·엑셀)
typedef ClassBook = ({Course course, List<Member> members, ClassScores scores});

extension ClassBookScore on ClassBook {
  WeekScore week(Member m, int week, DateTime today) =>
      countWeek(course, scores.template, m.shownIn(course), week, today);

  ScoreChange? change(Member m, int week) => scores.changes[m.uid]?[week];

  /// 그 주 총점: 양육국이 바꿨으면 그 점수, 아니면 계산한 점수. 특별과제 점수는 언제나 더해요.
  int total(Member m, int week, DateTime today) {
    final s = this.week(m, week, today);
    return (change(m, week)?.score ?? s.counted) + s.plus;
  }

  /// 누적: 모든 주 총점의 합
  int sum(Member m, DateTime today) {
    var n = 0;
    for (var w = 1; w <= course.weeks.length; w++) {
      n += total(m, w, today);
    }
    return n;
  }

  /// 같은 이름이 둘 이상인 사람 수 ('같은 사람인가요?'를 물어볼 수)
  int get sameNames => members.where((m) => m.older.isNotEmpty).length;

  /// 그 주 사람별 총점 (검토할 때 저장하고, 나중에 달라졌는지 비교해요)
  Map<String, int> totals(int week, DateTime today) => {for (final m in members) m.uid: total(m, week, today)};
}

final scoreRepositoryProvider = Provider<ScoreRepository>((ref) => ScoreRepository(ref.watch(adminFirestoreProvider)));

/// 저장한 과정 틀 (과정 id → 틀)
final templatesProvider = StreamProvider<Map<String, CourseTemplate>>((ref) {
  // 로그아웃하면 구독이 끊겨서, 다시 로그인할 때 새로 받아요
  ref.watch(isManagerProvider);
  return ref.watch(scoreRepositoryProvider).watchTemplates();
});

/// 반 하나의 사람(확인 전인 사람까지, 안 나눈 문서)·바꾼 총점·검토. 실시간 구독 대신 한 번만 읽어요(무료 사용량).
/// 새로 읽기는 invalidate: 반 하나만 고쳤으면 그 반만, 당겨서 새로 고칠 때는 전부.
final classDataProvider =
    FutureProvider.family<
      ({List<Member> docs, Map<String, Map<int, ScoreChange>> changes, Map<int, Review> reviews}),
      String
    >((ref, cid) async {
      // 로그아웃했다 다시 들어오면 새로 읽어요
      ref.watch(isManagerProvider);
      final repo = ref.watch(scoreRepositoryProvider);
      final (docs, changes, reviews) = await (
        ref.watch(adminRosterRepositoryProvider).fetchDocs(cid),
        repo.fetchChanges(cid),
        repo.fetchReviews(cid),
      ).wait;
      return (docs: docs, changes: changes, reviews: reviews);
    });

/// 지금 학기 모든 반
final classBooksProvider = FutureProvider.autoDispose<List<ClassBook>>((ref) async {
  final (_, _, templates, roll) = await (
    ref.watch(allCoursesProvider.future),
    ref.watch(semesterProvider.future),
    ref.watch(templatesProvider.future),
    ref.watch(rollProvider.future),
  ).wait;
  final courses = ref.watch(visibleCoursesProvider).requireValue;
  return Future.wait([
    for (final c in courses)
      () async {
        final (:docs, :changes, :reviews) = await ref.watch(classDataProvider(c.id).future);
        final template = templates[CourseTemplate.idOf(c)] ?? CourseTemplate.standard;
        final members = splitByRoll(docs, roll).members;
        return (course: c, members: members, scores: (template: template, changes: changes, reviews: reviews));
      }(),
  ]);
});

final _changesProvider = StreamProvider.autoDispose.family<Map<String, Map<int, ScoreChange>>, String>(
  (ref, cid) => ref.watch(scoreRepositoryProvider).watchChanges(cid),
);

final _reviewsProvider = StreamProvider.autoDispose.family<Map<int, Review>, String>(
  (ref, cid) => ref.watch(scoreRepositoryProvider).watchReviews(cid),
);

/// 출석부를 열어 둔 반의 점수 자료 (실시간). 키는 (반 id, 틀 id). 받는 중에는 loading, 못 읽었으면 error.
final classScoresProvider = Provider.autoDispose.family<AsyncValue<ClassScores>, (String, String)>((ref, key) {
  final (cid, templateId) = key;
  final templates = ref.watch(templatesProvider);
  final changes = ref.watch(_changesProvider(cid));
  final reviews = ref.watch(_reviewsProvider(cid));
  for (final a in [templates, changes, reviews]) {
    if (!a.hasValue) return a.hasError ? AsyncError(a.error!, a.stackTrace!) : const AsyncLoading();
  }
  return AsyncData((
    template: templates.requireValue[templateId] ?? CourseTemplate.standard,
    changes: changes.requireValue,
    reviews: reviews.requireValue,
  ));
});

/// 반의 훈련 출석 칸 (없으면 null)
(ItemDef, PartDef)? attendPart(Course c) {
  for (final i in c.items) {
    for (final p in i.parts) {
      if (p.type == PartType.attend) return (i, p);
    }
  }
  return null;
}

/// 그 주 출석을 아직 안 적은 사람들. 휴강, 날짜 없음, 시작 전 주와 출석이 해당 없는 주는 비어요.
List<Member> unregistered(Course c, List<Member> members, int week, DateTime today) {
  final at = attendPart(c);
  if (at == null || WeekPhase.of(c.weeks[week - 1], today) == WeekPhase.none) return const [];
  return [
    for (final m in members)
      if (m.shownIn(c).value(week, at.$1.id, at.$2.id) == null) m,
  ];
}

/// 그 주 훈련 출석이 해당 없음인지
bool attendanceIsNa(Course c, int week) {
  final at = attendPart(c);
  return at != null && c.isNa(week, at.$1.id, at.$2.id);
}

/// 그 주 출석 수. 출석 칸이 없는 반이면 null. 해당 없는 주([attendanceIsNa])는 모두 0이에요.
({int o, int late, int x, int blank})? attendance(Course c, List<Member> members, int week) {
  final at = attendPart(c);
  if (at == null) return null;
  final values = [for (final m in members) MarkValue.fromCode(m.shownIn(c).value(week, at.$1.id, at.$2.id))];
  int count(MarkValue? v) => values.where((e) => e == v).length;
  return (o: count(MarkValue.o), late: count(MarkValue.late), x: count(MarkValue.x), blank: count(null));
}

/// 검토 상태 글
enum ReviewState {
  none('검토 전'),
  done('검토 완료'),
  changed('검토 뒤 바뀜');

  const ReviewState(this.label);

  final String label;

  static ReviewState of(Review? r, Map<String, int> now) => r == null ? none : (reviewChanged(r, now) ? changed : done);
}
