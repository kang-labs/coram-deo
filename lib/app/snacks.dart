import 'package:flutter/material.dart';

import 'text/keep_all.dart';
import 'theme.dart';

/// 단추가 있는 아래 알림(실행 취소 등). 8초 뒤 사라져요.
/// Flutter는 단추가 있으면 누를 때까지 남겨 두는 것이 기본이라 [SnackBar.persist]를 꺼요.
SnackBar actionSnackBar(BuildContext context, String text, {required String label, required VoidCallback onPressed}) {
  final p = context.palette;
  return SnackBar(
    content: KeepAllText(text),
    duration: const Duration(seconds: 8),
    persist: false,
    // 짧은 단추는 글 옆에 그대로 (기본값 0.25면 폰에서 아랫줄로 내려가요)
    actionOverflowThreshold: 0.4,
    action: SnackBarAction(label: label, textColor: p.isDark ? p.primary : p.primarySoft, onPressed: onPressed),
  );
}
