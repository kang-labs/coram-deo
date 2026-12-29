// 이어서 두 번 했을 때 '실행 취소'는 방금 한 일을 되돌려야 해요
import 'dart:io';

import 'package:coram_deo/app/snacks.dart';
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/features/newcomer/ui/staff_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('앞 알림이 떠 있을 때 또 해도 실행 취소는 나중 것만 되돌려요', (tester) async {
    final undone = <String>[];
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.of(AppThemeId.fallback),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    void done(String what) =>
        showDone(context, ScaffoldMessenger.of(context), '$what 바꿨어요.', undo: () async => undone.add(what));

    done('첫째');
    await tester.pumpAndSettle();
    done('둘째');
    await tester.pumpAndSettle();
    expect(find.text('실행 취소'), findsOneWidget);
    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();
    expect(undone, ['둘째']);
    // 치운 앞 알림이 뒤늦게 다시 나오지 않아요
    expect(find.text('실행 취소'), findsNothing);
  });

  testWidgets('알림을 이어서 여러 번 띄워도 마지막 것만 남아요', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    final messenger = tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
    for (var i = 1; i <= 6; i++) {
      messenger.showLatest(SnackBar(content: Text('$i번째')));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('6번째'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    // 4초 뒤에는 밀린 알림 없이 끝나요
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  test('아래 알림은 모두 showLatest로 띄워요', () {
    final direct = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            !f.path.endsWith('snacks.dart') &&
            f.readAsStringSync().contains('.showSnackBar('))
          f.path,
    ];
    expect(direct, isEmpty);
  });
}
