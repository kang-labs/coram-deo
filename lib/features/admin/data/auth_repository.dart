import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

/// 양육국·관리자 구글 로그인 (관리 전용 Firebase 앱). 훈련생은 로그인하지 않아요.
class AuthRepository {
  AuthRepository(this._auth, this._google);

  final FirebaseAuth _auth;
  final GoogleSignIn _google;

  /// GoogleSignIn은 앱에서 한 번만 초기화해야 해서 Future를 저장해 둡니다.
  /// 안드로이드는 google-services.json의 웹 클라이언트 ID를 자동으로 씁니다.
  static Future<void>? _googleReady;

  /// 예전 버전에서 숫자 비밀번호로 들어온 채면 로그아웃해요 (서버가 구글 로그인만 받아요)
  Stream<User?> authStateChanges() => _auth.authStateChanges().asyncMap((user) async {
    if (user == null) return null;
    try {
      if ((await user.getIdTokenResult()).signInProvider == 'password') {
        await _auth.signOut();
        return null;
      }
    } catch (_) {
      // 오프라인이라 확인을 못 하면 로그인한 대로 둬요 (서버 규칙이 다시 확인해요)
    }
    return user;
  });

  /// 구글 계정으로 로그인. 사용자가 창을 닫으면 false(오류 아님). 웹은 팝업 창.
  Future<bool> signInWithGoogle() async {
    if (kIsWeb) {
      try {
        await _auth.signInWithPopup(GoogleAuthProvider());
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-popup-request') return false;
        rethrow;
      }
      return true;
    }
    await (_googleReady ??= _google.initialize());
    final GoogleSignInAccount account;
    try {
      account = await _google.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
    final credential = GoogleAuthProvider.credential(idToken: account.authentication.idToken);
    await _auth.signInWithCredential(credential);
    return true;
  }

  /// 구글 계정 선택 상태도 지워서, 다음 로그인 때 계정을 다시 고를 수 있게 합니다.
  Future<void> signOut() async {
    if (kIsWeb) return _auth.signOut();
    await (_googleReady ??= _google.initialize());
    await Future.wait([_google.signOut(), _auth.signOut()]);
  }
}
