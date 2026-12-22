import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 공지 하나 (서버 `notices/{id}`)
@immutable
class Notice {
  const Notice({
    required this.id,
    required this.title,
    required this.body,
    required this.courseIds,
    required this.by,
    this.at,
  });

  final String id;
  final String title;
  final String body;

  /// 받는 반. 비면 전체.
  final List<String> courseIds;
  final String by;
  final DateTime? at;

  bool isFor(String? courseId) => courseIds.isEmpty || courseIds.contains(courseId);

  /// 제목이 없거나 모양이 다르면 null(건너뜀)
  static Notice? fromDoc(String id, Map<String, dynamic> m) {
    final title = m['title'], at = m['at'], ids = m['courseIds'];
    if (title is! String || title.isEmpty) return null;
    return Notice(
      id: id,
      title: title,
      body: m['body'] is String ? m['body'] as String : '',
      courseIds: [if (ids is List) ...ids.whereType<String>()],
      by: m['by'] is String ? m['by'] as String : '',
      at: at is Timestamp ? at.toDate() : null,
    );
  }
}

class NoticeRepository {
  NoticeRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col => _db.collection('notices');

  /// 최근 공지 30개 (새것 먼저)
  Stream<List<Notice>> watchRecent() => _col
      .orderBy('at', descending: true)
      .limit(30)
      .snapshots()
      .map((s) => [for (final d in s.docs) ?Notice.fromDoc(d.id, d.data())]);

  String newId() => _col.doc().id;

  Future<void> add(Notice n) => _col.doc(n.id).set({
    'title': n.title,
    'body': n.body,
    'courseIds': n.courseIds,
    'by': n.by,
    'at': FieldValue.serverTimestamp(),
  });

  /// 하나 읽기 (폰 알림을 눌렀을 때). 지워졌으면 null.
  Future<Notice?> fetch(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? Notice.fromDoc(d.id, d.data()!) : null;
  }

  Future<void> remove(String id) => _col.doc(id).delete();
}
