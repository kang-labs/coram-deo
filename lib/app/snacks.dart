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

/// 아래 알림은 모두 이것으로 띄워요. 떠 있거나 기다리던 앞 알림은 바로 치워요.
/// 줄을 세우면 여러 명을 이어서 처리할 때 알림이 한참 밀리고, '실행 취소'가 방금 한 일이 아니라 그 앞의 일을 되돌려요.
extension LatestSnackBar on ScaffoldMessengerState {
  void showLatest(SnackBar snackBar) => this
    ..clearSnackBars()
    ..showSnackBar(snackBar);
}
