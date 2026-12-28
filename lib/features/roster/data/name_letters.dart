import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../core/models/course.dart' show normalizeName;

/// 이름과 맨 뒤 글자 나누기: '김철수A' → ('김철수', 'A'), '김철수' → ('김철수', '').
/// 영문 이름(John)의 끝 글자는 나누지 않아요. 비교하기 좋게 띄어쓰기는 빼고 영문은 대문자로 돌려줘요.
({String base, String letter}) splitLetter(String name) {
  final n = normalizeName(name);
  final m = RegExp(r'^(.*[^A-Z])([A-Z])$').firstMatch(n);
  return m == null ? (base: n, letter: '') : (base: m[1]!, letter: m[2]!);
}

/// 동명이인일 수 있는 두 이름: 똑같거나, 한쪽만 뒤에 글자가 없을 때 (김철수, 김철수A).
/// 김철수A와 김철수B는 이미 나뉜 이름이라 아니에요.
bool sameNameOrPlain(String a, String b) {
  final x = splitLetter(a), y = splitLetter(b);
  return x.base == y.base && (x.letter == y.letter || x.letter.isEmpty || y.letter.isEmpty);
}

/// 고르는 창에 보여 줄 글자: A~D, 남은 것이 둘보다 적으면 E, F…를 이어서.
List<String> letterChoices(Set<String> taken) {
  var n = 4;
  while (n < 26 && _letters.take(n).where((l) => !taken.contains(l)).length < 2) {
    n += 2;
  }
  return _letters.take(n).toList();
}

final _letters = [for (var i = 0; i < 26; i++) String.fromCharCode(65 + i)];

/// 아직 안 쓴 첫 글자
String freeLetter(Set<String> taken) => _letters.firstWhere((l) => !taken.contains(l), orElse: () => '');

/// 같은 이름 문서 하나 (서버 `courses/{반}/names/{id}`): 양육국이 '다른 사람'이라고 한 폰들이 고른 글자.
@immutable
class NameLetters {
  const NameLetters({this.picks = const {}, this.taken = const {}});

  /// 물어볼 폰(익명 uid) → 고른 글자. 아직이면 ''. 여기 있는 폰만 이 문서를 읽고 자기 칸을 한 번 채울 수 있어요.
  final Map<String, String> picks;

  /// 묻지 않은 사람이 이미 쓰는 글자
  final Set<String> taken;

  factory NameLetters.fromMap(Map<String, dynamic>? m) {
    final picks = m?['picks'], taken = m?['taken'];
    return NameLetters(
      picks: {
        if (picks is Map)
          for (final e in picks.entries) '${e.key}': e.value is String ? e.value as String : '',
      },
      taken: {if (taken is List) ...taken.whereType<String>()},
    );
  }

  Map<String, Object> toMap() => {
    'picks': picks,
    'taken': taken.toList()..sort(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// [uid]가 고를 수 없는 글자
  Set<String> usedBy(String uid) => {
    ...taken,
    for (final e in picks.entries)
      if (e.key != uid && e.value.isNotEmpty) e.value,
  };

  /// 문서 id. '/'는 문서 id로 못 써서 바꿔요.
  static String idOf(String name) => 'n_${splitLetter(name).base.replaceAll('/', '_')}';
}

/// 고르는 사이 다른 사람이 먼저 고른 글자
class LetterTaken implements Exception {
  const LetterTaken();
}

/// 훈련생 폰이 묻는 문서를 읽고 글자를 골라요
class NameLetterRepository {
  NameLetterRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String cid, String id) =>
      _db.collection('courses').doc(cid).collection('names').doc(id);

  Future<NameLetters> fetch(String cid, String id) async =>
      NameLetters.fromMap((await _doc(cid, id).get(const GetOptions(source: Source.server))).data());

  /// [uid] 칸에 [letter]를 적고, 서버에 남은 글자를 돌려줘요. 이미 골라 둔 글자가 있으면 바꾸지 않고 그 글자예요.
  /// 인터넷이 없으면 예외(나중에 몰래 저장되지 않게 transaction으로).
  Future<String> pick(String cid, String id, String uid, String letter) => _db.runTransaction((tx) async {
    final doc = NameLetters.fromMap((await tx.get(_doc(cid, id))).data());
    final before = doc.picks[uid] ?? '';
    if (before.isNotEmpty) return before;
    if (doc.usedBy(uid).contains(letter)) throw const LetterTaken();
    tx.update(_doc(cid, id), {'picks.$uid': letter});
    return letter;
  });
}
