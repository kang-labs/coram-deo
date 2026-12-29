import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart' show defaultWeekCount;
import 'semester_state.dart';

/// Firestore `courses/{id}` 읽기·쓰기. 읽기는 누구나, 쓰기는 관리자와 양육국만(firestore.rules).
/// 안드로이드는 오프라인 캐시가 기본으로 켜져 있어서, 한 번 받은 반은 인터넷 없이도 보여요.
class CourseRepository {
  CourseRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection('courses');

  /// 앱 전체 설정 문서 ([SemesterState]). 문서가 없으면 0학기, 훈련 중.
  DocumentReference<Map<String, dynamic>> get _config => _db.collection('config').doc('app');

  /// 지금 학기와 방학 여부. 아직 모르면 null ([SemesterState.of]).
  Stream<SemesterState?> watchSemesterState() {
    // 서버에 문서가 없다고 한 번 확인했으면, 그 뒤 연결이 끊겨도 그대로 믿어요
    var missing = false;
    return _config.snapshots(includeMetadataChanges: true).map((d) {
      final fromCache = d.metadata.isFromCache;
      if (d.exists) {
        missing = false;
      } else if (!fromCache) {
        missing = true;
      }
      return SemesterState.of(
        d.data(),
        fromCache: fromCache,
        pending: d.metadata.hasPendingWrites,
        knownMissing: missing,
      );
    }).distinct();
  }

  /// 지금 학기 번호만. 아직 모르면 null.
  Stream<int?> watchSemester() => watchSemesterState().map((s) => s?.semester).distinct();

  /// 훈련 종료: 모든 반이 방학으로 바뀌고 반장·총무 권한도 멈춰요(firestore.rules의 isLeader). 학기 번호는 그대로예요.
  /// 문서가 아직 없으면(학기를 넘긴 적 없음) 만들어요.
  Future<void> endSemester(SemesterState now) {
    final ended = {'endedSemester': now.semester, 'endedAt': FieldValue.serverTimestamp()};
    return now.exists ? _config.update(ended) : _config.set({'semester': now.semester, ...ended});
  }

  /// 훈련 다시 열기 (종료의 실행 취소도 같아요)
  Future<void> reopenSemester() =>
      _config.update({'endedSemester': FieldValue.delete(), 'endedAt': FieldValue.delete()});

  /// 모든 반 (순서대로). 반 수가 적어서 숨김 거르기는 앱에서 해요(복합 색인 없이).
  /// 읽을 수 없는 문서 하나는 건너뛰어요 — 목록 전체가 안 보이는 일이 없게.
  Stream<List<Course>> watchAll() =>
      _col.orderBy('order').snapshots().map((s) => [for (final d in s.docs) ?parseCourse(d.id, d.data())]);

  /// 반 하나. 지워졌거나 읽을 수 없으면 null.
  /// 캐시에 없어서 '없다'고만 나온 것은 아직 모르는 것이라 건너뛰고 서버 답을 기다려요.
  Stream<Course?> watch(String id) => _col
      .doc(id)
      .snapshots(includeMetadataChanges: true)
      .where((d) => d.exists || !d.metadata.isFromCache)
      .map((d) => d.exists ? parseCourse(d.id, d.data()!) : null)
      .distinct();

  /// 반 하나를 서버에서 한 번 읽기 (관리자가 옮겨 준 반 확인용). 없으면 null, 실패하면 예외.
  Future<Course?> fetch(String id) async {
    final d = await _col.doc(id).get(const GetOptions(source: Source.server));
    return d.exists ? parseCourse(d.id, d.data()!) : null;
  }

  /// 문서 하나 읽기. 앞으로 서버 형식이 바뀌어도 앱이 멈추지 않게, 실패하면 null.
  static Course? parseCourse(String id, Map<String, dynamic> data) {
    try {
      return Course.fromMap(id, data);
    } catch (e) {
      debugPrint('반 문서 $id 를 읽지 못해 건너뛰어요: $e');
      return null;
    }
  }

  /// 새 반 id (Firestore 자동 id)
  String newId() => _col.doc().id;

  /// 반장·총무와 '해당 없는 항목'은 빼고 저장해요. 편집하는 사이 다른 사람이 정한 것을 옛 값으로 되돌리지 않게요
  /// (saveLeaders와 NaRepository만 바꿔요).
  Future<void> save(Course course) => _col.doc(course.id).set({
    ...course.toMap()
      ..remove('leaders')
      ..remove('na'),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));

