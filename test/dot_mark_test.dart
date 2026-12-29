// ·는 안 해도 되는 주면 점, 사유를 적었으면 말풍선
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/features/record/ui/mark_glyph.dart';
import 'package:coram_deo/features/table/ui/record_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
}
