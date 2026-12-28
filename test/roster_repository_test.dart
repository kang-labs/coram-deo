import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';

final _a = fakeCourse().copyWith(id: 'a', name: 'A반');
final _b = fakeCourse().copyWith(id: 'b', name: 'B반');

CourseRecord _attend(Map<int, String> weeks) =>
    weeks.entries.fold(CourseRecord.empty, (r, e) => r.withValue(e.key, 'attend', 'att', e.value));

/// 반 두 개가 있는 가짜 서버
class _Server {
  final db = FakeFirebaseFirestore();
  late final roster = RosterRepository(db);
  late final courses = CourseRepository(db);

  Future<void> init() async {
    await courses.save(_a);
    await courses.save(_b);
  }

  DocumentReference<Map<String, dynamic>> doc(String cid, String sub, String id) =>
      db.collection('courses').doc(cid).collection(sub).doc(id);

  Future<void> put(String cid, String uid, String name, CourseRecord r, DateTime at) async {
    await roster.upload(cid, uid, name, r);
    await doc(cid, 'members', uid).update({'updatedAt': Timestamp.fromDate(at)});
  }

  Future<bool> has(String cid, String sub, String id) async => (await doc(cid, sub, id).get()).exists;

  /// 출석부에 보이는 사람들
  Future<List<Member>> members(String cid) => roster.watchMembers(cid).first;

  Future<Member?> member(String cid, String uid) async {
    for (final m in await members(cid)) {
      if (m.uid == uid) return m;
    }
    return null;
  }

  Future<Course> course(String cid) async => (await courses.fetch(cid))!;
}

