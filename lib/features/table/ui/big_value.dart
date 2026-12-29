import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../record/logic/part_display.dart';
import '../../roster/logic/roster_providers.dart';
import '../../record/ui/mark_glyph.dart';
import '../../week/logic/week_math.dart';

/// 주별 보기의 칸 값 하나를 크게 (멀리서도 보이게). 칸 값만 watch 해요.
///
/// - ○ / X / · / 지: 직접 그린 표시(같은 크기 상자). 사유는 값 아래 작은 글씨
/// - 성경·큐티·기도·새벽기도: 한 날 수 (예: 5 /7)
/// - 비었으면 흐린 '–'
class BigValue extends ConsumerWidget {
  const BigValue({super.key, required this.part, required this.week, required this.itemId, this.subLabel});

  final PartDef part;

  /// 주차 (1부터)
  final int week;
  final String itemId;

  static const valueSize = 26.0;

  /// ○·X·· ·지 표시 상자 (모두 같은 크기 → 줄마다 위치가 맞아요)
  static const markBox = 36.0;

  /// 여러 칸 항목의 칸 이름 (출석, 후기 …). 칸 하나면 null.
  final String? subLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final entry = ref.watch(shownRecordProvider.select((r) => r.entry(week, itemId, part.id)));
    final small = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.inkSoft);
    final note = part.dotReason ? entry.note : null;
    final core = _core(context, ref, entry.value, small, hasNote: note != null);
    final row = subLabel == null
        ? core
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(subLabel!, style: small.copyWith(fontSize: 14)),
              const SizedBox(width: 8),
              core,
            ],
          );
    if (note == null) return row;
    // 사유는 값 아래 따로 한 줄(최대 두 줄), 오른쪽 정렬
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        row,
        Text(note, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: small),
      ],
    );
  }

  Widget _core(BuildContext context, WidgetRef ref, Object? value, TextStyle small, {required bool hasNote}) {
    final p = context.palette;
    TextStyle big(Color color) =>
        TextStyle(fontSize: valueSize, fontWeight: FontWeight.w800, height: 1.1, color: color);
    Widget box(Widget child) => SizedBox(
      width: markBox,
      height: markBox,
      child: Center(child: child),
    );
    final dash = box(
      Text(
        '–',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: p.hint),
      ),
    );

    if (part.type.isScore) {
      final text = scoreText(value);
      if (text.isNotEmpty) return Text(text, style: big(p.ink));
      // 숫자가 아니면 예전에 ○/X/·로 체크한 값이라 아래에서 그대로 그려요
    }
    // 요일 칸도 해당 없는 주는 점으로
    if (!part.type.isDaily || value == MarkValue.dot.code) {
      final mark = MarkValue.fromCode(value);
      if (mark == null) return dash;
      return box(
        MarkGlyph(value: mark, type: part.type, color: markTone(mark).colors(p).$1, size: 30, hasNote: hasNote),
      );
    }

    final mask = value is int ? value : 0;
    final count = countDays(mask);
    if (count == 0) return dash;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text('$count', style: big(p.ink)),
        Text(' /$daysPerWeek', style: small),
      ],
    );
  }
}
