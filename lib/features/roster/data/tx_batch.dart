import 'package:cloud_firestore/cloud_firestore.dart';

/// 한 번에 쓰기(batch)를 받는 함수를 transaction 안에서도 쓰게 해요. 저장은 transaction이 끝날 때 돼요.
class TxBatch implements WriteBatch {
  TxBatch(this._tx);

  final Transaction _tx;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) => _tx.set(document, data, options);

  @override
  void update(DocumentReference document, Map<String, dynamic> data) => _tx.update(document, data);

  @override
  void delete(DocumentReference document) => _tx.delete(document);

  @override
  Future<void> commit() => throw UnsupportedError('transaction이 저장해요');
}
