import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device_kind.dart';
import '../../../core/firebase_providers.dart';
import '../../../core/local_storage.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../record/data/course_record.dart';
import '../../record/data/fixes.dart';
import '../../record/logic/record_providers.dart';
import '../../newcomer/logic/roll_providers.dart';
import '../data/name_letters.dart';
import '../data/roster_repository.dart';

bool get _firebaseReady => firebaseReady;

final rosterRepositoryProvider = Provider<RosterRepository>((ref) => RosterRepository(ref.watch(firestoreProvider)));

/// 관리자·양육국 권한으로 읽고 쓰는 저장소
final adminRosterRepositoryProvider = Provider<RosterRepository>(
  (ref) => RosterRepository(ref.watch(adminFirestoreProvider)),
);

/// 이름을 바꾸거나 나눌 때 쓰는 그 반 문서 전부 (확인 전인 사람까지, 창을 열 때마다 새로)
final freshDocsProvider = FutureProvider.autoDispose.family<List<Member>, String>(
  (ref, cid) => ref.watch(adminRosterRepositoryProvider).fetchDocs(cid),
);

/// [uid] 폰이 아직 앱에서 고른 채로 있는 반 (옮기기 상자가 있는 반). 없거나 못 읽으면 null.
final phoneCourseProvider = FutureProvider.autoDispose.family<String?, String>((ref, uid) async {
  final repo = ref.watch(adminRosterRepositoryProvider);
  try {
    final courses = await ref.watch(allCoursesProvider.future);
    final moves = await Future.wait([for (final c in courses) repo.fetchMoves(c.id)])
        .timeout(const Duration(seconds: 5));
    for (final (i, m) in moves.indexed) {
      if (m.containsKey(uid)) return courses[i].id;
    }
  } catch (e) {
    debugPrint('폰이 있는 반을 못 읽었어요: $e');
  }
  return null;
});

/// 이 폰의 익명 uid. 처음이면 익명 로그인(구글 계정 필요 없음). 실패하면(오프라인 등) null.
final memberUidProvider = FutureProvider<String?>((ref) async {
  if (!_firebaseReady) return null;
  try {
    return await ensureMemberUid(ref.watch(memberAuthProvider));
  } catch (e) {
    debugPrint('익명 로그인 실패: $e');
    return null;
  }
});

/// 내 기록을 서버에 올려요(반장·총무·관리자가 봐요). 체크가 바뀌면 3초 뒤 한 번만 올리고,
/// 지난번에 올린 내용과 같으면 올리지 않아요(배터리·사용량 아끼기). HomeShell이 watch 해요.
final memberSyncProvider = Provider<void>((ref) {
  final cid = ref.watch(selectedCourseIdProvider);
  final name = ref.watch(myNameProvider);
  // 양육국이 고친 칸까지 넣어 올려요 (서버 원본의 고친 값을 옛 값으로 되돌리지 않게)
  final record = ref.watch(shownRecordProvider);
  if (!_firebaseReady || cid == null || name.isEmpty) return;
  final device = collectDeviceKind ? DeviceKind.current : null;
  // 기기 종류도 넣어서, 새 버전으로 바꾼 폰은 한 번 다시 올려 기기 종류가 채워져요
  final payload = jsonEncode([name, record.toJson(), ?device?.code]);
  final prefs = ref.read(sharedPreferencesProvider);
  final sentKey = 'sent.$cid';
  if (prefs.getString(sentKey) == payload) return;
  // await 뒤에는 ref를 쓰지 않게 필요한 것을 먼저 읽어 둬요(그 사이 다시 만들어질 수 있어서)
  final repo = ref.read(rosterRepositoryProvider);
  final uidFuture = ref.read(memberUidProvider.future);
  void retryUidLater() => ref.invalidate(memberUidProvider);
  final timer = Timer(const Duration(seconds: 3), () async {
    try {
      final uid = await uidFuture;
      if (uid == null) {
        // 첫 익명 로그인이 실패했으면(오프라인 등) 다음 체크 때 다시 해요
        retryUidLater();
        return;
      }
      await repo.upload(cid, uid, name, record, device: device);
      await prefs.setString(sentKey, payload);
    } catch (e) {
      debugPrint('기록 올리기 실패(다음 체크 때 다시): $e');
    }
  });
  ref.onDispose(timer.cancel);
});

