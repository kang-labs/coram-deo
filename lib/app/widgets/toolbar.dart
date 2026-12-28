import 'dart:math';

import 'package:flutter/material.dart';

import '../text/measure.dart';

/// AppBar가 제목 글자를 키우는 상한 (Flutter AppBar 안의 값과 같아요)
const _maxTitleScale = 1.34;

/// 제목(과 아랫줄 [subtitle])이 다 들어가는 AppBar 높이. 넘칠 때만 [base]보다 커져요.
double toolbarHeightFor(BuildContext context, {TextStyle? subtitle, double base = kToolbarHeight}) {
  final theme = Theme.of(context);
  final title = theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge!;
  double line(TextStyle s) => textSize(context, '가Ag', s, maxScaleFactor: _maxTitleScale).height;
  final height = line(title) + (subtitle == null ? 0 : line(title.merge(subtitle)));
  // 위아래로 2씩 숨 쉴 틈
  return max(base, height.ceilToDouble() + 4);
}
