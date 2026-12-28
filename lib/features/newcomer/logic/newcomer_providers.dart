import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../roster/data/roster_repository.dart';
import '../../staff/logic/class_book.dart';
import '../data/roll_repository.dart';
import 'roll_providers.dart';

/// 새로 들어온 폰 하나. [same]은 그 반에 이름이 같은 다른 폰들(확인된 사람 먼저).
typedef Newcomer = ({Course course, Member member, List<Member> same});

/// 한 반 문서들에서 새로 들어온 사람 고르기
List<Newcomer> newcomersOf(Course course, List<Member> docs, Set<String>? roll) {
  if (roll == null) return const [];
  final sorted = [...docs.where((d) => roll.contains(d.uid)), ...docs.where((d) => !roll.contains(d.uid))];
  return [
    for (final m in splitByRoll(docs, roll).newcomers)
      (
        course: course,
        member: m,
        same: [
          for (final d in sorted)
            if (d.uid != m.uid && normalizeName(d.name) == normalizeName(m.name)) d,
        ],
      ),
  ];
}

/// 지금 학기 모든 반의 새로 들어온 사람 (반 순서, 이름순). 반 현황과 같은 자료를 써서 서버를 더 읽지 않아요.
final newcomersProvider = FutureProvider<List<Newcomer>>((ref) async {
  final roll = await ref.watch(rollProvider.future);
  if (roll == null) return const [];
  await (ref.watch(allCoursesProvider.future), ref.watch(semesterProvider.future)).wait;
  final courses = ref.watch(visibleCoursesProvider).requireValue;
  final data = await Future.wait([for (final c in courses) ref.watch(classDataProvider(c.id).future)]);
  return [for (final (i, c) in courses.indexed) ...newcomersOf(c, data[i].docs, roll)];
});

/// 새로 들어온 사람 수 (양육국 탭 숫자와 카드)
final newcomerCountProvider = Provider<int>((ref) => ref.watch(newcomersProvider).valueOrNull?.length ?? 0);

/// 내보낸 사람들 (화면을 열 때만 읽어요)
final outPeopleProvider = StreamProvider.autoDispose<List<OutPerson>>(
  (ref) => firebaseReady ? ref.watch(rollRepositoryProvider).watchOut() : Stream.value(const []),
);