final _serverFixesProvider = StreamProvider<StaffFixes?>((ref) async* {
  final cid = ref.watch(selectedCourseIdProvider);
  final store = ref.watch(localStoreProvider);
  final repo = ref.watch(rosterRepositoryProvider);
  final uid = await ref.watch(memberUidProvider.future);
  if (cid == null || uid == null) return;
  await for (final fixes in repo.watchMyFixes(cid, uid)) {
    if (fixes != null) await store.saveFixes(cid, fixes.cells);
    yield fixes;
  }
});

/// 지금 반 내 기록에서 양육국이 고친 칸. 이 칸은 본인이 바꿀 수 없어요.
final myFixesProvider = Provider<Fixes>((ref) {
  final cid = ref.watch(selectedCourseIdProvider);
  if (cid == null) return Fixes.empty;
  final server = firebaseReady ? ref.watch(_serverFixesProvider) : null;
  // 반을 막 바꿔 새로 읽는 중이면 이전 반 값이 남아 있을 수 있어서 폰에 보관한 것을 써요
  final fresh = server == null || server.isLoading ? null : server.valueOrNull?.cells;
  return fresh ?? ref.watch(localStoreProvider).fixes(cid);
});

/// 내 폰에 온 양육국의 말 (정해 준 이름, 글자를 묻는 문서). 반을 막 바꿔 새로 읽는 중이면 null.
final _myStaffFixesProvider = Provider<StaffFixes?>((ref) {
  if (!firebaseReady) return null;
  final server = ref.watch(_serverFixesProvider);
  return server.isLoading ? null : server.valueOrNull;
});

/// 양육국이 정해 줘서 내 이름을 바꿔야 하면 새 이름, 아니면 null. HomeShell이 듣고 폰의 이름을 바꿔요.
final givenNameProvider = Provider<String?>((ref) {
  final given = ref.watch(_myStaffFixesProvider)?.name;
  final mine = ref.watch(myNameProvider);
  final name = given?.of(mine) ?? mine;
  return mine.isEmpty || name == mine ? null : name;
});

/// 동명이인이라 본인에게 묻는 것. [picked]는 이미 고른 글자(아직이면 '').
typedef LetterQuestion = ({String cid, String id, String uid, String name, String picked, Set<String> used});

/// 양육국이 '다른 사람'이라고 해서 내 이름 뒤 글자를 물어봐야 하면 그 질문, 아니면 null.
/// 평소에는 서버를 더 읽지 않고, 물어볼 것이 있는 폰만 문서 하나를 읽어요. 인터넷이 없으면 안 물어요.
final letterQuestionProvider = FutureProvider<LetterQuestion?>((ref) async {
  final cid = ref.watch(selectedCourseIdProvider);
  final id = ref.watch(_myStaffFixesProvider.select((f) => f?.ask));
  final name = ref.watch(myNameProvider);
  // 양육국이 이름까지 정해 줬으면 그 이름을 써요
  final given = ref.watch(givenNameProvider);
  if (cid == null || id == null || given != null || name.isEmpty || NameLetters.idOf(name) != id) return null;
  final repo = ref.watch(nameLetterRepositoryProvider);
  final uid = await ref.watch(memberUidProvider.future);
  if (uid == null) return null;
  try {
    final doc = await repo.fetch(cid, id);
    final picked = doc.picks[uid];
    return picked == null ? null : (cid: cid, id: id, uid: uid, name: name, picked: picked, used: doc.usedBy(uid));
  } catch (e) {
    debugPrint('이름 뒤 글자를 물을 문서를 못 읽었어요: $e');
    return null;
  }
});

final nameLetterRepositoryProvider = Provider<NameLetterRepository>(
  (ref) => NameLetterRepository(ref.watch(firestoreProvider)),
);

/// 화면에 보여 줄 내 기록: 내가 체크한 값 위에 양육국이 고친 칸을 겹친 것
final shownRecordProvider = Provider<CourseRecord>(
  (ref) => ref.watch(myFixesProvider).applyTo(ref.watch(courseRecordProvider)),
);

