import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 양육국이 내보낸 폰 하나 (서버 `out/{uid}`). 이 폰은 어느 반에도 기록을 올릴 수 없어요(firestore.rules).
typedef OutPerson = ({String uid, String name, String courseId, DateTime? at});

/// 양육국이 확인한 폰 명단 (서버 `roll/ok`, uids = {익명 uid: 확인한 때 밀리초}). 이름은 안 넣어요.
/// 반마다가 아니라 앱 전체에 하나라, 반을 옮기거나 새 학기가 돼도 다시 확인하지 않아요.
/// **문서가 없으면 null = 모두 확인된 것.** 문서는 앱이 아니라 `tool/dev/start_roll.py`가 만들어요.
class RollRepository {
  RollRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _ok => _db.collection('roll').doc('ok');

  CollectionReference<Map<String, dynamic>> get _outs => _db.collection('out');

  static const _server = GetOptions(source: Source.server);

  /// 한 번에 뺄 수 있는 수 (firestore.rules와 같아요. 명단을 통째로 잃지 않게)
  static const removeLimit = 20;

  static Set<String>? _uids(DocumentSnapshot<Map<String, dynamic>> d) {
    final uids = d.data()?['uids'];
    return uids is Map ? {for (final k in uids.keys) '$k'} : null;
  }

  /// 확인한 uid들. 못 읽으면(문서가 없거나 서버 규칙을 아직 안 올렸을 때) 예전처럼 모두 보이게 null.
  Stream<Set<String>?> watch() => _ok.snapshots().transform(
    StreamTransformer.fromHandlers(
      handleData: (d, out) => out.add(_uids(d)),
      handleError: (e, _, out) {
        debugPrint('확인한 사람 명단을 못 읽었어요: $e');
        out.add(null);
      },
    ),
  );

  /// 폰에 남은 값만 보고 있는지 (인터넷이 없을 때). 명단 구독을 같이 써서 더 읽지 않아요.
  Stream<bool> watchFromCache() => _ok.snapshots(includeMetadataChanges: true).map((d) => d.metadata.isFromCache);

  /// 명단을 쓰고 있는지. 없는 문서를 고치면 batch가 통째로 거절돼서 먼저 확인해요. 인터넷이 없으면 예외.
  Future<bool> isOn() async {
    try {
      return _uids(await _ok.get(_server)) != null;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  /// 이 폰이 확인을 기다리는지. 서버는 기다리는 폰에게만 이 자리를 읽게 해 줘요(문서는 없어요).
  /// 확인됐거나, 명단을 안 쓰거나, 인터넷이 없으면 false.
  Future<bool> isWaiting(String uid) async {
    try {
      await _db.collection('waiting').doc(uid).get(_server);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// [cutoff]보다 먼저 확인한 폰들. 명단을 안 쓰면 빈 목록.
  Future<List<String>> confirmedBefore(DateTime cutoff) async {
    final uids = (await _ok.get(_server)).data()?['uids'];
    return [
      if (uids is Map)
        for (final e in uids.entries)
          if (e.value case final num at when at < cutoff.millisecondsSinceEpoch) '${e.key}',
    ];
  }

  void addTo(WriteBatch batch, Iterable<String> uids) {
    final now = DateTime.now().millisecondsSinceEpoch;
    batch.update(_ok, {for (final u in uids) 'uids.$u': now});
  }

  void removeFrom(WriteBatch batch, Iterable<String> uids) =>
      batch.update(_ok, {for (final u in uids) 'uids.$u': FieldValue.delete()});

  /// 확인: 여러 명도 한 번에
  Future<void> confirm(Iterable<String> uids) async {
    if (uids.isEmpty) return;
    final batch = _db.batch();
    addTo(batch, uids);
    await batch.commit();
  }

  /// 확인 취소 (실행 취소)
  Future<void> unconfirm(Iterable<String> uids) async {
    final all = uids.toList();
    for (var i = 0; i < all.length; i += removeLimit) {
      final batch = _db.batch();
      removeFrom(batch, all.skip(i).take(removeLimit));
      await batch.commit();
    }
  }

  DocumentReference<Map<String, dynamic>> outDoc(String uid) => _outs.doc(uid);

  /// 내보낸 사람들 (최근 것 먼저)
  Stream<List<OutPerson>> watchOut() => _outs.snapshots().map(
    (s) =>
        [for (final d in s.docs) _out(d.id, d.data())]
          ..sort((a, b) => (b.at ?? DateTime.now()).compareTo(a.at ?? DateTime.now())),
  );

  static OutPerson _out(String uid, Map<String, dynamic> m) {
    String str(String key) => m[key] is String ? m[key] as String : '';
    final at = m['at'];
    return (uid: uid, name: str('name'), courseId: str('course'), at: at is Timestamp ? at.toDate() : null);
  }
}