  Future<void> setVisible(String id, bool visible) =>
      _col.doc(id).update({'visible': visible, 'updatedAt': FieldValue.serverTimestamp()});

  /// 사람 기록이 남은 반인지. 반 문서를 지워도 아래 기록은 서버에 남아서, 이런 반은 지우지 않아요.
  Future<bool> hasRecords(String id) async {
    final found = await Future.wait([
      for (final sub in const ['members', 'moves', 'restores', 'reviews'])
        _col.doc(id).collection(sub).limit(1).get(const GetOptions(source: Source.server)),
    ]);
    return found.any((s) => s.docs.isNotEmpty);
  }

  /// 반 지우기. 동명이인 글자 문서에는 이름이 들어 있어서 함께 지워요.
  Future<void> delete(String id) async {
    final batch = _db.batch();
    try {
      final names = await _col.doc(id).collection('names').get(const GetOptions(source: Source.server));
      for (final d in names.docs) {
        batch.delete(d.reference);
      }
    } on FirebaseException catch (e) {
      debugPrint('동명이인 글자를 못 읽어서 반만 지워요: $e');
    }
    batch.delete(_col.doc(id));
    await batch.commit();
  }

  /// 다음 학기 반 만들기: 지금 학기 반마다 기수 +1, 날짜만 비운 사본(사람들에게는 아직 안 보임).
  Future<void> prepareNextSemester(List<Course> current, int nextSemester) {
    final batch = _db.batch();
    for (final c in current) {
      final copy = nextSemesterCopy(c, id: newId(), semester: nextSemester);
      batch.set(_col.doc(copy.id), {...copy.toMap(), 'updatedAt': FieldValue.serverTimestamp()});
    }
    return batch.commit();
  }

  /// 새 학기 시작: 학기 번호를 올리고, 새 학기 반은 열고 나머지는 숨겨요.
  /// 예전 앱(학기를 모르는 앱)에서도 새 학기 반만 보이게 visible도 같이 바꿔요.
  /// 설정 문서를 통째로 새로 써서 방학도 저절로 끝나요.
  Future<void> startSemester(List<Course> all, int semester) {
    final batch = _db.batch();
    for (final c in all) {
      final open = c.semester == semester;
      if (c.visible != open) {
        batch.update(_col.doc(c.id), {'visible': open, 'updatedAt': FieldValue.serverTimestamp()});
      }
    }
    batch.set(_config, {'semester': semester, 'startedAt': FieldValue.serverTimestamp()});
    return batch.commit();
  }

  /// 서버 확인을 [wait]까지만 기다려요. 인터넷이 없으면 Firestore는 폰에 먼저 저장해 두고 연결되면 올리는데,
  /// 그동안 Future가 끝나지 않아서 화면이 멈춘 것처럼 보이기 때문이에요.
  /// 서버가 확인했으면 true, 아직이면(나중에 올라감) false. 권한 오류 등은 그대로 던져요.
  static Future<bool> confirmedWithin(Future<void> write, {Duration wait = const Duration(seconds: 5)}) async {
    try {
      await write.timeout(wait);
      return true;
    } on TimeoutException {
      write.ignore();
      return false;
    }
  }
}

/// 다음 학기 사본: 같은 과정, 기수 +1, 일정 내용은 두고 날짜만 비움, 12주는 채워 둠, 숨김.
Course nextSemesterCopy(Course c, {required String id, required int semester}) {
  final weeks = [for (final w in c.weeks) w.copyWith(date: '')];
  while (weeks.length < defaultWeekCount) {
    weeks.add(const WeekInfo(date: ''));
  }
  return c.copyWith(
    id: id,
    term: '',
    // 새 학기에는 반장·총무를 새로 정해요(지난 권한은 새 반에 없음)
    chief: '',
    treasurer: '',
    chiefUid: '',
    treasurerUid: '',
    staff: const [],
    cohort: c.cohort > 0 ? c.cohort + 1 : 0,
    semester: semester,
    visible: false,
    weeks: weeks,
    extras: [for (final e in c.extras) e.copyWith(date: '')],
    na: const {},
  );
}
