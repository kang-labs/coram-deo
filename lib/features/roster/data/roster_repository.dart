import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../../core/device_kind.dart';
import '../../../core/models/course.dart';
import '../../newcomer/data/roll_repository.dart';
import '../../record/data/course_record.dart';
import '../../record/data/fixes.dart';
import '../../score/data/score_repository.dart';
import 'name_letters.dart';
import 'staff_name.dart';
import 'tx_batch.dart';

/// 반 사람 한 명의 출석부 (서버 `courses/{반}/members/{익명 uid}`)
@immutable
class Member {
  const Member({
    required this.uid,
    required this.name,
    required this.record,
    this.updatedAt,
    this.device,
    this.older = const [],
    this.fixes = Fixes.empty,
    this.staffName,
    this.ask,
    String? rawName,
  }) : rawName = rawName ?? name;

  final String uid;

  /// 보여 줄 이름 (양육국이 정해 줬으면 그 이름)
  final String name;

  /// 폰이 올린 이름 그대로
  final String rawName;

  /// 양육국이 정해 준 이름
  final StaffName? staffName;

  /// 양육국이 '다른 사람'이라고 해서 본인에게 글자를 묻는 문서([NameLetters.idOf]). 이런 폰은 이름이 같아도 합치지 않아요.
  final String? ask;

  /// 서버 원본. 화면·점수·엑셀은 [shownIn]을 봐요(옛 버전 앱이 다시 올렸을 때도 고친 값이 보이게).
  final CourseRecord record;

  /// 양육국이 고친 칸
  final Fixes fixes;

  /// 고친 칸을 겹친 기록. 한 번만 계산해 둬요.
  CourseRecord get shown => fixes.isEmpty ? record : _shownCache[this] ??= fixes.applyTo(record);

  static final _shownCache = Expando<CourseRecord>('shown');

  /// [course] 출석부에 보여 줄 기록: [shown]에 '해당 없는 항목'까지 겹친 것. 화면·점수·엑셀은 이것을 봐요.
  CourseRecord shownIn(Course course) {
    if (course.na.isEmpty) return shown;
    final cached = _shownInCache[this];
    if (cached != null && identical(cached.$1, course)) return cached.$2;
    final record = shown.withNa(course);
    _shownInCache[this] = (course, record);
    return record;
  }

  static final _shownInCache = Expando<(Course, CourseRecord)>('shownIn');

  final DateTime? updatedAt;

  /// 올린 기기 종류 (시험 운영 기간에만 써요, [collectDeviceKind]). 없거나 꺼져 있으면 null.
  final DeviceKind? device;

  /// 같은 이름으로 남은 예전 문서들 (최근 것 먼저). 앱을 다시 깔았거나 동명이인일 때 생겨요.
  final List<Member> older;

  /// 양육국이 이름을 [given]으로 정한 뒤의 모습
  Member renamed(StaffName given) => Member(
    uid: uid,
    name: given.name,
    record: record,
    updatedAt: updatedAt,
    device: device,
    older: older,
    fixes: fixes,
    staffName: given,
    ask: ask,
  );

  Member withOlder(List<Member> older) => Member(
    uid: uid,
    name: name,
    record: record,
    updatedAt: updatedAt,
    device: device,
    older: older,
    fixes: fixes,
    staffName: staffName,
    ask: ask,
    rawName: rawName,
  );

  /// 서버 문서 하나. 모양이 다르면 null(건너뜀).
  static Member? fromDoc(String uid, Map<String, dynamic> m, [StaffFixes fixed = noFixes]) {
    final name = m['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final u = m['updatedAt'];
    return Member(
      uid: uid,
      name: fixed.name?.of(name.trim()) ?? name.trim(),
      rawName: name.trim(),
      staffName: fixed.name,
      ask: fixed.ask,
      record: m['record'] is Map ? CourseRecord.fromJson(jsonEncode(m['record'])) : CourseRecord.empty,
      updatedAt: u is Timestamp ? u.toDate() : null,
      // 끄면 예전 앱이 올려 둔 값도 안 보여 주고, 반을 옮길 때 새 사본에 안 넣어요
      device: collectDeviceKind ? DeviceKind.fromCode(m['device']) : null,
      fixes: fixed.cells,
    );
  }
}

/// `fixes/{uid}` 문서 하나: 양육국이 고친 칸, 정해 준 이름, 본인에게 글자를 묻는 문서
typedef StaffFixes = ({Fixes cells, StaffName? name, String? ask});

const StaffFixes noFixes = (cells: Fixes.empty, name: null, ask: null);

StaffFixes _staffFixes(Map<String, dynamic>? m) => (
  cells: Fixes.fromMap(m?['cells']),
  name: StaffName.fromMap(m),
  ask: m?['ask'] is String ? m!['ask'] as String : null,
);

/// 반 문서들을 출석부에 넣을 사람(확인됨)과 새로 들어온 사람(확인 전)으로 나눠요. [roll]이 null이면 모두 확인된 것.
/// 꼭 같은 이름을 합치기 전에 나눠요: 모르는 사람이 같은 이름으로 들어와도 원래 사람을 가리지 않게.
/// 새로 들어온 사람은 합치지 않고 폰마다 하나씩이에요.
({List<Member> members, List<Member> newcomers}) splitByRoll(Iterable<Member> docs, Set<String>? roll) {
  bool ok(Member m) => roll == null || roll.contains(m.uid);
  return (
    members: latestByName(docs.where(ok)),
    newcomers: [
      for (final m in docs)
        if (!ok(m)) m,
    ]..sort((a, b) => a.name.compareTo(b.name)),
  );
}

/// 창을 열어 둔 사이 사람이 빠지거나 이름이 바뀌어서, 보고 정한 일을 그대로 하면 안 될 때. 아무것도 안 바꿔요.
class ScreenOutdated implements Exception {
  const ScreenOutdated();

  static const message = '그사이 출석부가 바뀌었어요. 창을 닫고 다시 해 주세요.';
}

/// 글자를 물어본 것 (되돌리기용): 글자 문서, 물어본 폰들, 그 폰들의 전에 쓰던 이름들([StaffName.from])
typedef AskedLetters = ({String id, List<String> asked, Map<String, List<String>> from});

/// 이름을 못 바꾸는 까닭
enum RenameProblem {
  length('이름을 1~20자로 적어 주세요.'),
  taken('이 반에 이미 있는 이름이에요.'),
  leader('반장·총무를 먼저 다시 정해 주세요.');

  const RenameProblem(this.message);

  final String message;

