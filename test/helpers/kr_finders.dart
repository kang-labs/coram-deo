import 'package:coram_deo/app/text/keep_all.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 화면 글에서 줄바꿈용 글자(U+2060, 줄이 안 바뀌는 띄어쓰기)를 뺀 원래 글
String plainKr(String s) => s.replaceAll(wordJoiner, '').replaceAll(nbsp, ' ').replaceAll('\u200B', '');

/// [KeepAllText]로 그린 글도 찾는 finder (find.text는 숨은 글자 때문에 못 찾아요)
Finder findKr(String s) => find.byWidgetPredicate((w) {
  if (w is! Text) return false;
  final t = w.data ?? w.textSpan?.toPlainText();
  return t != null && plainKr(t) == s;
}, description: '글 "$s"');

/// [findKr]의 일부 일치판
Finder findKrContaining(String s, {bool skipOffstage = true}) => find.byWidgetPredicate(
  (w) {
    if (w is! Text) return false;
    final t = w.data ?? w.textSpan?.toPlainText();
    return t != null && plainKr(t).contains(s);
  },
  description: '"$s"이 든 글',
  skipOffstage: skipOffstage,
);
