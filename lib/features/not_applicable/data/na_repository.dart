import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/models/course.dart';
import '../../course/data/course_repository.dart';

/// 저장할 때 실제로 바꾼 칸 하나: 어느 반, 어느 칸, 바꾼 값
typedef NaChange = ({String cid, NaCell cell, bool on});

/// '해당 없는 항목' 쓰기 (반 문서 `courses/{id}`의 `na`). 양육국만 쓸 수 있어요(firestore.rules).
///
/// transaction이라 모든 반이 함께 저장되거나 하나도 안 돼요. 서버의 지금 값을 보고 바꾼 칸만 적어서,
/// 다른 양육국 사람이 그사이 정한 칸은 그대로예요. 인터넷이 없으면 줄을 세우지 않고 실패해요.
class NaRepository {
  NaRepository(this._db);

  final FirebaseFirestore _db;

  static const _limit = Duration(seconds: 15);

  /// [want]의 칸들을 그 칸이 있는 반마다 켜거나 꺼요. 실제로 바꾼 것만 돌려줘요([undo]에 써요).
  /// [onTry]는 서버에 보내기 바로 전에 그 목록을 알려요. 시간이 지나 실패로 끝났는데 뒤늦게 저장될 때 써요.
  Future<List<NaChange>> save(Iterable<String> cids, Map<NaCell, bool> want, {void Function(List<NaChange>)? onTry}) =>
      _write(
        cids,
        (c) => {
          for (final MapEntry(key: cell, value: on) in want.entries)
            if (c.na.contains(cell) != on && (!on || c.hasNaPart(cell))) cell: on,
        },
        onTry,
      );

  /// [save]가 바꾼 칸 중 아직 그 값인 것만 되돌려요
  Future<void> undo(List<NaChange> changes) => _write(
    {for (final x in changes) x.cid},
    (c) => {
      for (final x in changes)
        if (x.cid == c.id && c.na.contains(x.cell) == x.on) x.cell: !x.on,
    },
  );

  Future<List<NaChange>> _write(
    Iterable<String> cids,
    Map<NaCell, bool> Function(Course) change, [
    void Function(List<NaChange>)? onTry,
  ]) => _db
      .runTransaction((tx) async {
        final col = _db.collection('courses');
        // 다 읽은 다음에 써요
        final docs = await Future.wait([for (final id in cids) tx.get(col.doc(id))]);
        final done = <NaChange>[];
        for (final d in docs) {
          final data = d.data();
          final course = data == null ? null : CourseRepository.parseCourse(d.id, data);
          final cells = course == null ? const <NaCell, bool>{} : change(course);
          if (cells.isEmpty) continue;
          tx.update(d.reference, {
            for (final MapEntry(key: c, value: on) in cells.entries)
              'na.${c.sunday}.${c.itemId}.${c.partId}': on ? true : FieldValue.delete(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          for (final MapEntry(key: cell, value: on) in cells.entries) {
            done.add((cid: d.id, cell: cell, on: on));
          }
        }
        onTry?.call(done);
        return done;
      }, timeout: _limit)
      .timeout(_limit);
}
