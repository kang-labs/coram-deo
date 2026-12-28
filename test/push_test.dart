import 'dart:async';

import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/notice/data/notice_repository.dart';
import 'package:coram_deo/features/notice/data/push_service.dart';
import 'package:coram_deo/features/notice/data/topic_book.dart';
import 'package:coram_deo/features/notice/logic/notice_providers.dart';
import 'package:coram_deo/features/notice/ui/notice_screens.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/features/staff/logic/staff_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 알림 서버 흉내: 실제로 받고 있는 주제
class _Server {
  final topics = <String>{};

  Future<void> apply(Set<String> add, Set<String> remove) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    topics
      ..addAll(add)
      ..removeAll(remove);
  }
}

class _FakePush extends PushService {
  _FakePush(super.prefs);

  bool on = false;

  @override
  Future<bool> isOn() async => on;
}

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('받는 알림 주제', () {
    test('반을 연달아 바꿔도 마지막 반 알림만 받아요', () async {
      final book = TopicBook(prefs), server = _Server();
      await book.sync('t', {'all', 'a'}, server.apply);
      await Future.wait([
        book.sync('t', {'all', 'b'}, server.apply),
        book.sync('t', {'all', 'c'}, server.apply),
      ]);
      expect(server.topics, {'all', 'c'});
    });

    test('새 반은 됐는데 예전 반 해지가 실패해도, 다음에 둘 다 해지해요', () async {
      final book = TopicBook(prefs), server = _Server();
      await book.sync('t', {'all', 'a'}, server.apply);
      await expectLater(
        book.sync('t', {'all', 'b'}, (add, _) async {
          server.topics.addAll(add);
          throw StateError('해지 실패');
        }),
        throwsStateError,
      );
      expect(server.topics, {'all', 'a', 'b'});
      // 앱을 다시 켠 것처럼 장부를 새로 만들어요
      await TopicBook(prefs).sync('t', {'all', 'c'}, server.apply);
      expect(server.topics, {'all', 'c'});
    });

    test('반을 바꾸다 실패한 뒤 예전 반으로 돌아오면 다시 받아요', () async {
      final book = TopicBook(prefs), server = _Server();
      await book.sync('t', {'all', 'a'}, server.apply);
      await expectLater(
        book.sync('t', {'all', 'b'}, (_, remove) async {
          server.topics.removeAll(remove);
          throw StateError('구독 실패');
        }),
        throwsStateError,
      );
      await book.sync('t', {'all', 'a'}, server.apply);
      expect(server.topics, {'all', 'a'});
    });

    test('같으면 아무것도 안 하고, 알림 번호가 바뀌면 처음부터 다시 받아요', () async {
      final book = TopicBook(prefs), server = _Server();
      await book.sync('t', {'all', 'a'}, server.apply);
      await book.sync('t', {'all', 'a'}, (_, _) async => fail('바뀐 것이 없어요'));
      final fresh = _Server();
      await book.sync('t2', {'all', 'a'}, fresh.apply);
      expect(fresh.topics, {'all', 'a'});
    });
  });

  testWidgets('공지 탭: 알림을 허락하거나 폰 설정에서 켜고 돌아오면 안내가 사라져요', (tester) async {
    final push = _FakePush(prefs);
    var answer = Completer<void>();
    var synced = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          pushServiceProvider.overrideWithValue(push),
          pushSyncProvider.overrideWith((ref) {
            synced++;
            return answer.future;
          }),
          noticesProvider.overrideWithValue(const AsyncData(<Notice>[])),
          allCoursesProvider.overrideWith((ref) => Stream.value(const [])),
          isManagerProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.of(AppThemeId.fallback),
          home: const Scaffold(body: NoticesTab()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('폰 알림이 꺼져 있어요'), findsOneWidget);

    // 권한 창에서 '허용'을 눌러 맞추기가 끝남
    push.on = true;
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('폰 알림이 꺼져 있어요'), findsNothing);
    final before = synced;

    Future<void> leaveAndReturn() async {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
    }

    push.on = false;
    await leaveAndReturn();
    expect(find.text('폰 알림이 꺼져 있어요'), findsOneWidget);
    push.on = true;
    await leaveAndReturn();
    expect(find.text('폰 알림이 꺼져 있어요'), findsNothing);
    // 다시 켰으니 주제도 다시 맞춰요
    expect(synced, greaterThan(before));
  });
}
