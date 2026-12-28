import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../admin/logic/admin_providers.dart';
import '../../feedback/logic/feedback_providers.dart';
import '../../newcomer/logic/newcomer_providers.dart';
import '../../record/logic/record_providers.dart';
import '../data/staff_repository.dart';

final staffRepositoryProvider = Provider<StaffRepository>((ref) => StaffRepository(ref.watch(adminFirestoreProvider)));

/// 구글로 로그인한 계정의 양육국 신분. 로그인 안 했거나 등록 전이면 null.
final myStaffRoleProvider = StreamProvider<StaffRole?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.valueOrNull?.uid));
  return uid == null ? Stream.value(null) : ref.watch(staffRepositoryProvider).watchRole(uid);
});

/// 양육국(국장·국원)이거나 관리자인지: 양육국 등록만 빼고 모든 관리
final isManagerProvider = Provider<bool>(
  (ref) => ref.watch(isAdminProvider) || ref.watch(myStaffRoleProvider).valueOrNull != null,
);

/// 양육국을 등록하고 뺄 수 있는지 (국장·관리자)
final isDirectorProvider = Provider<bool>(
  (ref) => ref.watch(isAdminProvider) || ref.watch(myStaffRoleProvider).valueOrNull == StaffRole.director,
);

final staffListProvider = StreamProvider.autoDispose<List<StaffEntry>>(
  (ref) => ref.watch(staffRepositoryProvider).watchAll(),
);

/// 등록을 기다리는 사람들 (국장·관리자만 읽을 수 있어요)
final staffRequestsProvider = StreamProvider.autoDispose<List<StaffEntry>>(
  (ref) => ref.watch(isDirectorProvider) ? ref.watch(staffRepositoryProvider).watchRequests() : Stream.value(const []),
);

/// 양육국 탭에 띄울 숫자: 등록을 기다리는 사람(국장), 새 피드백(관리자), 새로 들어온 사람
final staffTodoProvider = Provider<int>((ref) {
  if (!ref.watch(isManagerProvider)) return 0;
  final requests = ref.watch(staffRequestsProvider).valueOrNull?.length ?? 0;
  final int feedback = ref.watch(newFeedbackProvider), newcomers = ref.watch(newcomerCountProvider);
  return requests + feedback + newcomers;
});

/// 로그인했는데 아직 양육국이 아니면 '기다리는 사람'으로 올려요 (로그인 화면이 watch 해요)
final staffRequestProvider = FutureProvider.autoDispose<void>((ref) async {
  final user = ref.watch(authStateProvider).valueOrNull;
  final waiting = user != null && !ref.watch(isManagerProvider) && ref.watch(myStaffRoleProvider).hasValue;
  if (waiting) await ref.watch(staffRepositoryProvider).request(user.uid, googleName(user), user.email ?? '');
});

/// 고치고 검토하고 보낸 사람으로 남길 이름: 앱에 적은 이름, 없으면 구글 이름
final managerNameProvider = Provider<String>((ref) {
  final name = ref.watch(myNameProvider);
  return name.isNotEmpty ? name : googleName(ref.watch(authStateProvider).valueOrNull);
});

/// 구글 계정 이름 (없으면 이메일 앞부분). 서버 규칙에 맞게 40자까지.
String googleName(User? u) {
  final name = u?.displayName?.trim() ?? '';
  final s = name.isNotEmpty ? name : (u?.email?.split('@').first ?? '관리자');
  return s.length > 40 ? s.substring(0, 40) : s;
}
