// 반 전체를 다루는 저장소 시험용 가짜 서버 (fake_cloud_firestore에 진짜와 다른 점을 채운 것)
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// transaction은 다 읽고 한꺼번에 저장해요(merge도 돼요). 안에서 던진 예외는 웹처럼 다른 예외로 바뀌어요.
class FakeServerDb extends FakeFirebaseFirestore {
  /// 못 읽는 문서 (인터넷이 끊긴 것처럼)
  String? unreadable;

  /// transaction이 이 문서를 읽기 바로 전에 다른 폰이 하는 일 (한 번)
  Future<void> Function()? meanwhile;

  @override
  Future<void> maybeThrowSecurityException(String path, Object method) async {
    if ('$method'.endsWith('read') && path == unreadable) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
  }

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final other = meanwhile;
    meanwhile = null;
    await other?.call();
    final tx = _Tx(batch());
    final T result;
    try {
      result = await transactionHandler(tx);
    } on FirebaseException {
      rethrow;
    } catch (e) {
      throw StateError('Dart exception thrown from converted Future: $e');
    }
    await tx.batch.commit();
    return result;
  }
}

class _Tx implements Transaction {
  _Tx(this.batch);

  final WriteBatch batch;
  bool _wrote = false;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> documentReference) {
    if (_wrote) throw StateError('transaction은 다 읽은 다음에 써야 해요');
    return documentReference.get();
  }

  Transaction _write(void Function() write) {
    _wrote = true;
    write();
    return this;
  }

  @override
  Transaction set<T>(DocumentReference<T> documentReference, T data, [SetOptions? options]) =>
      _write(() => batch.set(documentReference, data, options));

  @override
  Transaction update(DocumentReference documentReference, Map<String, dynamic> data) =>
      _write(() => batch.update(documentReference, data));

  @override
  Transaction delete(DocumentReference documentReference) => _write(() => batch.delete(documentReference));
}
