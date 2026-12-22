import 'package:cloud_firestore/cloud_firestore.dart';

/// 받은 피드백 하나 (서버 `feedback/{id}`)
typedef FeedbackEntry = ({String id, String text, String name, String course, DateTime? at});

class FeedbackRepository {
  FeedbackRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection('feedback');

  String newId() => _col.doc().id;

  /// 이 폰 사람이 보내기 ([uid]는 익명 로그인)
  Future<void> add(
    String id, {
    required String uid,
    required String text,
    required String name,
    required String course,
  }) =>
      _col.doc(id).set({'text': text, 'name': name, 'uid': uid, 'course': course, 'at': FieldValue.serverTimestamp()});

  /// 관리자: 최근 100개, 새것 먼저
  Stream<List<FeedbackEntry>> watchRecent() => _col
      .orderBy('at', descending: true)
      .limit(100)
      .snapshots()
      .map(
        (s) => [
          for (final d in s.docs)
            (
              id: d.id,
              text: '${d.data()['text'] ?? ''}',
              name: '${d.data()['name'] ?? ''}',
              course: '${d.data()['course'] ?? ''}',
              at: d.data()['at'] is Timestamp ? (d.data()['at'] as Timestamp).toDate() : null,
            ),
        ],
      );

  Future<void> remove(String id) => _col.doc(id).delete();
}
