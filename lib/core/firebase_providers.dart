import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Firebase가 준비됐는지 (위젯 테스트처럼 Firebase 없이 돌 때는 서버 일을 건너뛰어요)
bool get firebaseReady => Firebase.apps.isNotEmpty;

/// 관리용 Firebase 앱 이름. 양육국·관리자 구글 로그인은 이 앱에서만 해요.
/// 기본 앱의 로그인(익명)은 이 폰 사람의 기록을 올리는 '내 자리'라서, 구글로 로그인·로그아웃해도 바뀌면 안 되기 때문이에요.
const adminAppName = 'admin';

/// 기본 앱: 반 읽기, 내 기록 올리기(익명 로그인)
final firestoreProvider = Provider<FirebaseFirestore>((ref) => FirebaseFirestore.instance);

final memberAuthProvider = Provider<FirebaseAuth>((ref) => FirebaseAuth.instance);

/// 관리 앱 (main에서 미리 만들어 둬요)
final adminAuthProvider = Provider<FirebaseAuth>((ref) => FirebaseAuth.instanceFor(app: Firebase.app(adminAppName)));

final adminFirestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instanceFor(app: Firebase.app(adminAppName)),
);
