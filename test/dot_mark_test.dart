// ·는 안 해도 되는 주면 점, 사유를 적었으면 말풍선
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/local_storage.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/record/data/local_store.dart';
import 'package:coram_deo/features/record/ui/mark_glyph.dart';
import 'package:coram_deo/features/record/ui/part_inputs.dart';
import 'package:coram_deo/features/table/ui/record_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (note, bubble) in const [(null, false), ('출장', true)]) {
    testWidgets('표 칸: 사유 ${note ?? '없음'}', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.of(AppThemeId.fallback),
          home: Scaffold(
            body: SizedBox(
              width: 60,
              height: 60,
              child: RecordCellView(
                entry: (value: MarkValue.dot.code, note: note),
                type: PartType.mark,
                noteTitle: '5주 사유',
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(LucideIcons.messageCircleMore), bubble ? findsOneWidget : findsNothing);
      if (!bubble) {
        expect(find.descendant(of: find.byType(MarkGlyph), matching: find.byType(CustomPaint)), paints..circle());
      }
      await tester.tap(find.byType(MarkGlyph));
      await tester.pumpAndSettle();
      expect(find.text('5주 사유'), bubble ? findsOneWidget : findsNothing);
    });
  }

  for (final scale in const [1.0, 2.0]) {
    testWidgets('이번 주: 사유를 안 묻는 칸은 해당 없음, 묻는 칸은 사유 (글자 $scale배)', (tester) async {
      SharedPreferences.setMockInitialValues({LocalStore.courseIdKey: 'c', LocalStore.nameKey: '홍길동'});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.of(AppThemeId.fallback),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ItemCard(
                  week: 1,
                  classDate: DateTime(2020, 1, 4),
                  item: const ItemDef(
                    id: 'fest',
                    label: '축제예배',
                    parts: [
                      PartDef(id: 'attend', label: '참석', type: PartType.mark),
                      PartDef(id: 'review', label: '후기', type: PartType.mark, dotReason: false),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('사유'), findsOneWidget);
      expect(find.text('해당 없음'), findsOneWidget);
      // 누르면 사유 창 없이 바로 골라져요
      await tester.tap(find.text('해당 없음'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(prefs.getString('rec.c'), contains('dot'));
      await tester.tap(find.text('사유'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  }
}
