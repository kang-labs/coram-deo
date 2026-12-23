import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/foundation.dart';

/// 서버 `config/app`: 지금 학기 번호와, 양육국이 그 학기 훈련을 끝냈는지.
/// 문서가 없으면 0학기이고 훈련 중이에요.
@immutable
class SemesterState {
  const SemesterState({
    required this.semester,
    this.endedSemester,
    this.endedAt,
    this.exists = true,
    this.fromCache = false,
  });

  final int semester;

  /// 마지막으로 끝낸 학기. 끝낸 적 없으면 null (0은 '0학기를 끝냄'이라 서로 달라요).
  final int? endedSemester;
  final DateTime? endedAt;

  /// 서버에 문서가 있는지 (없으면 끝낼 때 새로 만들어요)
  final bool exists;

  /// 서버와 이어지지 않아 폰에 남은 값인지
  final bool fromCache;

  /// 방학: 지금 학기를 끝냈고 새 학기는 아직
  bool get onVacation => endedSemester == semester;

  /// 이 학기 반의 훈련이 진행 중인지. 반장·총무 권한은 이때만 있어요(firestore.rules의 isLeader와 같은 조건).
  bool isTraining(int courseSemester) => courseSemester == semester && !onVacation;

  /// 문서 읽기. 아직 모르면 null:
  /// 오프라인 캐시에 없어서 '없다'고만 나온 경우, 이 폰이 시작한 새 학기를 서버가 아직 확인 안 한 경우.
  /// (모르는 값을 0으로 믿으면 반이 잘못 풀리거나, 학기를 거꾸로 돌릴 수 있어요)
  /// 끝내기·다시 열기는 학기 번호를 안 바꾸므로 서버 확인 전에도 그대로 믿어요.
  /// [knownMissing]: 서버에 문서가 없다는 걸 이미 확인했는지 (연결이 끊긴 뒤에도 믿을 수 있게).
  static SemesterState? of(
    Map<String, dynamic>? data, {
    required bool fromCache,
    required bool pending,
    bool knownMissing = false,
  }) {
    if (data == null) {
      return fromCache && !knownMissing ? null : SemesterState(semester: 0, exists: false, fromCache: fromCache);
    }
    // 서버 시각은 확인받기 전까지 null로 보여요
    final starting = pending && data.containsKey('startedAt') && data['startedAt'] == null;
    if (starting) return null;
    int? number(Object? v) => v is num && v.isFinite ? v.toInt() : null;
    final at = data['endedAt'];
    return SemesterState(
      semester: number(data['semester']) ?? 0,
      endedSemester: number(data['endedSemester']),
      endedAt: at is Timestamp ? at.toDate() : null,
      fromCache: fromCache,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SemesterState &&
      other.semester == semester &&
      other.endedSemester == endedSemester &&
      other.endedAt == endedAt &&
      other.exists == exists &&
      other.fromCache == fromCache;

  @override
  int get hashCode => Object.hash(semester, endedSemester, endedAt, exists, fromCache);
}