/// [next] 반으로 바꿀 때: 떠나는 반 출석부에서 내 이름을 빼요(두 반에서 결석으로 세지 않게).
/// 기록은 폰에 남고, 돌아오면 다시 올라가요. 지난 학기 출석부에서는 빼지 않아요.
/// 방학에도 기록이 있으면 안 빼요: 이미 마친 반이라, 빼면 양육국이 보는 출석부에서 그 사람 기록이 사라져요.
Future<void> _leaveCourse(Ref ref, String cid, Course next) async {
  final store = ref.read(localStoreProvider);
  if (!_firebaseReady || store.snapshot(cid)?.semester != next.semester) return;
  // 방학인지 아직 모르면 방학으로 보고 남겨요 (서버 기록을 잃지 않는 쪽)
  final vacation = ref.read(semesterStateProvider).valueOrNull?.onVacation ?? true;
  final prefs = ref.read(sharedPreferencesProvider);
  if (vacation && !(store.record(cid).isEmpty && store.fixes(cid).isEmpty)) {
    // 이 반으로 돌아오면 다시 올려서, 양육국이 지금 반을 알아보게 해요
    await prefs.remove('sent.$cid');
    return;
  }
  final repo = ref.read(rosterRepositoryProvider);
  try {
    final uid = await ref.read(memberUidProvider.future);
    if (uid == null) return;
    // 지우기 전에도: 오프라인이면 지우기가 안 끝나는데, 그사이 돌아와도 다시 올라가게
    await prefs.remove('sent.$cid');
    await repo.removeMine(cid, uid);
    // 지운 뒤에도: 올리던 중이었으면 그사이 표시가 다시 생겨요
    await prefs.remove('sent.$cid');
  } catch (e) {
    debugPrint('예전 반에서 이름 빼기 실패: $e');
  }
}

/// 관리자가 지금 반 출석부에서 나를 지웠는지. 지웠으면 그 반의 '올림' 표시를 지우고 true.
/// 올린 적이 있는데(sent 있음) 서버 문서가 없으면 지워진 거예요. 처음 올리기 전이거나 확인이 실패하면 false.
Future<bool> checkRemovedByAdmin(WidgetRef ref) async {
  final cid = ref.read(selectedCourseIdProvider);
  final prefs = ref.read(sharedPreferencesProvider);
  if (!_firebaseReady || cid == null || prefs.getString('sent.$cid') == null) return false;
  final repo = ref.read(rosterRepositoryProvider);
  try {
    final uid = await ref.read(memberUidProvider.future);
    if (uid == null || await repo.mineExists(cid, uid)) return false;
    // 그 사이 반을 바꿨거나 처음 올리기가 끝나 상태가 달라졌으면 넘어가요
    if (ref.read(selectedCourseIdProvider) != cid || prefs.getString('sent.$cid') == null) return false;
    await prefs.remove('sent.$cid');
    return true;
  } catch (e) {
    debugPrint('출석부 확인 실패(다음에 다시): $e');
    return false;
  }
}

