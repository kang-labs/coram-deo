import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../data/na_repository.dart';

/// 양육국 권한으로 쓰는 저장소
final naRepositoryProvider = Provider<NaRepository>((ref) => NaRepository(ref.watch(adminFirestoreProvider)));

/// 지금 학기 모든 반의 해당 없는 항목 (이미 받고 있는 반 문서에서 모아서 서버를 더 읽지 않아요)
final naBoardProvider = Provider.autoDispose<AsyncValue<NaBoard>>(
  (ref) => ref.watch(visibleCoursesProvider).whenData(NaBoard.new),
);
