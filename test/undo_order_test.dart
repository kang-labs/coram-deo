// 이어서 두 번 했을 때 '실행 취소'는 방금 한 일을 되돌려야 해요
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
}
