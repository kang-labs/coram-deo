import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/local_storage.dart';
import '../../../core/seen_at.dart';
import '../../admin/logic/admin_providers.dart';
import '../../record/logic/record_providers.dart';
import '../../roster/logic/roster_providers.dart';
import '../../staff/logic/staff_providers.dart';
import '../data/notice_repository.dart';
import '../data/push_service.dart';

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref.watch(sharedPreferencesProvider)));

/// 공지 쓰기·지우기 (양육국·관리자)
final noticeRepositoryProvider = Provider<NoticeRepository>(
  (ref) => NoticeRepository(ref.watch(adminFirestoreProvider)),
);

/// 최근 공지 모두 (익명 로그인이 끝난 뒤 읽어요)
final _recentNoticesProvider = StreamProvider<List<Notice>>((ref) async* {
  if (await ref.watch(memberUidProvider.future) == null) {
    yield const [];
    return;
  }
  yield* NoticeRepository(ref.watch(firestoreProvider)).watchRecent();
});

/// 이 폰에 보여 줄 공지: 전체 공지와 내 반 공지. 양육국은 모두.
final noticesProvider = Provider<AsyncValue<List<Notice>>>((ref) {
  final cid = ref.watch(selectedCourseIdProvider);
  final manager = ref.watch(isManagerProvider);
  return ref
      .watch(_recentNoticesProvider)
      .whenData(
        (all) => [
          for (final n in all)
            if (manager || n.isFor(cid)) n,
        ],
      );
});

/// 공지를 마지막으로 본 때 ([seenAtProvider]의 폰 저장 이름)
const noticeSeenKey = 'noticeSeenAt';

/// 안 본 공지 수
final unreadNoticesProvider = Provider<int>((ref) {
  final seen = ref.watch(seenAtProvider(noticeSeenKey));
  final list = ref.watch(noticesProvider).valueOrNull ?? const <Notice>[];
  return list.where((n) => n.at?.isAfter(seen) ?? false).length;
});

/// 알림이 켜져 있으면 받는 주제를 지금 반과 로그인에 맞춰요. HomeShell이 watch 해요.
final pushSyncProvider = FutureProvider<void>((ref) async {
  final cid = ref.watch(selectedCourseIdProvider);
  final admin = ref.watch(isAdminProvider);
  if (!firebaseReady || !PushService.available) return;
  final push = ref.watch(pushServiceProvider);
  final adminUser = ref.watch(managerUserProvider);
  final auth = ref.watch(memberAuthProvider);
  try {
    if (await ref.watch(memberUidProvider.future) == null) return;
    await push.askOnce();
    if (auth.currentUser case final user?) await push.sync(cid, user, admin: admin ? adminUser : null);
  } catch (e) {
    debugPrint('알림 맞추기 실패(다음에 다시): $e');
  }
});

/// 양육국·관리자의 구글 로그인 (공지와 등록 알림을 보낼 때)
final managerUserProvider = Provider<User?>((ref) => ref.watch(authStateProvider).valueOrNull);

/// 이 폰의 익명 로그인 (반장·총무가 등록 알림을 보내거나 피드백을 알릴 때)
final memberUserProvider = Provider<User?>((ref) {
  ref.watch(memberUidProvider);
  return firebaseReady ? ref.watch(memberAuthProvider).currentUser : null;
});

/// 그 반 그 주에 등록 알림을 마지막으로 보낸 사람과 때 (알림 서버가 적어요)
final lastRemindProvider = StreamProvider.autoDispose
    .family<({String by, DateTime at})?, ({bool manage, String course, int week})>((ref, key) {
      if (!firebaseReady) return Stream.value(null);
      return ref
          .watch(key.manage ? adminFirestoreProvider : firestoreProvider)
          .doc('courses/${key.course}/reminds/${key.week}')
          .snapshots()
          .map((d) {
            final at = d.data()?['at'];
            return at is Timestamp ? (by: '${d.data()!['by']}', at: at.toDate()) : null;
          });
    });
