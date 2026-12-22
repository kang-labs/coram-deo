import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/seen_at.dart';
import '../../admin/logic/admin_providers.dart';
import '../data/feedback_repository.dart';

/// 보내기 (이 폰의 익명 로그인)
final feedbackRepositoryProvider = Provider<FeedbackRepository>(
  (ref) => FeedbackRepository(ref.watch(firestoreProvider)),
);

/// 받은 피드백 읽기·지우기 (관리자)
final adminFeedbackRepositoryProvider = Provider<FeedbackRepository>(
  (ref) => FeedbackRepository(ref.watch(adminFirestoreProvider)),
);

/// 받은 피드백. 관리자가 아니면 빈 목록(서버를 읽지 않아요).
final feedbackListProvider = StreamProvider<List<FeedbackEntry>>(
  (ref) =>
      ref.watch(isAdminProvider) ? ref.watch(adminFeedbackRepositoryProvider).watchRecent() : Stream.value(const []),
);

/// 받은 피드백 화면을 마지막으로 연 뒤에 온 수
final newFeedbackProvider = Provider<int>((ref) {
  final seen = ref.watch(seenAtProvider(feedbackSeenKey));
  final list = ref.watch(feedbackListProvider).valueOrNull ?? const <FeedbackEntry>[];
  return list.where((f) => f.at?.isAfter(seen) ?? false).length;
});

const feedbackSeenKey = 'feedbackSeenAt';