/// 관리자가 다른 반으로 옮겼으면 새 반으로 바꿔요. [moved]는 바꾼 반, [pending]은 상자는 있는데 이번에 못 바꾼 경우(오프라인 등).
/// 관리자는 옮길 때 옛 반 출석부에서 바로 지우므로, [pending]이면 '출석부에서 지워졌다'로 보면 안 돼요.
/// 지금 반 기록(+ 관리자가 넣어 준 예전 기록)에서 새 반에 있는 칸만 새 반 기록의 빈 칸에 채워요. 지금 반 기록은 지난 출석부로 남아요.
/// 폰에 먼저 저장하고 반을 바꾼 다음 옛 반 문서를 지워요(지우기가 실패해도 폰 기록은 안전해요).
Future<({Course? moved, bool pending})> takeMove(WidgetRef ref) async {
  const none = (moved: null, pending: false);
  const pending = (moved: null, pending: true);
  final cid = ref.read(selectedCourseIdProvider);
  if (!_firebaseReady || cid == null) return none;
  final repo = ref.read(rosterRepositoryProvider);
  final courses = ref.read(courseRepositoryProvider);
  final store = ref.read(localStoreProvider);
  final prefs = ref.read(sharedPreferencesProvider);
  final selected = ref.read(selectedCourseIdProvider.notifier);
  try {
    final uid = await ref.read(memberUidProvider.future);
    if (uid == null) return none;
    final ({String to, CourseRecord record})? move;
    try {
      move = await repo.readMove(cid, uid);
    } catch (e) {
      // 상자가 있는지도 모르면 지워졌는지도 판단하지 않아요
      debugPrint('반 옮기기 확인 실패(다음에 다시): $e');
      return pending;
    }
    if (move == null || move.to == cid) return none;
    final target = await courses.fetch(move.to);
    if (target == null) {
      // 옮길 반이 없어졌으면 상자만 비우고 지금 반에 그대로 있어요
      await repo.finishMove(cid, uid).catchError((_) {});
      return none;
    }
    if (ref.read(selectedCourseIdProvider) != cid) return pending;
    final carried = store.record(cid).fillFrom(move.record).onlyFor(target);
    await store.saveRecord(target.id, store.record(target.id).fillFrom(carried));
    await selected.select(target.id);
    try {
      await repo.finishMove(cid, uid);
      await prefs.remove('sent.$cid');
    } catch (e) {
      debugPrint('옛 반 정리 실패(옮기기는 끝남): $e');
    }
    return (moved: target, pending: false);
  } catch (e) {
    debugPrint('반 옮기기 실패(다음에 다시): $e');
    return pending;
  }
}

/// 관리자가 돌려준 예전 기록이 있으면 지금 반 기록의 빈 칸에 채우고 true.
/// 폰에 먼저 저장한 다음 서버 상자를 비워요(비우기가 실패해도 다음에 다시 채우기만 해서 괜찮아요).
Future<bool> takeRestoredRecord(WidgetRef ref) async {
  final cid = ref.read(selectedCourseIdProvider);
  if (!_firebaseReady || cid == null) return false;
  final repo = ref.read(rosterRepositoryProvider);
  final records = ref.read(courseRecordProvider.notifier);
  try {
    final uid = await ref.read(memberUidProvider.future);
    if (uid == null) return false;
    final restored = await repo.readRestore(cid, uid);
    if (restored == null) return false;
    await records.fillFrom(cid, restored);
    await repo.clearRestore(cid, uid);
    return true;
  } catch (e) {
    debugPrint('돌려받은 기록 확인 실패(다음에 다시): $e');
    return false;
  }
}

/// 서버 사본을 남겨 두는 기간. 지난 사본은 관리자 화면이 하루 한 번 지워요(원본은 각자 폰에 남아요).
const memberCopyKeep = Duration(days: 365 * 2);

/// 관리자 화면이 열려 있을 때 하루 한 번, 오래된 사본을 지워요. 키는 반 id를 쉼표로 이은 글자.
/// 무료 요금제라 서버 자동 삭제(Cloud Functions) 대신 관리자 앱이 해요.
final adminStaleCleanupProvider = FutureProvider.autoDispose.family<void, String>((ref, joinedIds) async {
  if (!_firebaseReady) return;
  final prefs = ref.read(sharedPreferencesProvider);
  const key = 'staleCleanedAt';
  final now = DateTime.now();
  final last = DateTime.tryParse(prefs.getString(key) ?? '');
  if (last != null && now.difference(last) < const Duration(days: 1)) return;
  try {
    final n = await ref
        .read(adminRosterRepositoryProvider)
        .deleteStale(joinedIds.split(',').where((id) => id.isNotEmpty), now.subtract(memberCopyKeep));
    await prefs.setString(key, now.toIso8601String());
    if (n > 0) debugPrint('오래된 사본 $n개 지움');
  } catch (e) {
    debugPrint('오래된 사본 정리 실패(다음에 다시): $e');
  }
});

/// 위 [_leaveCourse]를 화면에서 부를 수 있게
final leaveCourseProvider = Provider<Future<void> Function(String cid, Course next)>(
  (ref) =>
      (cid, next) => _leaveCourse(ref, cid, next),
);

