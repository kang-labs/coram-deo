// 저장소가 실제로 무엇을 쓰는지 보는 가짜 Firestore (sealed 클래스지만 시험에서만 흉내 내요)
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

/// 서버 답: 바로 확인, 인터넷 없음(폰에만 저장), 권한 없음
enum FakeServer { ok, offline, denied }

/// 메모리에만 있는 Firestore. 앱이 쓰는 읽기·쓰기만 돼요.
class FakeFirestore extends Fake implements FirebaseFirestore {
  FakeFirestore([Map<String, Map<String, dynamic>> docs = const {}]) {
    this.docs.addAll(docs);
  }

  /// 경로 → 문서
  final docs = <String, Map<String, dynamic>>{};
  FakeServer server = FakeServer.ok;
  final _changed = StreamController<void>.broadcast(sync: true);

  /// 서버가 아직 확인 안 한 쓰기가 있는지
  bool pending = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _Col(this, collectionPath);

  @override
  WriteBatch batch() => _Batch(this);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    if (server == FakeServer.offline) throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    final tx = _Tx(this);
    final result = await transactionHandler(tx);
    await tx.batch.commit();
    return result;
  }

  Future<void> _write(List<void Function()> ops) async {
    if (server == FakeServer.denied) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    }
    pending = server == FakeServer.offline;
    for (final op in ops) {
      op();
    }
    _changed.add(null);
    if (pending) await Completer<void>().future;
  }

  Object? _value(Object? v) =>
      v == FieldValue.serverTimestamp() ? (pending ? null : Timestamp.fromDate(DateTime.utc(2026, 11, 28, 12))) : v;

  void _set(String path, Map<String, dynamic> data) =>
      docs[path] = {for (final e in data.entries) e.key: _value(e.value)};

  void _update(String path, Map<Object, Object?> data) {
    final doc = {...?docs[path]};
    for (final MapEntry(:key, :value) in data.entries) {
      value == FieldValue.delete() ? doc.remove(key) : doc['$key'] = _value(value);
    }
    docs[path] = doc;
  }
}

class _Col extends Fake implements CollectionReference<Map<String, dynamic>> {
  _Col(this._db, this.path);

  final FakeFirestore _db;
  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _Doc(_db, '${this.path}/${path ?? 'new'}');
}

class _Doc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Doc(this._db, this.path);

  final FakeFirestore _db;
  @override
  final String path;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => _Col(_db, '$path/$collectionPath');

  _Snap get _snap => _Snap(_db.docs[path], cached: _db.server == FakeServer.offline, pending: _db.pending);

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) async => _snap;

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    yield _snap;
    yield* _db._changed.stream.map((_) => _snap);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) => _db._write([() => _db._set(path, data)]);

  @override
  Future<void> update(Map<Object, Object?> data) => _db._write([() => _db._update(path, data)]);
}

class _Snap extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snap(this._data, {required bool cached, required bool pending}) : metadata = _Meta(cached, pending);

  final Map<String, dynamic>? _data;
  @override
  final SnapshotMetadata metadata;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
}

class _Meta extends Fake implements SnapshotMetadata {
  _Meta(this.isFromCache, this.hasPendingWrites);

  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
}

class _Tx extends Fake implements Transaction {
  _Tx(FakeFirestore db) : batch = _Batch(db);

  final _Batch batch;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> documentReference) => documentReference.get();

  @override
  Transaction set<T>(DocumentReference<T> documentReference, T data, [SetOptions? options]) {
    batch.set(documentReference, data, options);
    return this;
  }

  @override
  Transaction update(DocumentReference documentReference, Map<String, dynamic> data) {
    batch.update(documentReference, data);
    return this;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    batch.delete(documentReference);
    return this;
  }
}

class _Batch extends Fake implements WriteBatch {
  _Batch(this._db);

  final FakeFirestore _db;
  final _ops = <void Function()>[];

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _ops.add(() => _db._set(document.path, data as Map<String, dynamic>));

  @override
  void update(DocumentReference document, Map<Object, Object?> data) =>
      _ops.add(() => _db._update(document.path, data));

  @override
  void delete(DocumentReference document) => _ops.add(() => _db.docs.remove(document.path));

  @override
  Future<void> commit() => _db._write(_ops);
}
