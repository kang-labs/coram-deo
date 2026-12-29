// 새 사람 확인: 명단, 내보내기, 이름 바꾸기, 동명이인 글자
import 'package:coram_deo/core/firebase_providers.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/phone_code.dart';
import 'package:coram_deo/features/newcomer/logic/newcomer_providers.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/logic/record_providers.dart';
import 'package:coram_deo/features/roster/data/name_letters.dart';
import 'package:coram_deo/features/roster/data/roster_repository.dart';
import 'package:coram_deo/features/roster/data/staff_name.dart';
import 'package:coram_deo/features/roster/logic/roster_providers.dart';
import 'package:coram_deo/features/course/data/course_repository.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';
import 'helpers/fake_server.dart';

final _a = fakeCourse().copyWith(id: 'a', name: 'A반');
final _b = fakeCourse().copyWith(id: 'b', name: 'B반');

final _rec = CourseRecord.empty.withValue(1, 'attend', 'att', 'o');

void main() {
  late FakeServerDb db;
  late RosterRepository roster;

  setUp(() async {
    db = FakeServerDb();
    roster = RosterRepository(db);
    await CourseRepository(db).save(_a);
    await CourseRepository(db).save(_b);
  });

  Future<void> up(String uid, String name, {String cid = 'a', CourseRecord? r}) =>
      roster.upload(cid, uid, name, r ?? _rec);
  Future<void> rollOn(List<String> uids) => db.doc('roll/ok').set({
    'uids': {for (final u in uids) u: 1},
  });
  Future<Set<String>> roll() async =>
      ((await db.doc('roll/ok').get()).data()!['uids'] as Map).keys.cast<String>().toSet();
  Future<Map<String, String>> table([String cid = 'a']) async => {
    for (final m in await roster.watchMembers(cid).first) m.uid: m.name,
  };
  Future<Member> doc(String uid, [String cid = 'a']) async =>
      (await roster.fetchDocs(cid)).firstWhere((m) => m.uid == uid);
  Set<String> uids(List<Member> docs) => {for (final d in docs) d.uid};
  Future<Map<String, dynamic>?> read(String path) async => (await db.doc(path).get()).data();
  String letters(String name) => 'courses/a/names/${NameLetters.idOf(name)}';

  test('폰 코드: 늘 다섯 자리, 같은 폰은 늘 같은 코드', () {
    for (var i = 0; i < 500; i++) {
      expect(phoneCode('uid$i'), matches(RegExp(r'^\d{5}$')));
    }
    expect(phoneCode('abc'), phoneCode('abc'));
    expect(phoneCode('abc'), isNot(phoneCode('abd')));
  });

  group('명단', () {
    test('명단이 없으면 모두 보임 (지금 있는 사람은 그대로)', () async {
      await up('u', '이순신');
      expect(await table(), {'u': '이순신'});
      expect(newcomersOf(_a, await roster.fetchDocs('a'), null), isEmpty);
    });

    test('명단이 있으면 확인 전인 사람은 출석부에 없음. 이름을 똑같이 적어도 진짜를 안 가림', () async {
      await up('real', '이순신');
      await up('fake', '이순신', r: CourseRecord.empty);
      await rollOn(['real']);
      final members = await roster.watchMembers('a').first;
      expect(members.single.uid, 'real');
      expect(members.single.older, isEmpty);
      final n = newcomersOf(_a, await roster.fetchDocs('a'), {'real'}).single;
      expect((n.member.uid, n.same.single.uid), ('fake', 'real'));
    });

    test('확인하면 바로 보임', () async {
      await up('u', '이순신');
      await rollOn(['x']);
      expect(await table(), isEmpty);
      await rollOn(['x', 'u']);
      expect(await table(), {'u': '이순신'});
    });

    test('확인 전 두 사람이 같은 이름이면 서로를 같은 이름으로 봄 (모두 확인에서 빠짐)', () async {
      await up('p', '김철수');
      await up('q', '김 철수');
      await up('r', '박하늘');
      final list = newcomersOf(_a, await roster.fetchDocs('a'), const {});
      expect({for (final n in list) n.member.uid: n.same.length}, {'p': 1, 'q': 1, 'r': 0});
    });

    test('김철수A가 있을 때 새 김철수는 같은 이름, 새 김철수B는 아님', () async {
      await up('a1', '김철수A');
      await up('n2', '김철수B');
      var list = newcomersOf(_a, await roster.fetchDocs('a'), {'a1'});
      expect(list.single.same, isEmpty);
      await up('n1', '김철수');
      list = newcomersOf(_a, await roster.fetchDocs('a'), {'a1', 'n2'});
      expect({for (final m in list.single.same) m.uid}, {'a1', 'n2'});
    });
  });

  group('내보내기', () {
    test('그 폰만 빠지고 같은 이름의 진짜는 그대로, 되돌리면 새로 들어온 사람으로', () async {
      await up('real', '이순신');
      await up('fake', '이순신');
      await rollOn(['real']);
      await roster.expel('a', await doc('fake'), '김국원');
      expect(await table(), {'real': '이순신'});
      expect(await read('courses/a/members/fake'), isNull);
      expect((await read('out/fake'))!['name'], '이순신');
      await roster.readmit('fake');
      expect(await read('out/fake'), isNull);
      expect((await doc('fake')).record, _rec);
      expect(await roll(), {'real'});
    });

    test('출석부에서 지우기는 그 폰만', () async {
      await up('p', '이순신');
      await up('q', '이순신');
      await roster.removeMember('a', await doc('p'));
      expect(await table(), {'q': '이순신'});
      expect(await read('out/p'), isNull);
    });
  });

  test('반 옮기기와 기록 이어 주기는 확인한 것으로', () async {
    await up('old', '김철수A');
    await up('new', '김철수', r: CourseRecord.empty);
    await up('m', '박하늘');
    await rollOn(['old']);
    await roster.giveBack('a', await doc('new'), [await doc('old')]);
    await roster.moveMember(_a, await doc('m'), _b);
    expect(await roll(), containsAll(['new', 'm']));
    // 쓰던 이름(A)도 이어 써요
    expect(await table(), {'new': '김철수A'});
    expect(await table('b'), {'m': '박하늘'});
  });

  group('이름 바꾸기', () {
    test('옛 앱이 옛 이름을 다시 올려도 정한 이름, 본인이 나중에 바꾸면 그 이름. 고친 칸은 남음', () async {
      await up('u', '이순신');
      await roster.setFix('a', await doc('u'), (1, 'attend', 'att'), 'late', '김국원');
      final docs = await roster.fetchDocs('a');
      await roster.rename('a', docs, {docs.single: '이순신A'});
      expect(await table(), {'u': '이순신A'});
      await up('u', '이순신');
      final m = await doc('u');
      expect((m.name, m.shown), ('이순신A', _rec.withValue(1, 'attend', 'att', 'late')));
      await up('u', '이장군');
      expect(await table(), {'u': '이장군'});
    });

    test('둘을 서로 바꾸고 되돌리기, 반장 이름도 함께', () async {
      await up('p', '김철수A');
      await up('q', '김철수B');
      await roster.saveLeaders(_a, chief: await doc('p'));
      final docs = await roster.fetchDocs('a');
      final p = docs.firstWhere((d) => d.uid == 'p'), q = docs.firstWhere((d) => d.uid == 'q');
      final back = await roster.rename('a', docs, {p: q.name, q: p.name});
      expect(await table(), {'p': '김철수B', 'q': '김철수A'});
      expect((await CourseRepository(db).fetch('a'))!.leaderRole('p', '김철수B'), isNotNull);
      await roster.rename('a', back.docs, back.names);
      expect(await table(), {'p': '김철수A', 'q': '김철수B'});
      // 되돌린 뒤 폰이 다시 올려도 그대로
      await up('p', '김철수A');
      expect((await doc('p')).name, '김철수A');
    });

    test('반을 옮겨도 정한 이름이 따라감', () async {
      await up('u', '이순신');
      final docs = await roster.fetchDocs('a');
      await roster.rename('a', docs, {docs.single: '이순신A'});
      await roster.moveMember(_a, await doc('u'), _b);
      await up('u', '이순신', cid: 'b');
      expect(await table('b'), {'u': '이순신A'});
    });

    test('막는 까닭: 빈 이름, 이미 있는 이름, 이름으로 정한 옛 반장', () async {
      await up('p', '김철수');
      await up('q', '이사랑');
      final docs = await roster.fetchDocs('a');
      expect(RenameProblem.of(_a, docs, {'p': ' '}), RenameProblem.length);
      expect(RenameProblem.of(_a, docs, {'p': '이 사랑'}), RenameProblem.taken);
      expect(RenameProblem.of(_a, docs, {'p': '이사랑', 'q': '김철수'}), isNull);
      final byName = _a.copyWith(chief: '김철수');
      expect(RenameProblem.of(byName, docs, {'p': '김철수A'}), RenameProblem.leader);
      expect(RenameProblem.of(byName, docs, {'q': '이사랑A'}), isNull);
    });
  });

  group('글자 고르기', () {
    test('이름과 글자 나누기', () {
      expect(splitLetter('김철수 b'), (base: '김철수', letter: 'B'));
      expect(splitLetter('김철수'), (base: '김철수', letter: ''));
      expect(splitLetter('John'), (base: 'JOHN', letter: ''));
      expect(sameNameOrPlain('김철수', '김철수A'), isTrue);
      expect(sameNameOrPlain('김철수A', '김철수B'), isFalse);
      expect(NameLetters.idOf('김/철수A'), 'n_김_철수');
    });

    test('보여 줄 글자: 둘보다 적게 남으면 E, F…', () {
      expect(letterChoices({}), ['A', 'B', 'C', 'D']);
      expect(letterChoices({'A', 'B'}), ['A', 'B', 'C', 'D']);
      expect(letterChoices({'A', 'B', 'C'}).last, 'F');
      expect(letterChoices({'A', 'B', 'C', 'D', 'E'}).last, 'H');
      expect(freeLetter({'A', 'C'}), 'B');
    });

    test('다른 사람: 두 폰에 묻고 확인, 고르기 전에도 따로 보임, 되돌리기', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await rollOn(['p']);
      final docs = await roster.fetchDocs('a');
      final asked = await roster.askLetters('a', uids(docs), confirm: ['q']);
      expect(await table(), {'p': '김철수', 'q': '김철수'});
      expect(await roll(), {'p', 'q'});
      expect((await read(letters('김철수')))!['picks'], {'p': '', 'q': ''});
      await roster.unaskLetters('a', asked, unconfirm: ['q']);
      expect((await read(letters('김철수')))!['picks'], isEmpty);
      expect((await doc('p')).ask, isNull);
      expect(await roll(), {'p'});
    });

    test('이미 A, B인 사람은 다시 묻지 않고 그 글자는 못 고르게', () async {
      await up('p', '김철수A');
      await up('q', '김철수B');
      await up('n', '김철수');
      final docs = await roster.fetchDocs('a');
      await roster.askLetters('a', uids(docs));
      final d = NameLetters.fromMap(await read(letters('김철수')));
      expect(d.picks, {'n': ''});
      expect(d.usedBy('n'), {'A', 'B'});
    });

    test('같은 글자는 먼저 고른 사람만', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      final docs = await roster.fetchDocs('a');
      await roster.askLetters('a', uids(docs));
      final repo = NameLetterRepository(db);
      final id = NameLetters.idOf('김철수');
      await repo.pick('a', id, 'p', 'A');
      await expectLater(repo.pick('a', id, 'q', 'A'), throwsA(isA<LetterTaken>()));
      await repo.pick('a', id, 'q', 'B');
      expect((await repo.fetch('a', id)).picks, {'p': 'A', 'q': 'B'});
    });

    test('양육국이 이름을 바꾸면 고른 글자도 맞춰지고, 비운 글자는 다시 고를 수 있음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      var docs = await roster.fetchDocs('a');
      await roster.askLetters('a', uids(docs));
      final repo = NameLetterRepository(db);
      final id = NameLetters.idOf('김철수');
      await repo.pick('a', id, 'p', 'A');
      await up('p', '김철수A');
      docs = await roster.fetchDocs('a');
      await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'p'): '김철수C'});
      final now = await repo.fetch('a', id);
      expect(now.picks, {'p': 'C', 'q': ''});
      expect(now.usedBy('q'), {'C'});
    });
  });

  test('글자를 묻던 폰에 기록을 이으면 더 묻지 않음, 오래된 글자 문서는 2년 정리 때 지움', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    final docs = await roster.fetchDocs('a');
    await roster.askLetters('a', uids(docs));
    await roster.giveBack('a', docs.firstWhere((d) => d.uid == 'q'), [docs.firstWhere((d) => d.uid == 'p')]);
    expect((await doc('q')).ask, isNull);
    await roster.deleteStale(['a'], DateTime.now().add(const Duration(days: 1)));
    expect(await read(letters('김철수')), isNull);
  });

  group('화면이 오래됐을 때', () {
    test('기록 이어 주기는 서버의 지금 기록으로. 새 폰에 적은 칸이 먼저', () async {
      await up('old', '김철수');
      await up('new', '김철수', r: CourseRecord.empty);
      final from = await doc('old'), to = await doc('new');
      // 창을 열어 둔 사이 두 폰이 더 올림
      await up('old', '김철수', r: _rec.withValue(2, 'attend', 'att', 'o').withValue(3, 'attend', 'att', 'o'));
      await up('new', '김철수', r: CourseRecord.empty.withValue(3, 'attend', 'att', 'x'));
      await roster.giveBack('a', to, [from]);
      expect((await doc('new')).record, _rec.withValue(2, 'attend', 'att', 'o').withValue(3, 'attend', 'att', 'x'));
    });

    test('기록 이어 주기: 그사이 예전 문서가 없어졌으면 아무것도 안 바꿈', () async {
      await up('old', '김철수');
      await up('new', '김철수', r: CourseRecord.empty);
      final from = await doc('old'), to = await doc('new');
      await db.doc('courses/a/members/old').delete();
      await expectLater(roster.giveBack('a', to, [from]), throwsA(isA<ScreenOutdated>()));
      expect((await doc('new')).record, CourseRecord.empty);
      expect(await read('courses/a/restores/new'), isNull);
    });

    test('기록 이어 주기: 서버를 못 읽으면 예외, 아무것도 안 바꿈', () async {
      await up('old', '김철수');
      await up('new', '김철수', r: CourseRecord.empty);
      final from = await doc('old'), to = await doc('new');
      db.unreadable = 'courses/a/members/new';
      await expectLater(roster.giveBack('a', to, [from]), throwsA(isA<FirebaseException>()));
      expect(await read('courses/a/members/old'), isNotNull);
      expect(await read('courses/a/restores/new'), isNull);
    });

    test('다른 사람: 이미 고른 글자는 남기고(폰이 아직 이름을 안 올렸어도), 새 폰에만 물음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await roster.askLetters('a', ['p', 'q']);
      final repo = NameLetterRepository(db);
      final id = NameLetters.idOf('김철수');
      await repo.pick('a', id, 'p', 'A');
      await up('r', '김철수');
      expect((await roster.askLetters('a', ['p', 'q', 'r'])).asked, unorderedEquals(['q', 'r']));
      expect((await repo.fetch('a', id)).picks, {'p': 'A', 'q': '', 'r': ''});
    });

    test('다른 사람: 정말 같은 글자를 쓰면 둘 다 다시 물음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await roster.askLetters('a', ['p', 'q']);
      final id = NameLetters.idOf('김철수');
      await NameLetterRepository(db).pick('a', id, 'p', 'A');
      await up('r', '김철수A');
      expect((await roster.askLetters('a', ['p', 'r'])).asked, unorderedEquals(['p', 'r']));
    });

    test('다른 사람: 그사이 빠지거나 이름이 바뀐 사람이 있으면 아무것도 안 바꿈', () async {
      await up('p', '김철수');
      await up('q', '이사랑');
      await rollOn(['p']);
      await expectLater(roster.askLetters('a', ['p', 'gone'], confirm: ['gone']), throwsA(isA<ScreenOutdated>()));
      await expectLater(roster.askLetters('a', ['p', 'q'], confirm: ['q']), throwsA(isA<ScreenOutdated>()));
      expect(await roll(), {'p'});
      expect(await read(letters('김철수')), isNull);
    });
  });

  group('확인 명단에서 빼기', () {
    test('지난 반에서 지워도 다른 반(숨긴 반도)에 있으면 확인은 그대로, 마지막 반이면 풀림', () async {
      await CourseRepository(db).save(_b.copyWith(visible: false));
      await up('u', '이순신');
      await up('u', '이순신', cid: 'b');
      await rollOn(['u']);
      await roster.removeMember('a', await doc('u'));
      expect(await roll(), {'u'});
      await roster.removeMember('b', await doc('u', 'b'));
      expect(await roll(), isEmpty);
    });

    test('다른 반을 못 읽으면 확인은 그대로', () async {
      await up('u', '이순신');
      await rollOn(['u']);
      db.unreadable = 'courses/b/members/u';
      await roster.removeMember('a', await doc('u'));
      expect(await table(), isEmpty);
      expect(await roll(), {'u'});
    });

    test('2년 정리: 확인한 지 오래됐고 어느 반에도 없는 폰만, 한 번에 20개까지', () async {
      final now = DateTime.now();
      await up('here', '이순신', cid: 'b');
      await db.doc('roll/ok').set({
        'uids': {'here': 1, 'recent': now.millisecondsSinceEpoch, for (var i = 0; i < 25; i++) 'gone$i': 1},
      });
      final cutoff = now.subtract(const Duration(days: 730));
      // 정리할 반 목록에 없는 반에 있어도 남아요
      await roster.deleteStale(['a'], cutoff);
      expect((await roll()).length, 7);
      await roster.deleteStale(['a'], cutoff);
      expect(await roll(), {'here', 'recent'});
    });
  });

  test('반을 지우면 이름이 든 글자 문서도 함께', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    await roster.askLetters('a', ['p', 'q']);
    await CourseRepository(db).delete('a');
    expect(await read('courses/a'), isNull);
    expect(await read(letters('김철수')), isNull);
  });

  test('이미 고른 폰이 다시 고르면 서버에 있는 글자를 돌려줌', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    await roster.askLetters('a', ['p', 'q']);
    final repo = NameLetterRepository(db);
    final id = NameLetters.idOf('김철수');
    expect(await repo.pick('a', id, 'p', 'A'), 'A');
    expect(await repo.pick('a', id, 'p', 'C'), 'A');
    expect((await repo.fetch('a', id)).picks['p'], 'A');
  });

  test('폰이 아직 있는 반: 옮기기 상자가 있는 반, 없으면 null', () async {
    await up('u', '이순신');
    expect(await roster.fetchPhoneCourse('u'), isNull);
    await roster.moveMember(_a, await doc('u'), _b);
    expect(await roster.fetchPhoneCourse('u'), 'a');
  });

  test('그사이 본인이 고른 글자는 다른 사람·이름 바꾸기·되돌리기가 안 덮음', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    final first = await roster.askLetters('a', ['p', 'q']);
    final repo = NameLetterRepository(db);
    final id = NameLetters.idOf('김철수');
    await up('r', '김철수');
    db.meanwhile = () => repo.pick('a', id, 'p', 'A');
    expect((await roster.askLetters('a', ['p', 'q', 'r'])).asked, unorderedEquals(['q', 'r']));
    expect((await repo.fetch('a', id)).picks['p'], 'A');
    // 다른 사람(r)의 이름을 바꾸는 사이 q가 고름
    final docs = await roster.fetchDocs('a');
    db.meanwhile = () => repo.pick('a', id, 'q', 'B');
    await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'r'): '김철수C'});
    expect((await repo.fetch('a', id)).picks, {'p': 'A', 'q': 'B', 'r': 'C'});
    // 이미 고른 뒤에 되돌리면 고른 글자는 그대로 (남이 또 못 고르게 자리도 남음)
    await roster.unaskLetters('a', first);
    expect((await repo.fetch('a', id)).picks, {'p': 'A', 'q': 'B', 'r': 'C'});
  });

  test('묻는 중에 이름 끝에 글자를 붙인 사람(옛 앱)의 글자는 남이 못 고름', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    await roster.askLetters('a', ['p', 'q']);
    final repo = NameLetterRepository(db);
    final id = NameLetters.idOf('김철수');
    await up('q', '김철수A');
    await up('n', '김철수');
    // q는 글자가 있어서 다시 묻지 않으니, 그 글자를 q의 것으로
    expect((await roster.askLetters('a', ['p', 'q', 'n'])).asked, unorderedEquals(['p', 'n']));
    expect((await repo.fetch('a', id)).usedBy('n'), {'A'});
    await expectLater(repo.pick('a', id, 'n', 'A'), throwsA(isA<LetterTaken>()));
  });

  test('묻는 중인 두 사람의 글자가 똑같으면 둘 다 계속 묻고, 그중 한 명은 그 글자를 고를 수 있음', () async {
    await up('p', '김철수A');
    await up('q', '김철수A');
    await up('r', '김철수');
    await roster.askLetters('a', ['p', 'q']);
    final repo = NameLetterRepository(db);
    final id = NameLetters.idOf('김철수');
    final docs = await roster.fetchDocs('a');
    await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'r'): '김철수C'});
    expect((await repo.fetch('a', id)).picks, {'p': '', 'q': ''});
    expect(await repo.pick('a', id, 'p', 'A'), 'A');
  });

  test('이름 바꾸기 창을 연 뒤 남이 시작한 글자 묻기는 저장해도 그대로', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    final id = NameLetters.idOf('김철수');
    // 창을 연 뒤에 들어온 n에게도 다른 양육국이 물음
    final docs = await roster.fetchDocs('a');
    await up('n', '김철수');
    await roster.askLetters('a', ['p', 'q', 'n']);
    await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'p'): '김철수C'});
    expect((await NameLetterRepository(db).fetch('a', id)).picks, {'p': 'C', 'q': '', 'n': ''});
  });

  test('이름 바꾸기 창을 연 뒤 남이 다른 이름에서 옮겨 온 사람에게 물었어도 저장하면 그대로', () async {
    await up('p', '김철수');
    await up('q', '이순신');
    final docs = await roster.fetchDocs('a');
    final now = await roster.fetchDocs('a');
    await roster.rename('a', now, {now.firstWhere((d) => d.uid == 'q'): '김철수'});
    await roster.askLetters('a', ['p', 'q']);
    await roster.rename('a', docs, {docs.firstWhere((d) => d.uid == 'p'): '김철수C'});
    final picks = (await NameLetterRepository(db).fetch('a', NameLetters.idOf('김철수'))).picks;
    expect(picks, {'p': 'C', 'q': ''});
  });

  group('이름을 바꾼 뒤 글자가 겹치지 않음', () {
    final id = NameLetters.idOf('김철수');
    Future<Map<String, String>> picks() async => (await NameLetterRepository(db).fetch('a', id)).picks;
    Future<({List<Member> docs, Map<Member, String> names})> rename(Map<String, String> names) async {
      final docs = await roster.fetchDocs('a');
      return roster.rename('a', docs, {
        for (final d in docs) d: ?names[d.uid],
      });
    }

    test('묻는 중인 두 김철수A 중 한 명을 바꿨다가 되돌리면 그 사람에게 다시 물음', () async {
      await up('p', '김철수A');
      await up('q', '김철수A');
      await roster.askLetters('a', ['p', 'q']);
      final back = await rename({'p': '김철수C'});
      expect(await picks(), {'p': 'C', 'q': 'A'});
      await roster.rename('a', back.docs, back.names);
      expect(await picks(), {'p': '', 'q': 'A'});
      expect((await doc('p')).ask, id);
    });

    test('고른 사람이 다른 글자로 바뀌면, 그 글자를 직접 붙인 사람의 것', () async {
      for (final u in ['p', 'q', 'r']) {
        await up(u, '김철수');
      }
      await roster.askLetters('a', ['p', 'q', 'r']);
      await NameLetterRepository(db).pick('a', id, 'p', 'A');
      await up('q', '김철수A');
      await rename({'p': '김철수C'});
      expect(await picks(), {'p': 'C', 'q': 'A', 'r': ''});
    });

    test('B를 골랐지만 서버 이름은 아직 김철수A인 사람은 A를 안 막음', () async {
      await up('o', '김철수A');
      await up('q', '김철수A');
      await up('r', '김철수');
      await roster.askLetters('a', ['o', 'q', 'r']);
      await NameLetterRepository(db).pick('a', id, 'o', 'B');
      await rename({'r': '김철수C'});
      expect(await picks(), {'o': 'B', 'q': 'A', 'r': 'C'});
    });

    test('A와 B를 서로 바꾸고 되돌려도 다시 묻지 않음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await roster.askLetters('a', ['p', 'q']);
      for (final (u, l) in [('p', 'A'), ('q', 'B')]) {
        await NameLetterRepository(db).pick('a', id, u, l);
        await up(u, '김철수$l');
      }
      final back = await rename({'p': '김철수B', 'q': '김철수A'});
      expect(await picks(), {'p': 'B', 'q': 'A'});
      await roster.rename('a', back.docs, back.names);
      expect(await picks(), {'p': 'A', 'q': 'B'});
    });

    test('묻지 않은 사람에게 정해 준 이름은 묻지 않고 그 글자만 막음', () async {
      for (final u in ['p', 'q', 'x']) {
        await up(u, '김철수');
      }
      await roster.askLetters('a', ['p', 'q']);
      await rename({'x': '김철수C'});
      final d = await NameLetterRepository(db).fetch('a', id);
      expect(d.picks, {'p': '', 'q': ''});
      expect(d.taken, {'C'});
      expect(((await doc('x')).name, (await doc('x')).ask), ('김철수C', null));
    });

    test('남이 골랐지만 아직 안 올린 글자를 양육국이 정해 주면 본인에게 다시 물음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await roster.askLetters('a', ['p', 'q']);
      await NameLetterRepository(db).pick('a', id, 'p', 'A');
      expect(RenameProblem.of(_a, await roster.fetchDocs('a'), {'q': '김철수A'}), isNull);
      await rename({'q': '김철수A'});
      expect(await picks(), {'p': 'A', 'q': ''});
      // q의 폰은 정해 준 이름을 받은 뒤 묻고, 고른 이름으로 끝나요
      final given = StaffName.fromMap(await read('courses/a/fixes/q'));
      expect(nameStep('김철수', given, ''), (name: '김철수A', ask: false));
      expect(nameStep('김철수A', given, ''), (name: null, ask: true));
      expect(await NameLetterRepository(db).pick('a', id, 'q', 'B'), 'B');
      await up('q', '김철수B');
      expect((await doc('q')).name, '김철수B');
    });
  });

  test('오래된 창에서 저장하고 되돌리면 저장하기 바로 전 서버의 이름으로', () async {
    await up('p', '김철수');
    final old = await roster.fetchDocs('a');
    final now = await roster.fetchDocs('a');
    await roster.rename('a', now, {now.single: '김철수B'});
    final back = await roster.rename('a', old, {old.single: '김철수C'});
    expect((await doc('p')).name, '김철수C');
    await roster.rename('a', back.docs, back.names);
    expect((await doc('p')).name, '김철수B');
    // 폰이 처음 이름을 다시 올려도 그대로
    await up('p', '김철수');
    expect((await doc('p')).name, '김철수B');
  });

  test('남이 쓰는 글자를 고르면 LetterTaken (웹에서도 알아봐요)', () async {
    await up('p', '김철수');
    await up('q', '김철수');
    await roster.askLetters('a', ['p', 'q']);
    final repo = NameLetterRepository(db);
    final id = NameLetters.idOf('김철수');
    await repo.pick('a', id, 'p', 'A');
    await expectLater(repo.pick('a', id, 'q', 'A'), throwsA(isA<LetterTaken>()));
  });

  test('고른 글자가 정해 준 이름보다 먼저, 바꾼 뒤에는 또 안 바꿈', () {
    for (final (mine, given, picked, want) in [
      ('김철수A', const StaffName('김철수', ['김철수A']), 'A', '김철수A'),
      ('김철수', const StaffName('김철수', ['김철수A']), 'A', '김철수A'),
      ('김철수B', const StaffName('김철수A', ['김철수', '김철수B']), 'B', '김철수B'),
      ('김철수', const StaffName('김철수A', ['김철수', '김철수B']), 'B', '김철수B'),
      ('철수', const StaffName('김철수', ['철수']), null, '김철수'),
    ]) {
      final name = nameStep(mine, given, picked).name ?? mine;
      expect(name, want);
      expect(nameStep(name, given, picked), (name: null, ask: false));
    }
    // 아직 안 골랐으면 정해 준 이름부터 받고 나서 물어요
    expect(nameStep('철수', const StaffName('김철수', ['철수']), ''), (name: '김철수', ask: false));
    expect(nameStep('김철수', const StaffName('김철수', ['철수']), ''), (name: null, ask: true));
  });

  group('이름이 정해지는 차례', () {
    final id = NameLetters.idOf('김철수');
    late String mine;
    late Future<void> Function()? undo;

    /// p의 앱을 켬: 할 일이 없을 때까지 이름을 바꾸고 서버에 올려요. 바꾼 횟수와 아직 물어볼지를 돌려줘요.
    Future<({int changes, bool ask})> open() async {
      for (var changes = 0; changes < 6; changes++) {
        final given = StaffName.fromMap(await read('courses/a/fixes/p'));
        final ask = (await read('courses/a/fixes/p'))?['ask'] as String?;
        final doc = NameLetters.fromMap(needsPick(mine, given, ask) ? await read('courses/a/names/$ask') : null);
        final step = nameStep(mine, given, doc.picks['p']);
        if (step.name == null) {
          await up('p', mine);
          return (changes: changes, ask: step.ask);
        }
        mine = step.name!;
      }
      fail('이름이 끝없이 바뀜');
    }

    Future<bool> rename(String name) async {
      final docs = await roster.fetchDocs('a');
      final me = docs.firstWhere((d) => d.uid == 'p');
      if (me.name == name || RenameProblem.of(_a, docs, {'p': name}) != null) return false;
      final back = await roster.rename('a', docs, {me: name});
      undo = () async => roster.rename('a', back.docs, back.names);
      return true;
    }

    final ops = <String, Future<void> Function()>{
      '켜기': () async => open(),
      '고르기': () async {
        if (!(await open()).ask) return;
        final used = (await NameLetterRepository(db).fetch('a', id)).usedBy('p');
        mine = '김철수${await NameLetterRepository(db).pick('a', id, 'p', freeLetter(used))}';
        final picked = mine;
        expect((await open()).changes, 0, reason: '고른 뒤에는 안 바뀜');
        expect(mine, picked);
      },
      // 다른 김철수가 D가 돼서 글자 없는 김철수가 비어요
      '남이 D': () async {
        final letters = await read('courses/a/names/$id');
        if (NameLetters.fromMap(letters).picks['q'] == '') await NameLetterRepository(db).pick('a', id, 'q', 'D');
        await up('q', '김철수D');
      },
      '다른 사람': () async {
        final ask = await roster.askLetters('a', ['p', 'q']);
        undo = () => roster.unaskLetters('a', ask);
      },
      for (final n in ['김철수', '김철수A', '김철수B']) '$n로': () => rename(n),
      '실행 취소': () async {
        await undo?.call();
        undo = null;
      },
      '기록 잇기': () async {
        final docs = await roster.fetchDocs('a');
        final old = docs.where((d) => d.uid == 'old');
        if (old.isEmpty) return;
        await roster.giveBack('a', docs.firstWhere((d) => d.uid == 'p'), [old.single]);
        undo = null;
      },
    };

    Future<void> run(List<String> order) async {
      db = FakeServerDb();
      roster = RosterRepository(db);
      await CourseRepository(db).save(_a);
      mine = '김철수';
      undo = null;
      await up('p', mine);
      await up('q', '김철수');
      await up('old', '김철수C');
      for (final o in order) {
        await ops[o]!();
      }
      final why = order.join(' → ');
      final last = await open();
      expect(last.changes, lessThanOrEqualTo(2), reason: why);
      expect((await open()).changes, 0, reason: why);
      final shown = (await doc('p')).name;
      expect(shown, mine, reason: '$why: 출석부와 폰의 이름이 같음');
      // 마지막에 양육국이 정한 이름은 그대로 (글자를 뺀 이름은 본인에게 다시 물을 수도)
      if (order.last.endsWith('로') && RenameProblem.of(_a, await roster.fetchDocs('a'), {}) == null && !last.ask) {
        final want = order.last.substring(0, order.last.length - 1);
        final free = (await roster.fetchDocs('a')).every((d) => d.uid == 'p' || d.name != want);
        if (free) expect(mine, want, reason: why);
      }
    }

    test('직접 정하기 김철수A → 실행 취소 → 다른 사람 → A 고르기: 김철수A로 끝', () async {
      await run(['김철수A로', '켜기', '실행 취소', '켜기', '다른 사람', '고르기']);
      expect(mine, '김철수A');
      await run(['김철수A로', '실행 취소', '다른 사람', '고르기']);
      expect(mine, '김철수A');
    });

    test('김철수A를 김철수로 바꾸면 다시 물음 → A 고르기: 김철수A로 끝', () async {
      await run(['다른 사람', '고르기', '남이 D', '김철수로']);
      expect((await open()).ask, isTrue);
      await run(['다른 사람', '고르기', '남이 D', '김철수로', '고르기']);
      expect(mine, '김철수A');
      await run(['김철수A로', '켜기', '남이 D', '김철수로', '켜기', '다른 사람', '고르기']);
      expect(mine, '김철수A');
    });

    test('다른 사람을 되돌리면, 아직 못 받은 이름도 그대로 받음', () async {
      await run(['김철수A로', '켜기', '남이 D', '김철수로', '다른 사람', '실행 취소']);
      expect(mine, '김철수');
    });

    test('네 가지를 어떤 차례로 해도 이름이 두 번 안에 정해지고 출석부와 같음', () async {
      Future<void> all(List<String> order) async {
        if (order.length == 4) return run(order);
        for (final o in ops.keys) {
          await all([...order, o]);
        }
      }

      await all([]);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('본인 폰', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupFirebaseCoreMocks();
      await Firebase.initializeApp();
    });

    Future<ProviderContainer> phone(String uid, String name) async {
      SharedPreferences.setMockInitialValues({'courseId': 'a', 'name': name});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          firestoreProvider.overrideWithValue(db),
          memberUidProvider.overrideWith((ref) async => uid),
        ],
      );
      addTearDown(c.dispose);
      c.listen(myNameTodoProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return c;
    }

    test('물어본 폰에만 물음이 오고, 안 물어본 폰에는 없음', () async {
      await up('p', '김철수');
      await up('q', '김철수');
      await up('r', '박하늘');
      final docs = [
        for (final m in await roster.fetchDocs('a'))
          if (m.uid != 'r') m,
      ];
      await roster.askLetters('a', uids(docs));
      final q = (await phone('p', '김철수')).read(myNameTodoProvider).valueOrNull?.ask;
      expect(q?.uid, 'p');
      expect(q?.used, isEmpty);
      expect((await phone('r', '박하늘')).read(myNameTodoProvider).valueOrNull?.ask, isNull);
    });

    test('양육국이 정한 이름을 받고, 바꾼 뒤에는 조용함', () async {
      await up('p', '이순신');
      final docs = await roster.fetchDocs('a');
      await roster.rename('a', docs, {docs.single: '이순신A'});
      final c = await phone('p', '이순신');
      expect(c.read(myNameTodoProvider).valueOrNull?.name, '이순신A');
      await c.read(myNameProvider.notifier).set('이순신A');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.read(myNameTodoProvider).valueOrNull, (name: null, ask: null));
    });
  });
}