void main() {
  late _Server s;
  final old = DateTime(2026, 9, 20), recent = DateTime(2026, 10, 10);

  setUp(() async {
    s = _Server();
    await s.init();
  });

  group('반 옮기기', () {
    test('새 반에 사본, 옛 반에서 지움, 폰에 옮기기 상자, 반장 자리는 비움', () async {
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      await s.roster.saveLeaders(_a, chief: await s.member('a', 'u'));
      await s.roster.moveMember(await s.course('a'), (await s.member('a', 'u'))!, _b);
      expect((await s.member('b', 'u'))!.record, _attend({1: 'o'}));
      expect(await s.member('a', 'u'), isNull);
      expect(await s.has('a', 'leaders', 'u'), isFalse);
      expect((await s.course('a')).chiefUid, '');
      expect((await s.roster.readMove('a', 'u'))!.to, 'b');
    });

    test('본인이 이미 새 반에 있으면 새 반 기록은 그대로, 옛 반에서만 빼고 상자를 안 남김', () async {
      await s.put('a', 'u', '이순신', _attend({1: 'x', 2: 'x'}), old);
      await s.put('b', 'u', '이순신', _attend({1: 'o'}), recent);
      // 옛 반에서 고친 칸이 새 반 칸을 잠그면 안 돼요
      await s.roster.setFix('a', (await s.member('a', 'u'))!, (1, 'attend', 'att'), 'late', '김국원');
      await s.roster.moveMember(_a, (await s.member('a', 'u'))!, _b);
      expect((await s.member('b', 'u'))!.shown, _attend({1: 'o'}));
      expect(await s.member('a', 'u'), isNull);
      expect(await s.has('a', 'fixes', 'u'), isFalse);
      expect(await s.roster.readMove('a', 'u'), isNull);
    });

    test('본인이 이미 새 반에 있고 옛 반에 예전 폰 기록이 있으면 새 반 돌려주기 상자로', () async {
      await s.put('a', 'old', '이순신', _attend({3: 'o'}), old);
      await s.put('a', 'u', '이순신', _attend({1: 'x'}), old.add(const Duration(days: 1)));
      await s.put('b', 'u', '이순신', _attend({1: 'o'}), recent);
      await s.roster.moveMember(_a, (await s.member('a', 'u'))!, _b);
      expect(await s.roster.readRestore('b', 'u'), _attend({3: 'o'}));
      expect(await s.member('a', 'old'), isNull);
    });

    test('폰은 옛 반에 있고 새 반에 예전 기록이 있으면 합치고(새 반 것이 먼저) 상자를 남김', () async {
      await s.put('b', 'u', '이순신', _attend({1: 'o'}), old);
      await s.put('a', 'u', '이순신', _attend({1: 'x', 2: 'x'}), recent);
      await s.roster.moveMember(_a, (await s.member('a', 'u'))!, _b);
      expect((await s.member('b', 'u'))!.record, _attend({1: 'o', 2: 'x'}));
      expect((await s.roster.readMove('a', 'u'))!.to, 'b');
    });
  });

  test('새 폰 이어 주기: 기록·고친 칸만 새 폰으로, 총무 권한은 안 넘기고 비움, 예전 문서는 지움', () async {
    await s.put('a', 'old', '이순신', _attend({1: 'o', 2: 'x'}), old);
    await s.roster.setFix('a', (await s.member('a', 'old'))!, (2, 'attend', 'att'), 'late', '김국원');
    await s.roster.saveLeaders(_a, treasurer: await s.member('a', 'old'));
    await s.put('a', 'new', '이순신', _attend({3: 'o'}), recent);
    final m = (await s.member('a', 'new'))!;
    await s.roster.giveBack('a', m, m.older);
    // 폰에는 본인이 적은 값(고치기 전)이 가요
    expect(await s.roster.readRestore('a', 'new'), _attend({1: 'o', 2: 'x'}));
    expect((await s.member('a', 'new'))!.shown, _attend({1: 'o', 2: 'late', 3: 'o'}));
    expect(await s.has('a', 'members', 'old'), isFalse);
    final now = await s.course('a');
    expect((now.treasurer, now.treasurerUid), ('', ''));
    expect(await s.has('a', 'leaders', 'new'), isFalse);
    expect(await s.has('a', 'leaders', 'old'), isFalse);
  });

  test('반 옮기기: 옛 반 역할만 비우고 새 반 권한은 안 줌, 새 반 반장도 그대로', () async {
    await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
    await s.put('b', 'z', '정약용', _attend({1: 'o'}), old);
    await s.roster.saveLeaders(_a, chief: await s.member('a', 'u'));
    await s.roster.saveLeaders(_b, chief: await s.member('b', 'z'));
    await s.roster.moveMember(await s.course('a'), (await s.member('a', 'u'))!, await s.course('b'));
    expect(await s.has('b', 'leaders', 'u'), isFalse);
    expect(await s.has('b', 'leaders', 'z'), isTrue);
    expect((await s.course('b')).chiefUid, 'z');
  });

  test('출석부에서 지우기: 그 폰의 문서와 고친 칸, 총점만. 이름이 같은 다른 폰은 그대로', () async {
    await s.put('a', 'u1', '이순신', _attend({1: 'o'}), old);
    await s.put('a', 'u2', '이 순신', _attend({1: 'o'}), recent);
    await s.put('a', 'z', '정약용', _attend({1: 'o'}), recent);
    await s.doc('a', 'scores', 'u1').set({'weeks': <String, dynamic>{}});
    await s.roster.removeMember('a', (await s.member('a', 'u2'))!.older.single);
    expect([for (final m in await s.members('a')) m.uid], ['u2', 'z']);
    expect(await s.has('a', 'scores', 'u1'), isFalse);
  });

  test('칸 고치기와 되돌리기', () async {
    await s.put('a', 'u', '이순신', _attend({1: 'x'}), old);
    const cell = (1, 'attend', 'att');
    await s.roster.setFix('a', (await s.member('a', 'u'))!, cell, 'late', '김국원');
    await s.roster.setFix('a', (await s.member('a', 'u'))!, cell, 'o', '박국장');
    expect((await s.member('a', 'u'))!.record, _attend({1: 'o'}));
    await s.roster.clearFix('a', (await s.member('a', 'u'))!, cell);
    expect((await s.member('a', 'u'))!.shown, _attend({1: 'x'}));
  });

  test('2년 정리: 오래된 사본만, 사람이 빠진 반에 남은 고친 칸과 총점도', () async {
    final cutoff = DateTime(2026, 10, 1);
    await s.put('a', 'gone', '이순신', _attend({1: 'o'}), old);
    await s.put('a', 'stay', '정약용', _attend({1: 'o'}), recent);
    for (final (uid, at) in [('left', old), ('stay', recent)]) {
      await s.doc('a', 'fixes', uid).set({'cells': <String, dynamic>{}, 'updatedAt': Timestamp.fromDate(at)});
      await s.doc('a', 'scores', uid).set({
        'weeks': {
          '1': {'score': -1, 'by': '김국원', 'at': at.millisecondsSinceEpoch},
        },
      });
    }
    await s.roster.deleteStale(['a'], cutoff);
    expect([for (final m in await s.members('a')) m.uid], ['stay']);
    for (final sub in ['fixes', 'scores']) {
      expect(await s.has('a', sub, 'left'), isFalse, reason: sub);
      expect(await s.has('a', sub, 'stay'), isTrue, reason: sub);
    }
  });

  test('2년 정리: 사본이 있는 사람의 오래된 고친 칸과 총점은 남김', () async {
    await s.put('a', 'stay', '정약용', _attend({1: 'o'}), recent);
    await s.doc('a', 'fixes', 'stay').set({'cells': <String, dynamic>{}, 'updatedAt': Timestamp.fromDate(old)});
    await s.doc('a', 'scores', 'stay').set({
      'weeks': {
        '1': {'score': -1, 'by': '김국원', 'at': old.millisecondsSinceEpoch},
      },
    });
    await s.roster.deleteStale(['a'], DateTime(2026, 10, 1));
    for (final sub in ['members', 'fixes', 'scores']) {
      expect(await s.has('a', sub, 'stay'), isTrue, reason: sub);
    }
  });

  group('반 저장·삭제', () {
    test('편집하는 사이 기록을 이어 반장이 비었으면, 저장해도 안 되살아남', () async {
      await s.put('a', 'old', '이순신', _attend({1: 'o'}), old);
      await s.put('a', 'new', '이순신', CourseRecord.empty, recent);
      await s.roster.saveLeaders(_a, chief: (await s.member('a', 'new'))!.older.single);
      final opened = await s.course('a');
      expect(opened.chiefUid, 'old');
      final m = (await s.member('a', 'new'))!;
      await s.roster.giveBack('a', m, m.older);
      await s.courses.save(opened.copyWith(name: '새 이름'));
      final now = await s.course('a');
      expect((now.name, now.chief, now.chiefUid), ('새 이름', '', ''));
    });

    test('편집하는 사이 정한 반장은 저장해도 그대로', () async {
      final opened = await s.course('a');
      await s.put('a', 'u', '이순신', CourseRecord.empty, old);
      await s.roster.saveLeaders(_a, chief: await s.member('a', 'u'));
      await s.courses.save(opened.copyWith(name: '새 이름'));
      final now = await s.course('a');
      expect((now.name, now.chief, now.chiefUid), ('새 이름', '이순신', 'u'));
    });

    test('사람 기록이 남은 반인지', () async {
      expect(await s.courses.hasRecords('a'), isFalse);
      await s.put('a', 'u', '이순신', CourseRecord.empty, old);
      expect(await s.courses.hasRecords('a'), isTrue);
    });
  });

  group('폰에서', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupFirebaseCoreMocks();
      await Firebase.initializeApp();
    });

    Future<ProviderContainer> phone(Map<String, Object> prefs) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(sp),
          firestoreProvider.overrideWithValue(s.db),
          memberUidProvider.overrideWith((ref) async => 'u'),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('반을 바꾸면 기록이 있어도 예전 반에서 이름을 빼고, 폰 기록은 남음', () async {
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      final c = await phone({
        'courseId': 'a',
        'rec.a': _attend({1: 'o'}).toJson(),
        'sent.a': 'x',
      });
      c.listen(semesterStateProvider, (_, _) {});
      expect((await c.read(semesterStateProvider.future))!.onVacation, isFalse);
      await c.read(localStoreProvider).saveSnapshot(_a);
      await c.read(leaveCourseProvider)('a', _b);
      expect(await s.has('a', 'members', 'u'), isFalse);
      expect(c.read(localStoreProvider).record('a'), _attend({1: 'o'}));
      expect(c.read(sharedPreferencesProvider).getString('sent.a'), isNull);
    });

    test('새 학기 반으로 바꾸면 지난 학기 출석부에는 그대로 남음', () async {
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      final c = await phone({'courseId': 'a'});
      await c.read(localStoreProvider).saveSnapshot(_a);
      await c.read(leaveCourseProvider)('a', _b.copyWith(semester: _a.semester + 1));
      expect(await s.has('a', 'members', 'u'), isTrue);
    });

    test('방학에 반을 바꾸면: 기록이 있는 마친 반에는 이름이 남고, 빈 반에서만 빠짐', () async {
      await s.db.collection('config').doc('app').set({'semester': 0, 'endedSemester': 0});
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      await s.put('b', 'u', '이순신', CourseRecord.empty, old);
      final c = await phone({
        'courseId': 'a',
        'rec.a': _attend({1: 'o'}).toJson(),
        'sent.a': 'x',
      });
      c.listen(semesterStateProvider, (_, _) {});
      expect((await c.read(semesterStateProvider.future))!.onVacation, isTrue);
      await c.read(localStoreProvider).saveSnapshot(_a);
      await c.read(localStoreProvider).saveSnapshot(_b);
      await c.read(leaveCourseProvider)('a', _b);
      expect((await s.member('a', 'u'))!.record, _attend({1: 'o'}));
      // 돌아오면 다시 올라가게 '올림' 표시는 지워요
      expect(c.read(sharedPreferencesProvider).getString('sent.a'), isNull);
      await c.read(leaveCourseProvider)('b', _a);
      expect(await s.has('b', 'members', 'u'), isFalse);
    });

    test('방학인지 아직 모르면: 기록이 있는 반에는 이름을 남김', () async {
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      final c = await phone({
        'courseId': 'a',
        'rec.a': _attend({1: 'o'}).toJson(),
      });
      await c.read(localStoreProvider).saveSnapshot(_a);
      expect(c.read(semesterStateProvider).valueOrNull, isNull);
      await c.read(leaveCourseProvider)('a', _b);
      expect((await s.member('a', 'u'))!.record, _attend({1: 'o'}));
    });

    test('서버를 아직 못 읽었으면 폰에 있는 반 사본을 보여 줌', () async {
      final c = await phone({'courseId': 'a'});
      await c.read(localStoreProvider).saveSnapshot(_a);
      final offline = ProviderContainer(
        parent: c,
        overrides: [courseRepositoryProvider.overrideWithValue(CourseRepository(_OfflineDb())), currentCourseProvider],
      );
      addTearDown(offline.dispose);
      final seen = <Course?>[];
      offline.listen(currentCourseProvider, (_, v) => seen.add(v.valueOrNull), fireImmediately: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(seen.last?.name, 'A반');
    });

    testWidgets('관리자가 옮긴 폰: 새 반을 고르고 기록을 들고 가고 상자를 비움', (tester) async {
      await s.put('a', 'u', '이순신', _attend({1: 'o'}), old);
      final m = await tester.runAsync(() => s.member('a', 'u'));
      await s.roster.moveMember(_a, m!, _b);
      final c = await phone({
        'courseId': 'a',
        'rec.a': _attend({1: 'o', 2: 'x'}).toJson(),
        'rec.b': _attend({1: 'late'}).toJson(),
      });
      late WidgetRef ref;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Consumer(
            builder: (_, r, _) {
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      final r = await tester.runAsync(() => takeMove(ref));
      expect((r!.moved?.id, r.pending), ('b', false));
      expect(c.read(selectedCourseIdProvider), 'b');
      // 새 반에 이미 적은 칸이 먼저예요
      expect(c.read(localStoreProvider).record('b'), _attend({1: 'late', 2: 'x'}));
      expect(await tester.runAsync(() => s.roster.readMove('a', 'u')), isNull);
    });
  });
}

/// 인터넷이 없고 캐시도 빈 폰: 반 문서가 '없음(캐시)'으로만 나와요
class _OfflineDb extends Fake implements FirebaseFirestore {
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => _OfflineCol();
}

// ignore: subtype_of_sealed_class
class _OfflineCol extends Fake implements CollectionReference<Map<String, dynamic>> {
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _OfflineDoc();
}

// ignore: subtype_of_sealed_class
class _OfflineDoc extends Fake implements DocumentReference<Map<String, dynamic>> {
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => Stream.value(_OfflineSnapshot());
}

// ignore: subtype_of_sealed_class
class _OfflineSnapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  bool get exists => false;

  @override
  SnapshotMetadata get metadata => _FromCache();
}

class _FromCache extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => true;

  @override
  bool get hasPendingWrites => false;
}