  /// [names] = uid마다 새 이름(둘을 서로 바꿀 때는 둘 다), [docs] = 그 반 문서 전부(확인 전인 사람까지). 바꿔도 되면 null.
  static RenameProblem? of(Course course, List<Member> docs, Map<String, String> names) {
    if (names.values.any((n) => n.trim().isEmpty || n.trim().length > StaffName.maxLength)) return length;
    final used = {
      for (final d in docs)
        if (!names.containsKey(d.uid)) normalizeName(d.name),
    };
    if (!names.values.map(normalizeName).every(used.add)) return taken;
    return losesRole(course, docs.where((d) => names.containsKey(d.uid))) ? leader : null;
  }

  /// 이름으로 반장을 정하던 예전 반(uid 없음)은 이름이 바뀌면 역할이 풀려요
  static bool losesRole(Course course, Iterable<Member> people) =>
      course.chiefUid.isEmpty &&
      course.treasurerUid.isEmpty &&
      course.staff.isEmpty &&
      people.any((d) => course.leaderRole('', d.name) != null);
}

/// 같은 이름(띄어쓰기 무시)은 가장 최근 것만 남기고 이름 가나다순으로. 나머지는 [Member.older]에 담아요.
/// 앱을 다시 깔면 익명 uid가 바뀌어 같은 사람 문서가 둘이 될 수 있어서예요.
/// 양육국이 '다른 사람'이라고 한 폰([Member.ask])은 따로 둬요.
List<Member> latestByName(Iterable<Member> members) {
  final byName = <String, List<Member>>{};
  for (final m in members) {
    byName.putIfAbsent('${normalizeName(m.name)}${m.ask == null ? '' : '\n${m.uid}'}', () => []).add(m);
  }
  DateTime at(Member m) => m.updatedAt ?? DateTime(0);
  return [
    for (final group in byName.values)
      (group..sort((a, b) => at(b).compareTo(at(a)))).first.withOlder(List.unmodifiable(group.skip(1))),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

/// 관리자 '사용자 관리' 한 줄: 어느 반의 누구인지.
/// [phoneCid]는 옮기기 상자가 있는 반 = 그 폰이 아직 고른 채로 있는 반(앱을 열면 새 반으로 바뀌어요). 없으면 null.
typedef UserEntry = ({Course course, Member member, String? phoneCid});

/// 사용자 관리 목록 순서: 이름 가나다순, 같은 이름이면 반 순서
List<UserEntry> sortUsers(Iterable<UserEntry> users) => users.toList()
  ..sort((a, b) {
    final n = a.member.name.compareTo(b.member.name);
    return n != 0 ? n : a.course.order.compareTo(b.course.order);
  });

/// 이름 검색 (띄어쓰기·대소문자 무시, 일부만 맞아도). 빈 검색이면 전부.
bool nameMatches(String name, String query) {
  final q = normalizeName(query);
  return q.isEmpty || normalizeName(name).contains(q);
}

/// [target]에게 기록을 가져와 줄 수 있는 같은 반 문서들. 같은 이름(예전 기록)을 먼저, 나머지는 이름순.
/// [courseMembers]는 그 반 출석부(같은 이름은 [Member.older]에 담긴 것)예요. 기록이 빈 문서는 빼요.
({List<Member> sameName, List<Member> others}) importCandidates(List<Member> courseMembers, Member target) {
  final key = normalizeName(target.name);
  final docs = [
    for (final m in courseMembers) ...[m, ...m.older],
  ].where((d) => d.uid != target.uid && !d.record.isEmpty);
  final same = [
    for (final d in docs)
      if (normalizeName(d.name) == key) d,
  ];
  final others = [
    for (final d in docs)
      if (normalizeName(d.name) != key) d,
  ]..sort((a, b) => a.name.compareTo(b.name));
  return (sameName: same, others: others);
}

/// 출석부 순서: 반장 → 총무 → 나머지 이름 가나다순. 반장·총무 줄 이름 아래에 보일 역할 글도 같이.
List<({Member member, String? role})> rosterOrder(List<Member> members, Course course) {
  int rank(String? role) => switch (role) {
    '반장' => 0,
    '총무' => 1,
    _ => 2,
  };
  final rows = [for (final m in members) (member: m, role: course.leaderRole(m.uid, m.name))];
  rows.sort((a, b) {
    final r = rank(a.role).compareTo(rank(b.role));
    return r != 0 ? r : a.member.name.compareTo(b.member.name);
  });
  return rows;
}

/// 반 사람 기록 올리기·보기, 반장·총무 지정
class RosterRepository {
  RosterRepository(this._db);

  final FirebaseFirestore _db;
  late final _roll = RollRepository(_db);

  DocumentReference<Map<String, dynamic>> _course(String cid) => _db.collection('courses').doc(cid);

  /// 내 기록 올리기 (익명 uid 자리). 기록이 비어도 이름은 올려서 반장 출석부에 보이게 해요.
  /// [device]가 있으면 기기 종류도 같이 올려요(시험 운영 기간에만).
  Future<void> upload(String cid, String uid, String name, CourseRecord record, {DeviceKind? device}) => _course(cid)
      .collection('members')
      .doc(uid)
      .set({
        'name': name,
        'record': jsonDecode(record.toJson()),
        'device': ?device?.code,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// 내 문서 지우기 (반을 바꿀 때)
  Future<void> removeMine(String cid, String uid) => _course(cid).collection('members').doc(uid).delete();

  DocumentReference<Map<String, dynamic>> _restore(String cid, String uid) =>
      _course(cid).collection('restores').doc(uid);

  /// 관리자가 돌려준 예전 기록 (없으면 null). 오프라인 캐시로 판단하지 않게 서버에서만 읽어요(실패하면 예외).
  Future<CourseRecord?> readRestore(String cid, String uid) async {
    final d = await _restore(cid, uid).get(const GetOptions(source: Source.server));
    final r = d.data()?['record'];
    return d.exists ? (r is Map ? CourseRecord.fromJson(jsonEncode(r)) : CourseRecord.empty) : null;
  }

  /// 돌려받은 기록을 폰에 합친 뒤 상자를 비워요
  Future<void> clearRestore(String cid, String uid) => _restore(cid, uid).delete();

  DocumentReference<Map<String, dynamic>> _move(String cid, String uid) => _course(cid).collection('moves').doc(uid);

  /// 상자 문서의 기록 (없거나 모양이 다르면 빈 기록)
  static CourseRecord _boxRecord(DocumentSnapshot<Map<String, dynamic>> d) {
    final r = d.data()?['record'];
    return r is Map ? CourseRecord.fromJson(jsonEncode(r)) : CourseRecord.empty;
  }

  /// 관리자가 남긴 반 옮기기 (없으면 null): 옮길 반 id와 같이 들고 갈 예전 기록. 서버에서만 읽어요(실패하면 예외).
  Future<({String to, CourseRecord record})?> readMove(String cid, String uid) async {
    final d = await _move(cid, uid).get(const GetOptions(source: Source.server));
    final to = d.data()?['to'];
    return d.exists && to is String && to.isNotEmpty ? (to: to, record: _boxRecord(d)) : null;
  }

  /// 새 반으로 옮긴 뒤: 옛 반의 옮기기 상자·내 출석부·반장 인정을 한 번에 지워요.
  Future<void> finishMove(String cid, String uid) =>
      (_db.batch()
            ..delete(_move(cid, uid))
            ..delete(_course(cid).collection('members').doc(uid))
            ..delete(_course(cid).collection('leaders').doc(uid)))
          .commit();

  /// 서버에 내 문서가 아직 있는지. 오프라인 캐시로 잘못 판단하지 않게 서버에서만 읽어요(실패하면 예외).
  Future<bool> mineExists(String cid, String uid) async =>
      (await _course(cid).collection('members').doc(uid).get(const GetOptions(source: Source.server))).exists;

  CollectionReference<Map<String, dynamic>> _names(String cid) => _course(cid).collection('names');

  CollectionReference<Map<String, dynamic>> _fixes(String cid) => _course(cid).collection('fixes');

  static Map<String, StaffFixes> _fixesOf(QuerySnapshot<Map<String, dynamic>> s) => {
    for (final d in s.docs) d.id: _staffFixes(d.data()),
  };

  static List<Member> _docsOf(QuerySnapshot<Map<String, dynamic>> s, Map<String, StaffFixes> fixes) => [
    for (final d in s.docs) ?Member.fromDoc(d.id, d.data(), fixes[d.id] ?? noFixes),
  ];

  /// 확인된 반 사람 전부 + 양육국이 고친 칸 (반장·총무·양육국·관리자만 읽을 수 있어요).
  /// 고친 칸을 못 읽어도(서버 규칙을 아직 안 올렸을 때) 출석부는 보여요.
  Stream<List<Member>> watchMembers(String cid) {
    QuerySnapshot<Map<String, dynamic>>? members;
    Map<String, StaffFixes>? fixes;
    ({Set<String>? uids})? roll;
    final subs = <StreamSubscription<void>>[];
    late final StreamController<List<Member>> out;
    void emit() {
      if (members != null && fixes != null && roll != null) {
        out.add(splitByRoll(_docsOf(members!, fixes!), roll!.uids).members);
      }
    }

    out = StreamController(
      onListen: () {
        subs
          ..add(
            _roll.watch().listen((uids) {
              roll = (uids: uids);
              emit();
            }),
          )
          ..add(
            _course(cid).collection('members').snapshots().listen((s) {
              members = s;
              emit();
            }, onError: out.addError),
          )
          ..add(
            _fixes(cid).snapshots().listen(
              (s) {
                fixes = _fixesOf(s);
                emit();
              },
              onError: (Object e) {
                debugPrint('고친 칸을 못 읽었어요: $e');
                fixes ??= const {};
                emit();
              },
            ),
          );
      },
      onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
    );
    return out.stream;
  }

  /// 내 기록에서 양육국이 고친 칸과 정해 준 이름. 서버에서 확인하지 못한 '없음'은 null(폰에 보관한 것을 그대로 써요).
  Stream<StaffFixes?> watchMyFixes(String cid, String uid) =>
      _fixes(cid).doc(uid).snapshots().map((d) => !d.exists && d.metadata.isFromCache ? null : _staffFixes(d.data()));

  /// 양육국: 한 칸 고치기. 원본을 바꾸고 누가 언제 무엇을 고쳤는지 남겨요. [value]가 비면 비움으로 고쳐요.
  Future<void> setFix(String cid, Member m, CellRef cell, Object? value, String by) {
    final prev = m.fixes.at(cell.$1, cell.$2, cell.$3);
    final FixCell fix = (
      value: value ?? '',
      by: by,
      at: DateTime.now().millisecondsSinceEpoch,
      // 두 번 고쳐도 맨 처음 본인이 적은 값으로 되돌릴 수 있게
      old: prev == null ? m.record.raw(cell.$1, cell.$2, cell.$3) : prev.old,
    );
    return (_db.batch()
          ..set(_fixes(cid).doc(m.uid), {
            'cells': Fixes({cell: fix}).toMap(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          ..update(_course(cid).collection('members').doc(m.uid), {
            _recordCell(cell): value == null || value == 0 || value == '' ? FieldValue.delete() : value,
          }))
        .commit();
  }

  /// 양육국: 고친 칸 되돌리기 (원본을 고치기 전 값으로, 본인이 다시 바꿀 수 있어요)
  Future<void> clearFix(String cid, Member m, CellRef cell) {
    final batch = _db.batch()
      ..update(_fixes(cid).doc(m.uid), {
        'cells.${cell.$1}.${cell.$2}.${cell.$3}': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    // 고친 뒤 옛 버전 앱이 새 값을 올렸으면 그 값을 그대로 둬요
    if (m.fixes.stillFixed(m.record, cell)) {
      batch.update(_course(cid).collection('members').doc(m.uid), {
        _recordCell(cell): m.fixes.at(cell.$1, cell.$2, cell.$3)?.old ?? FieldValue.delete(),
      });
    }
    return batch.commit();
  }

  /// 서버 필드 길 (id에는 점이 없어요: course_defaults의 newItemId)
  static String _recordCell(CellRef cell) => 'record.${cell.$1}.${cell.$2}.${cell.$3}';

  /// 출석부에서 빠지는 문서([uids])의 고친 칸·바꾼 총점을 [batch]에서 지우고, [to]가 있으면 그쪽으로 합쳐 옮겨요.
  /// 이미 [to]에 있는 값이 먼저예요. [course]가 있으면 그 반에 있는 칸만 옮겨요(반 옮기기).
  Future<void> _passFixes(
    WriteBatch batch,
    String cid,
    Iterable<String> uids, {
    ({String cid, String uid})? to,
    Course? course,
    StaffName? name,
  }) async {
    CollectionReference<Map<String, dynamic>> scores(String c) => _course(c).collection('scores');
    if (to != null) {
      const server = GetOptions(source: Source.server);
      final sources = [(cid: to.cid, uid: to.uid), for (final u in uids) (cid: cid, uid: u)];
      final (fixDocs, scoreDocs) = await (
        Future.wait([for (final s in sources) _fixes(s.cid).doc(s.uid).get(server)]),
        Future.wait([for (final s in sources) scores(s.cid).doc(s.uid).get(server)]),
      ).wait;
      var fixes = Fixes.empty;
      for (final d in fixDocs) {
        final f = _staffFixes(d.data());
        fixes = fixes.fillFrom(f.cells);
        name ??= f.name;
      }
      if (course != null) fixes = fixes.onlyFor(course);
      // 이 폰에 글자를 묻는 중이었어도 기록을 이으면 안 물어요 (통째로 써서 ask가 빠져요)
      if (!fixes.isEmpty || name != null || _staffFixes(fixDocs.first.data()).ask != null) {
        batch.set(_fixes(to.cid).doc(to.uid), {
          'cells': fixes.toMap(),
          ...?name?.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      final weeks = ScoreRepository.mergeWeeks([for (final d in scoreDocs) d.data()?['weeks']]);
      if (weeks.isNotEmpty) batch.set(scores(to.cid).doc(to.uid), {'weeks': weeks});
    }
    for (final u in uids) {
      batch
        ..delete(_fixes(cid).doc(u))
        ..delete(scores(cid).doc(u));
    }
  }

  /// 관리자 화면: 반 기록을 미리 한 번 받아 폰 캐시에 넣어 둬요. 출석부를 열 때 캐시가 먼저 바로 보여요.
  Future<void> prefetchMembers(String cid) async {
    try {
      await _course(cid).collection('members').get();
    } catch (_) {
      // 미리 받기는 실패해도 괜찮아요(열 때 다시 받아요)
    }
  }

  /// 이 폰(uid)이 이 반 반장·총무로 인정됐는지
  Stream<bool> watchIsLeader(String cid, String uid) =>
      _course(cid).collection('leaders').doc(uid).snapshots().map((d) => d.exists);

  // ── 관리자 ──

  /// 출석부에서 [m]의 폰만 빼요. 이름이 같은 다른 폰은 건드리지 않아요(동명이인일 수 있어요).
  /// 다른 반(숨긴 반, 지난 학기 반까지)에도 없으면 확인도 풀어서, 다시 올리면 새로 들어온 사람으로 보여요.
  Future<void> removeMember(String cid, Member m) async {
    final unconfirm = await _roll.isOn() && !await _inOtherClass(m.uid, except: cid);
    final batch = _db.batch()
      ..delete(_course(cid).collection('members').doc(m.uid))
      ..delete(_course(cid).collection('leaders').doc(m.uid));
    await _clearLeaders(batch, cid, {m.uid: ''});
    await _passFixes(batch, cid, [m.uid]);
    if (unconfirm) _roll.removeFrom(batch, [m.uid]);
    await batch.commit();
  }

  /// [uid] 폰의 문서가 [except] 말고 다른 반에도 있는지 (모든 반을 서버에서). 못 읽으면 있는 것으로 봐요.
  Future<bool> _inOtherClass(String uid, {required String except}) async {
    const server = GetOptions(source: Source.server);
    try {
      final courses = await _db.collection('courses').get(server);
      final docs = await Future.wait([
        for (final c in courses.docs)
          if (c.id != except) _course(c.id).collection('members').doc(uid).get(server),
      ]);
      return docs.any((d) => d.exists);
    } catch (e) {
      debugPrint('다른 반에 있는지 못 읽어서 확인은 그대로 둬요: $e');
      return true;
    }
  }

  /// 새로 들어온 사람 [m] 내보내기: [cid] 반에서 빼고, 이 폰이 어느 반에도 다시 못 올리게 해요.
  /// 되돌릴 수 있게 사본을 남겨요. 그 사람 폰의 기록은 그대로예요.
  Future<void> expel(String cid, Member m, String by) async {
    final batch = _db.batch()
      ..set(_roll.outDoc(m.uid), {
        'name': m.rawName,
        'course': cid,
        'record': jsonDecode(m.record.toJson()),
        'by': by,
        'at': FieldValue.serverTimestamp(),
      })
      ..delete(_course(cid).collection('members').doc(m.uid))
      ..delete(_course(cid).collection('leaders').doc(m.uid));
    await _clearLeaders(batch, cid, {m.uid: ''});
    await batch.commit();
  }

  /// 내보내기 되돌리기: 다시 올릴 수 있게 하고, 새로 들어온 사람으로 돌려놔요.
  /// 반이 없어졌거나 그사이 다시 올렸으면 막은 것만 풀어요.
  Future<void> readmit(String uid) async {
    const server = GetOptions(source: Source.server);
    final out = (await _roll.outDoc(uid).get(server)).data();
    if (out == null) return;
    final batch = _db.batch()..delete(_roll.outDoc(uid));
    final cid = out['course'], name = out['name'];
    if (cid is String && cid.isNotEmpty && name is String && name.isNotEmpty) {
      final member = _course(cid).collection('members').doc(uid);
      final (course, there) = await (_course(cid).get(server), member.get(server)).wait;
      if (course.exists && !there.exists) {
        batch.set(member, {
          'name': name,
          'record': out['record'] is Map ? out['record'] : const <String, dynamic>{},
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }
    await batch.commit();
  }

  /// 양육국: 이름 정해 주기([names] = 사람마다 새 이름, 둘을 서로 바꿀 때는 둘 다)와 [confirm]한 폰 확인을 한 번에.
  /// 정한 이름은 fixes에 둬서 옛 앱이 옛 이름을 다시 올려도 남아요. 옛 앱에도 바로 보이게 members에도 써요.
  /// [docs]는 그 반 문서 전부. 부르기 전에 [RenameProblem.of]로 확인해요.
  /// 돌려주는 값을 다시 넣으면 되돌려져요([docs]도 함께, 그때는 [unconfirm]).
  Future<({List<Member> docs, Map<Member, String> names})> rename(
    String cid,
    List<Member> docs,
    Map<Member, String> names, {
    Iterable<String> confirm = const [],
    Iterable<String> unconfirm = const [],
  }) async {
    final rollOn = (confirm.isNotEmpty || unconfirm.isNotEmpty) && await _roll.isOn();
    final typed = {
      for (final MapEntry(key: m, value: name) in names.entries)
        if (name.trim() != m.name) m: name.trim(),
    };
    // 창을 연 사이 남이 이름을 바꾸거나 글자를 물었을 수 있어서, 바꿀 사람과 글자 문서의 사람은 transaction 안에서 다시 읽어요
    return _db.runTransaction((tx) async {
      final now = {for (final d in docs) d.uid: d};
      final changed = <String, Member>{};
      final undo = <Member, String>{};
      for (final MapEntry(key: seen, value: name) in typed.entries) {
        final m = await _readMember(tx, cid, seen.uid) ?? seen;
        now[m.uid] = m;
        changed[m.uid] = m.renamed(StaffName.next(name, m.rawName, m.staffName));
        undo[changed[m.uid]!] = m.name;
      }
      // 본인이 고르는 창에서 비운 글자는 다시 고를 수 있고, 새로 쓴 글자는 못 고르게
      final ids = {
        if (changed.isNotEmpty)
          for (final name in [...typed.values, ...undo.values, for (final m in names.keys) m.name])
            NameLetters.idOf(name),
      };
      final before = <String, NameLetters>{};
      for (final id in ids) {
        final doc = await tx.get(_names(cid).doc(id));
        if (doc.exists) before[id] = NameLetters.fromMap(doc.data());
      }
      final asked = {for (final l in before.values) ...l.picks.keys}.difference(changed.keys.toSet());
      for (final uid in asked) {
        final m = await _readMember(tx, cid, uid);
        m == null ? now.remove(uid) : now[uid] = m;
      }
      final after = {...now, ...changed}.values.toList();
      final letters = {
        for (final MapEntry(key: id, value: l) in before.entries)
          id: _letters(id, l, after, fresh: changed.keys.toSet()),
      };
      final batch = TxBatch(tx);
      for (final m in changed.values) {
        final id = NameLetters.idOf(m.name), given = m.staffName!;
        batch
          // cells는 안 보내요: 빈 값을 보내면 고친 칸이 지워져요
          ..set(_fixes(cid).doc(m.uid), {
            // 글자를 뺀 이름이 돼서 본인에게 다시 묻는 폰
            ...(letters[id]?.picks[m.uid] == '' ? given.letGo(id) : given).toMap(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          ..update(_course(cid).collection('members').doc(m.uid), {'name': m.name});
      }
      for (final MapEntry(key: id, value: l) in letters.entries) {
        batch.set(_names(cid).doc(id), l.toMap());
      }
      if (changed.isNotEmpty) await _renameLeaders(batch, cid, {for (final m in changed.values) m.uid: m.name});
      if (rollOn) {
        if (confirm.isNotEmpty) _roll.addTo(batch, confirm);
        if (unconfirm.isNotEmpty) _roll.removeFrom(batch, unconfirm);
      }
      return (docs: after, names: undo);
    });
  }

  /// transaction 안에서 지금 서버의 사람 한 명 읽기. 반에 없으면 null.
  Future<Member?> _readMember(Transaction tx, String cid, String uid) async {
    final doc = (await tx.get(_course(cid).collection('members').doc(uid))).data();
    final fixes = (await tx.get(_fixes(cid).doc(uid))).data();
    return doc == null ? null : Member.fromDoc(uid, doc, _staffFixes(fixes));
  }

  /// 글자 문서를 지금 이름들([docs])에 맞춰요. [fresh] = 이름이 막 바뀐 폰(고른 글자도 새로), [ask] = 새로 물을 폰.
  static NameLetters _letters(
    String id,
    NameLetters before,
    List<Member> docs, {
    Set<String> fresh = const {},
    Iterable<String> ask = const [],
  }) {
    final here = {
      for (final d in docs)
        if (NameLetters.idOf(d.name) == id) d.uid: splitLetter(d.name).letter,
    };
    // 사람마다 지금 쓰는 글자 하나: 막 바뀐 이름의 글자, 본인이 고른 글자, 이름 끝 글자 차례로 봐요. 새로 물을 폰은 아직 없어요.
    final inUse = {
      for (final MapEntry(key: uid, value: now) in here.entries)
        uid: ask.contains(uid)
            ? ''
            : fresh.contains(uid) || (before.picks[uid] ?? '').isEmpty
            ? now
            : before.picks[uid]!,
    };
    // 이름이 막 바뀌었거나 아직 안 골랐으면 이름 끝 글자를 고른 것으로 봐요(안 그러면 남에게 빈 글자로 보여요).
    // 그 글자를 쓰는 사람이 또 있으면 비워 두고 본인에게 물어요. 그래서 같은 이름이 둘 생기지 않아요.
    bool owns(String uid, String letter) =>
        letter.isNotEmpty && !inUse.entries.any((o) => o.key != uid && o.value == letter);
    final picks = {
      for (final e in before.picks.entries)
        if (here[e.key] case final now?)
          e.key: !fresh.contains(e.key) && e.value.isNotEmpty
              ? e.value
              : owns(e.key, now)
              ? now
              : '',
      for (final u in ask) u: '',
    };
    return NameLetters(
      picks: picks,
      taken: {
        for (final e in here.entries)
          if (!picks.containsKey(e.key) && e.value.isNotEmpty) e.value,
      },
    );
  }

  /// 양육국이 '다른 사람'이라고 한 [people] 중에서 글자를 물어볼 폰: 글자가 없거나, 글자까지 똑같은 사람.
  /// [picks] = 이미 본인이 고른 글자(폰이 아직 이름을 안 올렸어도 그 글자를 써요).
  static List<Member> toAsk(List<Member> people, [Map<String, String> picks = const {}]) {
    String letter(Member m) {
      final picked = picks[m.uid] ?? '';
      return picked.isEmpty ? splitLetter(m.name).letter : picked;
    }

    return [
      for (final m in people)
        if (letter(m).isEmpty || people.any((o) => o.uid != m.uid && letter(o) == letter(m))) m,
    ];
  }

  /// 다른 사람: [uids] 폰들을 확인하고([confirm]), 본인들이 앱에서 A, B…를 고르게 해요. 물어본 폰들을 돌려줘요.
  /// 화면이 오래됐을 수 있어서 지금 서버의 이름으로 정하고, 이미 고른 글자는 정말 겹칠 때만 다시 물어요.
  Future<AskedLetters> askLetters(String cid, Iterable<String> uids, {Iterable<String> confirm = const []}) async {
    final rollOn = confirm.isNotEmpty && await _roll.isOn();
    final docs = await fetchDocs(cid, server: true);
    final people = [
      for (final d in docs)
        if (uids.contains(d.uid)) d,
    ];
    final ids = {for (final m in people) NameLetters.idOf(m.name)};
    if (people.length != uids.length || ids.length != 1) throw const ScreenOutdated();
    final id = ids.single;
    // 그사이 본인이 고른 글자를 덮지 않게 글자 문서는 transaction 안에서 읽어요
    return _db.runTransaction((tx) async {
      final before = NameLetters.fromMap((await tx.get(_names(cid).doc(id))).data());
      final ask = toAsk(people, before.picks);
      final asked = [for (final m in ask) m.uid];
      final batch = TxBatch(tx)..set(_names(cid).doc(id), _letters(id, before, docs, ask: asked).toMap());
      for (final m in ask) {
        batch.set(_fixes(cid).doc(m.uid), {
          'ask': id,
          ...?m.staffName?.letGo(id).toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      if (rollOn) _roll.addTo(batch, confirm);
      return (id: id, asked: asked, from: {for (final m in ask) m.uid: ?m.staffName?.from});
    });
  }

  /// [askLetters]가 돌려준 값([ask])으로 되돌리기. 그사이 이미 고른 사람은 고른 글자 그대로예요.
  Future<void> unaskLetters(String cid, AskedLetters ask, {Iterable<String> unconfirm = const []}) async {
    final rollOn = unconfirm.isNotEmpty && await _roll.isOn();
    await _db.runTransaction((tx) async {
      final names = _names(cid).doc(ask.id);
      final picks = ask.asked.isEmpty
          ? const <String, String>{}
          : NameLetters.fromMap((await tx.get(names)).data()).picks;
      final waiting = [
        for (final u in ask.asked)
          if (picks[u] == '') u,
      ];
      final batch = TxBatch(tx);
      if (waiting.isNotEmpty) batch.update(names, {for (final u in waiting) 'picks.$u': FieldValue.delete()});
      for (final u in waiting) {
        batch.update(_fixes(cid).doc(u), {'ask': FieldValue.delete(), 'nameFrom': ?ask.from[u]});
      }
      if (rollOn) _roll.removeFrom(batch, unconfirm);
    });
  }

  /// 반 문서에 적힌 반장·총무·양육국 이름도 맞춰요 (권한은 uid라 그대로)
  Future<void> _renameLeaders(WriteBatch batch, String cid, Map<String, String> names) async {
    final data = (await _course(cid).get(const GetOptions(source: Source.server))).data();
    if (data == null) return;
    final c = Course.fromMap(cid, data);
    if (![c.chiefUid, c.treasurerUid, for (final s in c.staff) s.uid].any(names.containsKey)) return;
    StaffRef ref(String uid, String name) => StaffRef(uid: uid, name: names[uid] ?? name);
    batch.update(_course(cid), {
      'leaders': _leadersMap(ref(c.chiefUid, c.chief), ref(c.treasurerUid, c.treasurer), [
        for (final s in c.staff) ref(s.uid, s.name),
      ]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// 양육국: 반 문서 전부를 한 번 읽어요. 확인 전인 사람도 있고 같은 이름도 안 합쳤어요([splitByRoll]로 나눠요).
  /// [server]면 폰에 남은 값을 안 써요(인터넷이 없으면 예외).
  Future<List<Member>> fetchDocs(String cid, {bool server = false}) async {
    final from = GetOptions(source: server ? Source.server : Source.serverAndCache);
    final fixes = _fixes(cid).get(from).then(_fixesOf);
    final (members, fixed) = await (
      _course(cid).collection('members').get(from),
      server
          ? fixes
          : fixes.catchError((Object e) {
              debugPrint('고친 칸을 못 읽었어요: $e');
              return const <String, StaffFixes>{};
            }),
    ).wait;
    return _docsOf(members, fixed);
  }

  /// 관리자: [from] 문서들의 기록을 같은 반 [to]의 폰에 가져와 줘요. 그 폰이 다음에 앱을 열면 빈 칸만 채워요.
  /// [from] 순서대로(앞이 먼저) 합치고, 아직 안 가져간 상자가 있으면 그것도 합쳐요.
  /// 한 번에(batch) 상자를 채우고, [from] 문서와 그 반장·총무 인정을 출석부에서 지워요(같은 사람이 두 줄로 나오지 않게).
  /// 기록만 옮겨요. 반장·총무였어도 새 폰에는 권한을 주지 않아요: 이름만 같은 다른 사람이 권한을 받는 일을 막으려고,
  /// 양육국이 '반장·총무 정하기'에서 다시 골라요.
  /// 같은 사람이라고 했으니 새 폰은 확인된 것으로 해요.
  /// 화면에 있던 기록은 오래됐을 수 있어서, 지금 서버의 기록을 transaction으로 읽어서 합쳐요. 새 폰에 적은 칸이 먼저예요.
  /// 인터넷이 없으면 예외, 그사이 빠진 사람이 있으면 [ScreenOutdated]. 둘 다 아무것도 안 바꿔요.
  Future<void> giveBack(String cid, Member to, List<Member> from) async {
    assert(from.every((o) => o.uid != to.uid));
    final rollOn = await _roll.isOn();
    // 웹에서는 transaction 안에서 던진 예외가 다른 예외로 바뀌어서 밖에서 알려요
    final ok = await _db.runTransaction((tx) => _giveBack(tx, cid, to.uid, [for (final o in from) o.uid], rollOn));
    if (!ok) throw const ScreenOutdated();
  }

  /// 그사이 빠진 사람이 있으면 아무것도 안 바꾸고 false
  Future<bool> _giveBack(Transaction tx, String cid, String toUid, List<String> fromUids, bool rollOn) async {
    final members = _course(cid).collection('members');
    // transaction은 다 읽은 다음에 써야 해요
    final to = await _readMember(tx, cid, toUid);
    final from = [for (final u in fromUids) ?await _readMember(tx, cid, u)];
    if (to == null || from.length != fromUids.length) return false;
    final box = await tx.get(_restore(cid, toUid));
    var merged = CourseRecord.empty;
    for (final o in from) {
      // 폰에는 본인이 적은 값을 돌려줘요. 고친 값은 fixes로 따로 옮겨져서, 나중에 되돌려도 맞아요.
      merged = merged.fillFrom(o.fixes.undo(o.record));
    }
    merged = merged.fillFrom(_boxRecord(box));
    // 새 폰에 글자 없이 '김철수'로 적었으면 쓰던 이름(김철수A)을 이어서 써요
    final before = splitLetter(to.name).letter.isEmpty
        ? from.where((o) => splitLetter(o.name).letter.isNotEmpty && sameNameOrPlain(o.name, to.name)).firstOrNull
        : null;
    final batch = TxBatch(tx)
      ..set(_restore(cid, toUid), {
        'record': jsonDecode(merged.toJson()),
        'fromName': {for (final o in from) o.name}.join(', '),
        'at': FieldValue.serverTimestamp(),
      })
      // 새 폰이 앱을 열기 전에도 출석부에 바로 보이게 원본에도 채워요
      ..update(members.doc(toUid), {
        'record': jsonDecode(to.record.fillFrom(merged).toJson()),
        if (before != null) 'name': before.name,
      });
    for (final u in fromUids) {
      batch
        ..delete(members.doc(u))
        ..delete(_course(cid).collection('leaders').doc(u));
    }
    await _clearLeaders(batch, cid, {for (final o in from) o.uid: o.name});
    await _passFixes(
      batch,
      cid,
      fromUids,
      to: (cid: cid, uid: toUid),
      name: before == null ? null : StaffName.next(before.name, to.rawName, to.staffName),
    );
    if (rollOn) _roll.addTo(batch, [toUid]);
    return true;
  }

  /// 관리자: 이 반에 남은 옮기기 상자들 (익명 uid → 옮길 반 id). 폰이 아직 앱을 안 연 사람들이에요.
  /// 못 읽으면(서버 규칙을 아직 안 올렸을 때 등) 빈 목록 — 사용자 목록은 그대로 보이게.
  Future<Map<String, String>> fetchMoves(String cid) async {
    final QuerySnapshot<Map<String, dynamic>> s;
    try {
      s = await _course(cid).collection('moves').get();
    } catch (e) {
      debugPrint('옮기는 중 목록을 못 읽었어요: $e');
      return const {};
    }
    return {
      for (final d in s.docs)
        if (d.data()['to'] case final String to when to.isNotEmpty) d.id: to,
    };
  }

  /// 관리자: [uid] 폰이 아직 앱에서 고른 채로 있는 반 (옮기기 상자가 있는 반), 없으면 null.
  /// 모르고 옮기면 폰이 못 따라와서, 못 읽으면 예외예요.
  Future<String?> fetchPhoneCourse(String uid) async {
    const server = GetOptions(source: Source.server);
    final courses = await _db.collection('courses').get(server);
    final boxes = await Future.wait([for (final c in courses.docs) _move(c.id, uid).get(server)]);
    for (final (i, b) in boxes.indexed) {
      if (b.data()?['to'] case final String to when to.isNotEmpty) return courses.docs[i].id;
    }
    return null;
  }

  /// 관리자: [m]을 [from] 반에서 [to] 반으로 바로 옮겨요.
  /// 서버 출석부는 지금 바꿔요: [to] 반에 사본(그 반에 있는 칸 기록만)을 만들고, [from] 반의 이 사람 문서·반장 인정과
  /// 같은 이름 예전 문서(앱을 다시 깐 사람)를 지워요. 예전 문서 기록은 사본과 옮기기 상자에 합쳐요.
  /// 반 선택은 그 폰에만 있어서, 폰이 있는 반([phoneCid], 없으면 [from])에 옮기기 상자를 남겨요.
  /// 폰은 다음에 앱을 열면 [to] 반으로 바뀌고 자기 기록을 들고 가요([takeMove]).
  /// 폰이 있는 반으로 되돌리면 상자를 지우고, 상자의 예전 기록은 그 반 돌려주기 상자로 보내 잃지 않아요.
  /// 본인이 이미 [to] 반으로 바꿔 거기에 더 최근에 올렸으면 [to] 기록은 그대로 두고 [from]에서만 빼요.
  Future<void> moveMember(Course from, Member m, Course to, {String? phoneCid}) async {
    assert(from.id != to.id);
    const server = GetOptions(source: Source.server);
    final rollOn = await _roll.isOn();
    final target = _course(to.id).collection('members').doc(m.uid);
    final there = await target.get(server);
    final thereAt = there.data()?['updatedAt'];
    final already = phoneCid == null && thereAt is Timestamp && thereAt.toDate().isAfter(m.updatedAt ?? DateTime(0));
    final home = already ? to.id : phoneCid ?? from.id;
    var carried = _boxRecord(await _move(home, m.uid).get(server));
    for (final o in m.older) {
      carried = carried.fillFrom(o.fixes.undo(o.record));
    }
    if (already) carried = carried.onlyFor(to);
    final batch = _db.batch();
    if (to.id == home) {
      batch.delete(_move(home, m.uid));
      if (!carried.isEmpty) {
        final pending = await _restore(home, m.uid).get(server);
        batch.set(_restore(home, m.uid), {
          'record': jsonDecode(_boxRecord(pending).fillFrom(carried).toJson()),
          'fromName': m.name,
          'at': FieldValue.serverTimestamp(),
        });
      }
    } else {
      batch.set(_move(home, m.uid), {
        'to': to.id,
        'record': jsonDecode(carried.toJson()),
        'at': FieldValue.serverTimestamp(),
      });
    }
    if (!already) {
      batch.set(target, {
        'name': m.name,
        // 새 반에 예전에 적은 칸이 있으면 그게 먼저예요(폰에서 합치는 순서와 같게)
        'record': jsonDecode(_boxRecord(there).fillFrom(m.record.fillFrom(carried).onlyFor(to)).toJson()),
        'device': ?m.device?.code,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    for (final d in [m, ...m.older]) {
      batch
        ..delete(_course(from.id).collection('members').doc(d.uid))
        ..delete(_course(from.id).collection('leaders').doc(d.uid));
    }
    final gone = {
      for (final d in [m, ...m.older]) d.uid,
    };
    await _clearLeaders(batch, from.id, {for (final uid in gone) uid: ''});
    await _passFixes(batch, from.id, gone, to: already ? null : (cid: to.id, uid: m.uid), course: to);
    if (rollOn) _roll.addTo(batch, [m.uid]);
    await batch.commit();
  }

  /// 관리자: 마지막으로 올린 지 [cutoff]보다 오래된 사본(members)과 돌려주기·옮기기 상자, 내보낸 사람 기록을 지워요.
  /// 원본은 각자 폰에 있어서 서버 사본만 정리해요. 지운 사본·상자 수를 돌려줘요.
  /// 본인이 반을 바꿔 사본만 빠진 경우 고친 칸·바꾼 총점이 남아 있어서, 그것도 오래되면 지워요.
  Future<int> deleteStale(Iterable<String> cids, DateTime cutoff) async {
    final at = Timestamp.fromDate(cutoff);
    var count = 0;
    try {
      final outs = await _db.collection('out').where('at', isLessThan: at).get();
      await _deleteAll({for (final d in outs.docs) d.reference});
      count += outs.size;
    } on FirebaseException catch (e) {
      // 서버 규칙을 아직 안 올렸어도 나머지는 정리해요
      debugPrint('내보낸 사람 기록 정리 실패(다음에 다시): $e');
    }
    for (final cid in cids) {
      try {
        await _deleteAll({
          for (final d in (await _names(cid).where('updatedAt', isLessThan: at).get()).docs) d.reference,
        });
      } on FirebaseException catch (e) {
        debugPrint('동명이인 글자 정리 실패(다음에 다시): $e');
      }
      final members = await _course(cid).collection('members').where('updatedAt', isLessThan: at).get();
      final restores = await _course(cid).collection('restores').where('at', isLessThan: at).get();
      final moves = await _course(cid).collection('moves').where('at', isLessThan: at).get();
      final fixes = await _fixes(cid).where('updatedAt', isLessThan: at).get();
      final scores = await ScoreRepository(_db).fetchChanges(cid);
      final oldScores = {
        for (final MapEntry(key: uid, value: weeks) in scores.entries)
          if (weeks.values.every((c) => c.at < cutoff.millisecondsSinceEpoch)) uid,
      };
      // 사본이 아직 있는 사람 것은 고친 지 오래돼도 남겨요. 지우면 그 폰의 고친 칸도 풀려요
      final gone = {
        for (final uid in {for (final d in fixes.docs) d.id, ...oldScores})
          if (!await mineExists(cid, uid)) uid,
      };
      final refs = {
        for (final d in fixes.docs)
          if (gone.contains(d.id)) d.reference,
        for (final uid in oldScores)
          if (gone.contains(uid)) _course(cid).collection('scores').doc(uid),
        for (final d in members.docs) ...[
          d.reference,
          for (final sub in const ['leaders', 'fixes', 'scores']) _course(cid).collection(sub).doc(d.id),
        ],
        for (final d in restores.docs) d.reference,
        for (final d in moves.docs) d.reference,
      };
      await _deleteAll(refs);
      count += members.size + restores.size + moves.size;
    }
    await _trimRoll(cutoff);
    return count;
  }

  /// 확인한 지 [cutoff]보다 오래됐고 어느 반에도 문서가 없는 폰을 확인 명단에서 빼요. 한 번에 빼는 만큼만, 나머지는 다음 날에.
  Future<void> _trimRoll(DateTime cutoff) async {
    try {
      final old = await _roll.confirmedBefore(cutoff);
      if (old.isEmpty) return;
      // 숨긴 반과 지난 학기 반까지. 하나라도 못 읽으면 아무도 안 빼요
      const server = GetOptions(source: Source.server);
      final courses = await _db.collection('courses').get(server);
      final members = await Future.wait([for (final c in courses.docs) c.reference.collection('members').get(server)]);
      final here = {
        for (final m in members)
          for (final d in m.docs) d.id,
      };
      final gone = old.where((u) => !here.contains(u)).take(RollRepository.removeLimit).toList();
      if (gone.isEmpty) return;
      final batch = _db.batch();
      _roll.removeFrom(batch, gone);
      await batch.commit();
    } catch (e) {
      debugPrint('확인 명단 정리 실패(다음에 다시): $e');
    }
  }

  /// batch 하나는 500개까지라 나눠서 지워요
  Future<void> _deleteAll(Set<DocumentReference<Map<String, dynamic>>> refs) async {
    for (var i = 0; i < refs.length; i += 450) {
      final batch = _db.batch();
      for (final r in refs.skip(i).take(450)) {
        batch.delete(r);
      }
      await batch.commit();
    }
  }

  /// 반 문서 `leaders` 값
  static Map<String, Object> _leadersMap(StaffRef? chief, StaffRef? treasurer, List<StaffRef> staff) => {
    'chief': chief?.name ?? '',
    'treasurer': treasurer?.name ?? '',
    'chiefUid': chief?.uid ?? '',
    'treasurerUid': treasurer?.uid ?? '',
    'staff': [for (final s in staff) s.toMap()],
  };

  /// 출석부에서 빠지는 폰들([gone], uid → 이름)의 반장·총무·양육국 역할을 비운 반 문서 `leaders` 값. 바뀔 것이 없으면 null.
  /// 이름+코드로 정하던 예전 반(uid 없음)은 이름을 준 경우에만 그 이름을 비워요.
  static Map<String, Object>? leadersWithout(Course c, Map<String, String> gone) {
    final names = {
      for (final n in gone.values)
        if (n.isNotEmpty) normalizeName(n),
    };
    final byName = c.chiefUid.isEmpty && c.treasurerUid.isEmpty && c.staff.isEmpty;
    bool leaves(String uid, String name) => byName ? names.contains(normalizeName(name)) : gone.containsKey(uid);
    StaffRef keep(String uid, String name) =>
        leaves(uid, name) ? const StaffRef(uid: '', name: '') : StaffRef(uid: uid, name: name);
    final chief = keep(c.chiefUid, c.chief), treasurer = keep(c.treasurerUid, c.treasurer);
    final staff = [
      for (final s in c.staff)
        if (!gone.containsKey(s.uid)) s,
    ];
    final same =
        chief == StaffRef(uid: c.chiefUid, name: c.chief) &&
        treasurer == StaffRef(uid: c.treasurerUid, name: c.treasurer) &&
        staff.length == c.staff.length;
    return same ? null : _leadersMap(chief, treasurer, staff);
  }

  /// [leadersWithout]을 [batch]에 넣어, 표시(반 목록·출석부 역할 글)와 권한이 어긋나지 않게 해요.
  Future<void> _clearLeaders(WriteBatch batch, String cid, Map<String, String> gone) async {
    final doc = await _course(cid).get(const GetOptions(source: Source.server));
    final data = doc.data();
    if (data == null) return;
    final leaders = leadersWithout(Course.fromMap(cid, data), gone);
    if (leaders != null) batch.update(_course(cid), {'leaders': leaders, 'updatedAt': FieldValue.serverTimestamp()});
  }

  /// 인정 문서 하나 (`leaders/{uid}`, role = chief·treasurer·staff)
  void _grant(WriteBatch batch, String cid, String uid, String name, String role) => batch.set(
    _course(cid).collection('leaders').doc(uid),
    {'name': normalizeName(name), 'role': role, 'at': FieldValue.serverTimestamp()},
  );

  /// 반장·총무·양육국 정하기: 출석부에서 고른 사람([chief]·[treasurer]는 없으면 null, [staff]는 여럿)에게
  /// 권한(`leaders/{uid}`)을 주고, 그 밖의 인정은 모두 풀어요. 같은 사람을 다시 고르면(예전에 코드로 인정된 사람 포함) 권한이 그대로 이어져요.
  Future<void> saveLeaders(Course c, {Member? chief, Member? treasurer, List<Member> staff = const []}) async {
    assert(staff.every((m) => m.uid != chief?.uid && m.uid != treasurer?.uid));
    // 오프라인 캐시 일부만 지우면 권한이 남으니 서버에서 읽어요
    final claims = await _course(c.id).collection('leaders').get(const GetOptions(source: Source.server));
    final keep = {?chief?.uid, ?treasurer?.uid, for (final m in staff) m.uid};
    StaffRef? ref(Member? m) => m == null ? null : StaffRef(uid: m.uid, name: m.name);
    final batch = _db.batch();
    batch.update(_course(c.id), {
      'leaders': _leadersMap(ref(chief), ref(treasurer), [for (final m in staff) ref(m)!]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    for (final d in claims.docs) {
      if (!keep.contains(d.id)) batch.delete(d.reference);
    }
    for (final (m, role) in [(chief, 'chief'), (treasurer, 'treasurer'), for (final m in staff) (m, 'staff')]) {
      if (m != null) _grant(batch, c.id, m.uid, m.name, role);
    }
    await batch.commit();
  }
}

/// 이 폰의 익명 로그인 uid (처음이면 익명으로 로그인). 앱을 지우기 전까지 같아요.
/// 웹은 저장된 로그인을 불러오기 전에 currentUser가 비어 있을 수 있어 첫 상태를 기다려요.
/// 예전 버전에서 기본 앱에 구글(관리자)로 로그인해 둔 폰은 로그아웃하고 익명으로 바꿔요(관리자는 이제 따로 로그인).
Future<String> ensureMemberUid(FirebaseAuth auth) async {
  final user = auth.currentUser ?? await auth.authStateChanges().first;
  if (user != null && user.isAnonymous) return user.uid;
  if (user != null) await auth.signOut();
  return (await auth.signInAnonymously()).user!.uid;
}
