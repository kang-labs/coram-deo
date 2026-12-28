import 'package:flutter/widgets.dart';

import '../../core/models/course.dart';

/// 줄바꿈 금지 글자(U+2060 WORD JOINER). 눈에 안 보이고 폭이 0이에요.
const wordJoiner = '\u2060';

/// 줄이 바뀌지 않는 띄어쓰기
const nbsp = '\u00A0';

/// 한글 단어 한가운데서 줄이 바뀌지 않게(CSS `word-break: keep-all`) 단어 안 글자 사이에 [wordJoiner]를 넣어요.
/// 띄어쓰기와 줄바꿈에서만 줄이 바뀌고, 한 단어가 줄보다 길면 어쩔 수 없이 글자 단위로 꺾여요.
/// 화면에 그릴 때만 쓰고, 읽어 주기용 글에는 원래 글자열을 쓰세요([KeepAllText]).
String keepAll(String s) {
  final out = StringBuffer();
  int? prev;
  for (final r in s.runes) {
    // 영문끼리는 원래 안 갈라져요
    if (prev != null && _joinable(prev) && _joinable(r) && (_isHangul(prev) || _isHangul(r))) out.write(wordJoiner);
    out.writeCharCode(r);
    prev = r;
  }
  return out.toString();
}

bool _isHangul(int c) =>
    (c >= 0xAC00 && c <= 0xD7A3) || // 음절
    (c >= 0x1100 && c <= 0x11FF) || // 자모
    (c >= 0x3130 && c <= 0x318F); // 호환 자모

/// 한글, 영문·숫자·문장 부호, 가운뎃점('반장·총무'). 이모지와 결합 문자는 건드리지 않아요.
bool _joinable(int c) => _isHangul(c) || (c >= 0x21 && c <= 0x7E) || c == 0xB7;

/// 이름과 '님'이 떨어지지 않게 붙인 글
String personName(String name) => '${name.trim().replaceAll(' ', nbsp)}$nbsp님';

/// 가운뎃점 뒤에서만 줄이 바뀌는 반 제목 (예: 25기 양육훈련 · 양육A반).
/// 반 이름이 한 줄보다 길 만하면 그 안의 띄어쓰기에서도 바뀌어요(단어가 끊기는 것보다 나아서).
String courseTitle(Course c) {
  String glue(String s) => s.replaceAll(' ', nbsp);
  final name = c.name.length > 12 ? c.name : glue(c.name);
  final title = c.fullTitle;
  if (title == c.name) return name;
  final group = glue(c.groupTitle);
  return title == c.groupTitle ? group : '$group$nbsp· $name';
}

/// [keepAll]을 적용한 Text. 읽어 주기에는 원래 글자열을 써요.
class KeepAllText extends StatelessWidget {
  const KeepAllText(this.data, {super.key, this.style, this.textAlign});

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text(
    keepAll(data),
    semanticsLabel: data.replaceAll(nbsp, ' ').replaceAll('\u200B', ''),
    style: style,
    textAlign: textAlign,
  );
}
