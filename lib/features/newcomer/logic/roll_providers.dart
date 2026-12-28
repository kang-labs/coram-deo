import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../record/logic/record_providers.dart' show selectedCourseIdProvider;
import '../../roster/logic/roster_providers.dart' show memberUidProvider;
import '../../staff/logic/staff_providers.dart';
import '../data/roll_repository.dart';

/// 확인·내보내기를 하는 양육국용 저장소
final rollRepositoryProvider = Provider<RollRepository>((ref) => RollRepository(ref.watch(adminFirestoreProvider)));

/// 양육국 화면이 보는, 확인한 uid들. null이면 모두 확인된 것(명단을 아직 안 쓸 때).
final rollProvider = StreamProvider<Set<String>?>((ref) {
  if (!firebaseReady || !ref.watch(isManagerProvider)) return Stream.value(null);
  return ref.watch(rollRepositoryProvider).watch();
});

/// 이 폰이 양육국의 확인을 기다리는지. 앱을 켤 때와 반을 바꿀 때 한 번 물어보고, 모르면 false.
final waitingProvider = FutureProvider<bool>((ref) async {
  if (!firebaseReady || ref.watch(selectedCourseIdProvider) == null) return false;
  final db = ref.watch(firestoreProvider);
  final uid = await ref.watch(memberUidProvider.future);
  return uid != null && await RollRepository(db).isWaiting(uid);
});
