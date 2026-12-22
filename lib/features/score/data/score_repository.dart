import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/models/course_template.dart';

/// 양육국이 바꾼 주 총점 (서버 `courses/{반}/scores/{uid}`의 weeks). 있으면 계산한 점수 대신 써요. [score]는 0 이하.
typedef ScoreChange = ({int score, String by, int at});

/// 한 주 검토 완료 (서버 `courses/{반}/reviews/{주차}`). [totals]는 검토할 때의 사람별 점수.
typedef Review = ({String by, Map<String, int> totals});

/// 검토한 뒤 점수가 달라졌거나 사람이 늘었는지
bool reviewChanged(Review r, Map<String, int> now) => now.entries.any((e) => r.totals[e.key] != e.value);

class ScoreRepository {
  ScoreRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _sub(String cid, String name) =>
      _db.collection('courses').doc(cid).collection(name);

  static Map<String, Map<int, ScoreChange>> _changes(QuerySnapshot<Map<String, dynamic>> s) => {
    for (final d in s.docs)
      if (d.data()['weeks'] case final Map<dynamic, dynamic> weeks)
        d.id: {
          for (final e in weeks.entries)
            if ((int.tryParse('${e.key}'), e.value) case (final int week, {'score': final int score}))
              week: (
                score: score,
                by: '${(e.value as Map)['by'] ?? ''}',
                at: (e.value as Map)['at'] is int ? (e.value as Map)['at'] as int : 0,
              ),
        },
  };

  static Map<int, Review> _reviews(QuerySnapshot<Map<String, dynamic>> s) => {
    for (final d in s.docs)
      if ((int.tryParse(d.id), d.data()['totals']) case (final int week, final Map<dynamic, dynamic> totals))
        week: (
          by: '${d.data()['by'] ?? ''}',
          totals: {
            for (final e in totals.entries)
              if (e.value case final int v) '${e.key}': v,
          },
        ),
  };

  /// 같은 사람의 바꾼 총점(문서의 weeks)을 주마다 합쳐요. 같은 주면 앞의 것이 먼저예요.
  static Map<String, Object?> mergeWeeks(List<Object?> docs) => {
    for (final d in docs.reversed)
      if (d is Map)
        for (final e in d.entries) '${e.key}': e.value,
  };

  Stream<Map<String, Map<int, ScoreChange>>> watchChanges(String cid) => _sub(cid, 'scores').snapshots().map(_changes);

  Stream<Map<int, Review>> watchReviews(String cid) => _sub(cid, 'reviews').snapshots().map(_reviews);

  Future<Map<String, Map<int, ScoreChange>>> fetchChanges(String cid) async =>
      _changes(await _sub(cid, 'scores').get());

  Future<Map<int, Review>> fetchReviews(String cid) async => _reviews(await _sub(cid, 'reviews').get());

  /// 그 주 총점 바꾸기. null이면 계산한 점수로 되돌려요.
  Future<void> saveChange(String cid, String uid, int week, ScoreChange? c) => _sub(cid, 'scores').doc(uid).set({
    'weeks': {
      '$week': c == null ? FieldValue.delete() : {'score': c.score, 'by': c.by, 'at': c.at},
    },
  }, SetOptions(merge: true));

  /// 그 주 검토 완료. null이면 검토 취소.
  Future<void> saveReview(String cid, int week, Review? r) {
    final doc = _sub(cid, 'reviews').doc('$week');
    return r == null ? doc.delete() : doc.set({'by': r.by, 'totals': r.totals, 'at': FieldValue.serverTimestamp()});
  }

  CollectionReference<Map<String, dynamic>> get _programs => _db.collection('programs');

  /// 저장한 과정 틀 전부 (과정 id → 틀)
  Stream<Map<String, CourseTemplate>> watchTemplates() =>
      _programs.snapshots().map((s) => {for (final d in s.docs) d.id: ?CourseTemplate.fromMap(d.data())});

  Future<void> saveTemplate(String id, CourseTemplate t, String by) =>
      _programs.doc(id).set({...t.toMap(), 'by': by, 'at': FieldValue.serverTimestamp()});
}
