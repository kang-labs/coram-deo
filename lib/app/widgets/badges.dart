import 'package:flutter/material.dart';

import '../text/keep_all.dart';
import '../theme.dart';

/// 아이콘 뱃지·강조 영역의 색 조합. 실제 색은 테마 팔레트에서 정해집니다.
enum Tone {
  primary,
  accent,
  warm,
  success,
  danger,
  neutral;

  /// (전경색, 배경색)
  (Color, Color) colors(AppPalette p) => switch (this) {
    Tone.primary => (p.primary, p.primarySoft),
    Tone.accent => (p.accent, p.accentSoft),
    Tone.warm => (p.warm, p.warmSoft),
    Tone.success => (p.success, p.successSoft),
    Tone.danger => (p.danger, p.dangerSoft),
    Tone.neutral => (p.inkSoft, p.surfaceMuted),
  };
}

/// 파스텔 배경 위에 아이콘을 올린 둥근 뱃지
class IconBubble extends StatelessWidget {
  const IconBubble({super.key, required this.icon, this.tone = Tone.primary, this.size = 44});

  final IconData icon;
  final Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = tone.colors(context.palette);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.36)),
      child: Icon(icon, color: fg, size: size * 0.5),
    );
  }
}

/// 둥근 작은 배지 (휴강, 숨김 등)
class TinyBadge extends StatelessWidget {
  const TinyBadge(this.label, {super.key, this.tone = Tone.primary, this.ink = false});

  final String label;
  final Tone tone;

  /// 글자를 본문 색으로, 조금 크게 (노란 바탕처럼 색 글자가 흐려 보이는 배지)
  final bool ink;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = tone.colors(context.palette);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(100)),
      child: Text(
        label,
        style: TextStyle(color: ink ? context.palette.ink : fg, fontSize: ink ? 12 : 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// 앞에 점이 붙은 글 ('· 해당 없음', 정한 항목). 글이 두 줄이면 점은 첫 줄에 맞춰요.
class DotLabel extends StatelessWidget {
  const DotLabel(this.text, {super.key, required this.style, this.dotColor, this.gap = 7});

  final String text;
  final TextStyle style;

  /// 없으면 글자 색
  final Color? dotColor;
  final double gap;

  static const _dot = 7.0;

  @override
  Widget build(BuildContext context) {
    final merged = DefaultTextStyle.of(context).style.merge(style);
    final line = MediaQuery.textScalerOf(context).scale(merged.fontSize!) * (merged.height ?? 1.4);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: (line - _dot) / 2, right: gap),
          child: SizedBox.square(
            dimension: _dot,
            child: DecoratedBox(
              decoration: BoxDecoration(color: dotColor ?? style.color, shape: BoxShape.circle),
            ),
          ),
        ),
        Flexible(child: KeepAllText(text, style: style)),
      ],
    );
  }
}

/// 양육국이 정한 '해당 없음' 표시 (체크 칸, 고치기 창, 반 현황이 같은 모양)
class NaLabel extends StatelessWidget {
  const NaLabel({super.key, this.color, this.fontSize = 15, this.gap = 8});

  /// 없으면 흐린 글자 색
  final Color? color;
  final double fontSize;
  final double gap;

  @override
  Widget build(BuildContext context) => DotLabel(
    '해당 없음',
    gap: gap,
    style: TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.35,
      color: color ?? context.palette.inkSoft,
    ),
  );
}

/// 보조 설명 글씨 (흐린 색 본문)
class MutedText extends StatelessWidget {
  const MutedText(this.text, {super.key, this.textAlign, this.style, this.keepWords = false});

  final String text;
  final TextAlign? textAlign;

  /// 크기 등 추가로 덮어쓸 스타일 (색은 무시됩니다)
  final TextStyle? style;

  /// 낱말 가운데에서 줄이 바뀌지 않게
  final bool keepWords;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium!;
    final s = base.merge(style).copyWith(color: context.palette.inkSoft);
    return keepWords ? KeepAllText(text, textAlign: textAlign, style: s) : Text(text, textAlign: textAlign, style: s);
  }
}
