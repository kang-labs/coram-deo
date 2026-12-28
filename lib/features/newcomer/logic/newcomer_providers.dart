import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../roster/data/name_letters.dart';
import '../../roster/data/roster_repository.dart';
import '../../staff/logic/class_book.dart';
import '../data/roll_repository.dart';
import 'roll_providers.dart';

/// 새로 들어온 폰 하나. [same]은 그 반에서 동명이인일 수 있는 다른 폰들.
/// 확인된 사람이 있으면 그 사람들만, 없으면 같이 들어온 새 폰들이에요.
typedef Newcomer = ({Course course, Member member, List<Member> same});

/// 한 반 문서들에서 새로 들어온 사람 고르기
List<Newcomer> newcomersOf(Course course, List<Member> docs, Set<String>? roll) {
  if (roll == null) return const [];
  List<Member> same(Member m) {
    final all = docs.where((d) => d.uid != m.uid && sameNameOrPlain(d.name, m.name)).toList();
    final ok = all.where((d) => roll.contains(d.uid)).toList();
    return ok.isEmpty ? all : ok;
  }

  return [for (final m in splitByRoll(docs, roll).newcomers) (course: course, member: m, same: same(m))];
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

/// 못 불러온 명단 다시 읽기
void refreshNewcomers(WidgetRef ref) => ref
  ..invalidate(rollProvider)
  ..invalidate(classDataProvider);

/// 새로 들어온 사람 수 (양육국 탭 숫자와 카드)
final newcomerCountProvider = Provider<int>((ref) => ref.watch(newcomersProvider).valueOrNull?.length ?? 0);

/// 내보낸 사람들 (화면을 열 때만 읽어요)
final outPeopleProvider = StreamProvider.autoDispose<List<OutPerson>>(
  (ref) => firebaseReady ? ref.watch(rollRepositoryProvider).watchOut() : Stream.value(const []),
);

/// 인터넷이 끊긴 지 3초가 지나면 true. 열자마자 폰에 남은 값을 잠깐 보는 동안 깜빡이지 않게요.
final staffOfflineProvider = StreamProvider.autoDispose<bool>((ref) {
  final out = StreamController<bool>()..add(false);
  Timer? timer;
  final sub = !firebaseReady
      ? null
      : ref.watch(rollRepositoryProvider).watchFromCache().listen((cached) {
          timer?.cancel();
          cached ? timer = Timer(const Duration(seconds: 3), () => out.add(true)) : out.add(false);
        }, onError: (_) {});
  ref.onDispose(() {
    timer?.cancel();
    sub?.cancel();
    out.close();
  });
  return out.stream;
});
