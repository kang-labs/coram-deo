import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 양육국 신분. 저장 키는 [name]이라 이름을 바꾸지 마세요(firestore.rules의 role과 같아요).
enum StaffRole {
  director('양육국장'),
  member('양육국원');

  const StaffRole(this.label);

  final String label;

  static StaffRole? fromName(Object? name) {
    for (final r in values) {
      if (r.name == name) return r;
    }
    return null;
  }
}

/// 양육국 한 사람 (서버 `staff/{구글 로그인 uid}`) 또는 등록을 기다리는 사람(`staffRequests/{uid}`, [role]이 null)
@immutable
class StaffEntry {
  const StaffEntry({required this.uid, required this.name, required this.email, this.role});

  final String uid;
  final String name;
  final String email;
  final StaffRole? role;

  factory StaffEntry.fromDoc(String uid, Map<String, dynamic>? m) => StaffEntry(
    uid: uid,
    name: m?['name'] is String ? m!['name'] as String : '',
    email: m?['email'] is String ? m!['email'] as String : '',
    role: StaffRole.fromName(m?['role']),
  );
}

class StaffRepository {
  StaffRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _staff => _db.collection('staff');
  CollectionReference<Map<String, dynamic>> get _requests => _db.collection('staffRequests');

  static List<StaffEntry> _entries(QuerySnapshot<Map<String, dynamic>> s) =>
      [for (final d in s.docs) StaffEntry.fromDoc(d.id, d.data())]..sort((a, b) => a.name.compareTo(b.name));

  /// 이 계정의 양육국 신분 (아니면 null). 오프라인에서 모르는 '없음'은 건너뛰어요.
  Stream<StaffRole?> watchRole(String uid) => _staff
      .doc(uid)
      .snapshots(includeMetadataChanges: true)
      .where((d) => d.exists || !d.metadata.isFromCache)
      .map((d) => StaffEntry.fromDoc(d.id, d.data()).role)
      .distinct();

  /// 양육국 전체: 국장 먼저, 그 안에서 가나다순
  Stream<List<StaffEntry>> watchAll() => _staff.snapshots().map((s) {
    final all = _entries(s);
    return [
      for (final r in StaffRole.values)
        for (final e in all)
          if (e.role == r) e,
    ];
  });

  /// 등록을 기다리는 사람들
  Stream<List<StaffEntry>> watchRequests() => _requests.snapshots().map(_entries);

  /// 구글로 로그인한 본인: 아직 양육국이 아니면 기다리는 사람으로 올려요
  Future<void> request(String uid, String name, String email) async {
    if ((await _staff.doc(uid).get(const GetOptions(source: Source.server))).exists) return;
    await _requests.doc(uid).set({'name': name, 'email': email, 'at': FieldValue.serverTimestamp()});
  }

  /// 국원·국장으로 정하기 (기다리는 사람 목록에서는 빠져요)
  Future<void> save(StaffEntry e, StaffRole role) =>
      (_db.batch()
            ..set(_staff.doc(e.uid), {
              'name': e.name,
              'email': e.email,
              'role': role.name,
              'at': FieldValue.serverTimestamp(),
            })
            ..delete(_requests.doc(e.uid)))
          .commit();

  Future<void> remove(String uid) => _staff.doc(uid).delete();

  Future<void> rejectRequest(String uid) => _requests.doc(uid).delete();
}
