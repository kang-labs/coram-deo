// 지난 출석부는 '주별 | 표' 고르기 없이 표만 보여요
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/features/archive/ui/past_books_screen.dart';
import 'package:coram_deo/features/record/data/course_record.dart';
import 'package:coram_deo/features/record/data/local_store.dart';
import 'package:coram_deo/features/table/logic/table_view_provider.dart';
import 'package:coram_deo/features/table/ui/check_table_tab.dart';
import 'package:coram_deo/features/table/ui/week_pages_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_course.dart';

void main() {
  for (final (label, size) in const [('폰', Size(360, 780)), ('가로', Size(780, 360)), ('펼친 화면', Size(820, 900))]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('지난 출석부는 표만 ($label, 글자 $scale배)', (tester) async {
        // 체크표를 '주별'로 골라 둔 폰이어도 표로
        SharedPreferences.setMockInitialValues({
          LocalStore.nameKey: '홍길동',
          TableViewController.storageKey: TableView.week.name,
        });
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.of(AppThemeId.fallback),
              home: PastBookScreen(book: (course: fakeCourse(), record: CourseRecord.empty, justEnded: true)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(WeekRecordGrid), findsOneWidget);
        expect(find.byType(WeekPagesView), findsNothing);
        expect(find.text(TableView.week.label), findsNothing);
        expect(find.text(TableView.grid.label), findsNothing);
        expect(find.text('이미지로 저장'), findsOneWidget);
        // 폰에 기억한 체크표 보기는 그대로
        expect(prefs.getString(TableViewController.storageKey), TableView.week.name);
      });
    }
  }
}
