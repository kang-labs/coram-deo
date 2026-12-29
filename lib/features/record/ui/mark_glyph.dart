import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/widgets.dart';
import '../../../core/models/course.dart';

/// 고른 값의 색 조합 (했어요 초록, 안 했어요 빨강, 사유 회색, 지각 주황. 실제 색은 테마)
Tone markTone(MarkValue v) => switch (v) {
  MarkValue.o => Tone.success,
  MarkValue.x => Tone.danger,
  MarkValue.dot => Tone.neutral,
  MarkValue.late => Tone.warm,
};

/// 체크 값 표시: 도톰한 고리(했어요), 둥근 끝 엑스(안 했어요), 시계(지각), 점(안 해도 되는 주), 말풍선(사유를 적은 것).
/// 버튼과 체크표가 같이 써요. 고리와 엑스는 크기와 굵기를 맞추려고 직접 그려요.
class MarkGlyph extends StatelessWidget {
  const MarkGlyph({
    super.key,
    required this.value,
    required this.type,
    required this.color,
    this.size = 18,
    this.hasNote = false,
  });

  final MarkValue value;

  /// 화면 읽기 이름(출석, 했어요 …)을 정해요
  final PartType type;
  final Color color;
  final double size;

  /// 사유를 적었는지. ·는 사유가 있으면 말풍선, 없으면 점이에요.
  final bool hasNote;

  @override
  Widget build(BuildContext context) => Semantics(
    label: value == MarkValue.dot && !hasNote ? '해당 없음' : type.labelOf(value),
    child: switch (value) {
      MarkValue.late => Icon(LucideIcons.clock3, size: size, color: color),
      MarkValue.dot when hasNote => Icon(LucideIcons.messageCircleMore, size: size, color: color),
      _ => CustomPaint(size: Size.square(size), painter: _MarkPainter(value, color)),
    },
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.value, this.color);

  final MarkValue value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = size.center(Offset.zero);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.15
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    if (value == MarkValue.dot) {
      canvas.drawCircle(c, s * 0.18, Paint()..color = color);
      return;
    }
    if (value == MarkValue.o) {
      canvas.drawCircle(c, s * 0.34, stroke);
      return;
    }
    // 고리와 눈으로 보기에 같은 크기가 되도록 조금 작게
    final d = s * 0.27;
    canvas.drawLine(c.translate(-d, -d), c.translate(d, d), stroke);
    canvas.drawLine(c.translate(d, -d), c.translate(-d, d), stroke);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.value != value || old.color != color;
}