/// 지금 반 문서에 이 폰(uid·이름)이 반장·총무로 지정됐고, 그 반 훈련이 진행 중인지(방학·지난 학기면 권한이 없어요).
/// 학기를 아직 모르면 막지 않고 서버 규칙에 맡겨요.
/// bool로 걸러서, 반 문서가 다른 일로 바뀌어도 아래 구독을 다시 만들지 않아요.
final leaderNamedProvider = Provider<bool>((ref) {
  final course = ref.watch(currentCourseProvider).valueOrNull;
  if (course == null) return false;
  if (!(ref.watch(semesterStateProvider).valueOrNull?.isTraining(course.semester) ?? true)) return false;
  final uid = ref.watch(memberUidProvider).valueOrNull ?? '';
  return course.leaderRole(uid, ref.watch(myNameProvider)) != null;
});

/// 이 폰이 지금 반의 반장·총무로 인정됐는지 (관리자가 출석부에서 골랐는지 = 서버 `leaders/{uid}`).
/// 지정된 폰만 서버 문서를 구독해요(나머지 폰은 읽기를 아껴요).
final isLeaderProvider = StreamProvider<bool>((ref) async* {
  final cid = ref.watch(selectedCourseIdProvider);
  if (cid == null || !_firebaseReady || !ref.watch(leaderNamedProvider)) {
    yield false;
    return;
  }
  final uid = await ref.watch(memberUidProvider.future);
  if (uid == null) {
    yield false;
    return;
  }
  yield* ref.watch(rosterRepositoryProvider).watchIsLeader(cid, uid);
});

/// 반장·총무가 보는 지금 반 사람들 (이름 가나다순, 같은 이름은 최근 것만)
final myClassMembersProvider = StreamProvider<List<Member>>((ref) {
  final cid = ref.watch(selectedCourseIdProvider);
  final leader = ref.watch(isLeaderProvider);
  if (cid == null || leader.isLoading || !(leader.valueOrNull ?? false)) return Stream.value(const []);
  return ref.watch(rosterRepositoryProvider).watchMembers(cid);
});

/// 관리자가 보는 반 사람들
/// 화면을 닫고 2분이 지나면 실시간 구독을 끝내요(사용량·배터리). 그 안에 다시 열면 바로 보여요.
final adminClassMembersProvider = StreamProvider.autoDispose.family<List<Member>, String>((ref, cid) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(const Duration(minutes: 2), link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
  return ref.watch(adminRosterRepositoryProvider).watchMembers(cid);
});

/// 관리자 '사용자 관리': 모든 반(숨긴 반·지난 학기 포함) 사람을 한 번씩 읽어 이름순으로.
/// 옮기기 상자가 남은 사람은 그 폰이 아직 있는 반 id도 같이(다시 옮길 때 상자를 같은 자리에 써야 해서).
/// 실시간 구독 대신 한 번만 읽어요(반이 많아도 구독이 쌓이지 않게). 새로 고침은 invalidate.
final adminUsersProvider = FutureProvider.autoDispose<List<UserEntry>>((ref) async {
  final courses = await ref.watch(allCoursesProvider.future);
  final repo = ref.watch(adminRosterRepositoryProvider);
  final roll = await ref.watch(rollProvider.future);
  final (docs, moves) = await (
    Future.wait([for (final c in courses) repo.fetchDocs(c.id)]),
    Future.wait([for (final c in courses) repo.fetchMoves(c.id)]),
  ).wait;
  final phoneCid = {
    for (var i = 0; i < courses.length; i++)
      for (final uid in moves[i].keys) uid: courses[i].id,
  };
  return sortUsers([
    for (var i = 0; i < courses.length; i++)
      for (final m in splitByRoll(docs[i], roll).members) (course: courses[i], member: m, phoneCid: phoneCid[m.uid]),
  ]);
});

/// 관리자 반 목록이 보일 때 지금 학기 반들의 기록을 한 번씩 미리 받아 둬요.
/// 키는 반 id를 쉼표로 이은 글자라, 목록이 그대로면 다시 그려져도 한 번만 받아요.
final adminPrefetchProvider = FutureProvider.autoDispose.family<void, String>((ref, joinedIds) async {
  if (!_firebaseReady) return;
  final repo = ref.watch(adminRosterRepositoryProvider);
  await Future.wait([
    for (final id in joinedIds.split(','))
      if (id.isNotEmpty) repo.prefetchMembers(id),
  ]);
});
