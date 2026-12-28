import 'package:flutter/material.dart';

/// 화면의 글자 설정(크기·굵게·언어)대로 그렸을 때 [text] 한 줄이 차지하는 크기.
/// [style]은 기본 스타일까지 합친 최종 스타일이에요.
Size textSize(BuildContext context, String text, TextStyle style, {double maxScaleFactor = double.infinity}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context) ? style.copyWith(fontWeight: FontWeight.bold) : style,
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxScaleFactor),
    locale: Localizations.maybeLocaleOf(context),
  )..layout();
  final size = painter.size;
  painter.dispose();
  return size;
}
