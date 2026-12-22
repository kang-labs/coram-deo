import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/push_config.dart';

/// 받을 알림 주제: 전체, 내 반, 나(등록 알림), 관리자면 피드백. push/worker.mjs와 같은 이름이에요.
Set<String> pushTopics(String? courseId, String uid, {bool admin = false}) => {
  'all',
  if (courseId != null) 'course_$courseId',
  'user_$uid',
  if (admin) adminTopic,
};

const adminTopic = 'admin';

/// 알림 서버가 거절했을 때 ([status]는 HTTP 번호, 429면 1시간 안에 이미 보냄)
class PushException implements Exception {
  const PushException(this.status);

  final int status;

  @override
  String toString() => '알림 서버 응답 $status';
}

/// 폰 알림 켜기·주제 맞추기·보내기
class PushService {
  PushService(this._prefs);

  final SharedPreferences _prefs;

  static const _topicsKey = 'push.topics', _tokenKey = 'push.token', _askedKey = 'push.asked';

  /// 이 앱에서 알림을 쓸 수 있는지 (서버를 아직 안 정했으면 false)
  static bool get available => pushUrl.isNotEmpty && (!kIsWeb || webPushKey.isNotEmpty);

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  static bool _granted(NotificationSettings s) =>
      s.authorizationStatus == AuthorizationStatus.authorized ||
      s.authorizationStatus == AuthorizationStatus.provisional;

  Future<bool> isOn() async => available && _granted(await _fcm.getNotificationSettings());

  /// 알림 권한 묻기. 아이폰 웹은 꼭 버튼을 누른 때 불러야 해요.
  Future<bool> ask() async => available && _granted(await _fcm.requestPermission());

  /// 안드로이드는 처음 한 번 저절로 물어봐요
  Future<void> askOnce() async {
    if (kIsWeb || !available || _prefs.getBool(_askedKey) == true) return;
    await _prefs.setBool(_askedKey, true);
    await ask();
  }

  /// 받는 주제를 지금 반과 로그인에 맞춰요. 달라진 것만 바꿔요. [admin]은 관리자로 로그인했을 때 그 구글 로그인.
  Future<void> sync(String? courseId, User user, {User? admin}) async {
    if (!await isOn()) return;
    final want = pushTopics(courseId, user.uid, admin: admin != null);
    var have = (_prefs.getStringList(_topicsKey) ?? const []).toSet();
    final token = await _fcm.getToken(vapidKey: kIsWeb ? webPushKey : null);
    if (token == null) return;
    // 새 폰으로 옮겨 오면(백업 복원) 설정은 남아도 주제는 처음부터 다시 받아야 해요
    if (token != _prefs.getString(_tokenKey)) have = {};
    final add = want.difference(have), remove = have.difference(want);
    if (add.isEmpty && remove.isEmpty) return;
    if (kIsWeb) {
      // 웹은 주제를 스스로 못 골라서 알림 서버가 대신 해 줘요
      // 피드백 주제는 관리자 로그인으로만 넣어 줘요
      if (admin != null && add.remove(adminTopic)) {
        await _call('topics', admin, {
          'token': token,
          'add': [adminTopic],
          'remove': const <String>[],
        });
      }
      await _call('topics', user, {
        'token': token,
        'add': [...add],
        'remove': [...remove],
      });
    } else {
      await Future.wait([
        for (final t in add) _fcm.subscribeToTopic(t),
        for (final t in remove) _fcm.unsubscribeFromTopic(t),
      ]);
    }
    await _prefs.setString(_tokenKey, token);
    await _prefs.setStringList(_topicsKey, [...want]);
  }

  /// 올린 공지를 폰 알림으로 보내기 (서버가 보낸 사람의 권한을 확인하고 공지를 직접 읽어 보내요)
  Future<void> send(String noticeId, User user) => _call('send', user, {'id': noticeId});

  /// 그 주 출석을 안 적은 사람에게 등록 알림 (누구에게 보낼지는 서버가 직접 확인해요)
  Future<void> remind(String course, int week, User user) => _call('remind', user, {'course': course, 'week': week});

  /// 새 피드백이 왔다고 관리자에게 알리기 (내용은 알림에 안 적어요)
  Future<void> feedback(String id, User user) => _call('feedback', user, {'id': id});

  Future<void> _call(String path, User user, Map<String, Object> body) async {
    final r = await http
        .post(
          Uri.parse('$pushUrl/$path'),
          headers: {'authorization': 'Bearer ${await user.getIdToken()}', 'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 204) throw PushException(r.statusCode);
  }
}
