/// 기록요령 카드의 내용 (순수 Dart): 그 반에 있는 항목만 골라 카드와 짧은 줄을 만들어요.
library;

import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart';
import '../../../core/models/course_items.dart';
import '../../../core/models/course_template.dart';

/// 카드 종류 (순서대로 보여요)
enum GuideKind {
  attend('출석', '출석, 지각, 결석 중에서 골라요'),
  check('체크', '했어요, 안 했어요 중에서 골라요'),
  days('요일', '한 날의 요일을 눌러요'),
  score('점수', '');

  const GuideKind(this.title, this.spoken);

  final String title;

  /// 견본 그림 대신 화면 낭독기가 읽는 말
  final String spoken;
}

/// 한 줄은 토막 목록이에요. 좁으면 토막 사이에서 먼저 줄이 바뀌어요.
typedef GuideLine = List<String>;

typedef GuideCard = ({
  GuideKind kind,
  List<GuideLine> lines,

  /// 견본 단추의 칸 종류 (출석, 체크 카드만)
  PartType? sample,
});

/// 새벽기도 줄. 숫자는 기본 과정 틀의 값이에요: 과정 틀은 양육국만 읽을 수 있어서(firestore.rules)
/// 모두에게 같은 숫자를 보여요. 틀에서 새벽기도 기준을 바꾸면 이 문구도 함께 살펴야 해요.
GuideLine? _dawnLine(PartDef part) {
  final rule = CourseTemplate.standard.minusOf('dawn', part);
  final goal = rule['goal'] ?? 0, each = rule['x'] ?? 0;
  return goal > 0 && each > 0 ? ['새벽기도는 주 $goal회,', '모자라면 1회마다 −$each'] : null;
}

/// 카드의 고정 문장이 기대는 기본 글의 줄 (줄 앞머리로 찾아요)
enum GuideRule {
  attend('- 출석:'),
  prep('- 교재예습:'),
  prayer('- 기도:'),
  dawn('- 새벽기도:');

  const GuideRule(this.prefix);

  final String prefix;

  /// [defaultGuide]의 그 줄 (없으면 null. 시험이 확인해요)
  String? get line => _defaultLines.where((l) => l.startsWith(prefix)).firstOrNull;
}

/// [items]는 반의 항목, [guide]는 반의 기록요령 글.
/// 글을 적어 둔 반에서 어떤 규칙의 기본 줄을 고쳤거나 지웠으면 그 문장은 빼요('우리 반 안내'와 어긋나지 않게).
List<GuideCard> guideCards(List<ItemDef> items, {String guide = ''}) {
  final written = {for (final line in guide.split('\n')) line.trim()}..remove('');
  bool keeps(GuideRule rule) => written.isEmpty || written.contains(rule.line);
  final parts = [
    for (final item in items)
      for (final part in item.parts) (item: item, part: part),
  ];
  bool has(PartType type) => parts.any((e) => e.part.type == type);
  Iterable<PartDef> daysOf(String itemId) => [
    for (final e in parts)
      if (e.item.id == itemId && e.part.type == PartType.days) e.part,
  ];
  final scores = [
    for (final e in parts)
      if (e.part.type.isScore) partTitle(e.item, e.part),
  ];
  final dawn = daysOf('dawn').firstOrNull;
  return [
    if (has(PartType.attend))
      (
        kind: GuideKind.attend,
        lines: [
          if (keeps(GuideRule.attend)) const ['결석 3회면 과락,', '미리 반장에게'],
        ],
        sample: PartType.attend,
      ),
    if (has(PartType.mark) || has(PartType.ox))
      (
        kind: GuideKind.check,
        lines: [
          if (parts.any((e) => e.part.type == PartType.mark && e.part.dotReason)) const ['사유가 있으면 사유를 적어요'],
          if (keeps(GuideRule.prep) && parts.any((e) => e.item.id == 'prep')) const ['교재예습은 손으로', '(5절 이상은 첫 절·끝 절)'],
        ],
        sample: has(PartType.mark) ? PartType.mark : PartType.ox,
      ),
    if (has(PartType.days))
      (
        kind: GuideKind.days,
        lines: [
          if (keeps(GuideRule.prayer) && daysOf('prayer').isNotEmpty) const ['기도는 1시간 한 날'],
          if (keeps(GuideRule.dawn) && dawn != null) ?_dawnLine(dawn),
        ],
        sample: null,
      ),
    if (scores.isNotEmpty)
      (
        kind: GuideKind.score,
        lines: [
          ['${scores.join('·')} 점수를 적어요'],
        ],
        sample: null,
      ),
  ];
}

final _defaultLines = {for (final line in defaultGuide.split('\n')) line.trim()};

/// '우리 반 안내'로 보여 줄 글: 기본 글에 없는 줄만 (줄 앞뒤 공백은 빼고 비교해요). 남는 줄이 없으면 null.
/// 적은 순서와 빈 줄 묶음은 그대로 두고, 맨 앞뒤 빈 줄은 빼요.
String? classNote(String guide) {
  final kept = <String>[];
  // 마지막으로 남긴 줄 뒤에 이어진 빈 줄 수 (줄이 빠져 빈 줄이 겹치면 가장 긴 것만)
  var blank = 0, run = 0;
  for (final line in guide.split('\n')) {
    final bare = line.trim();
    if (bare.isEmpty) {
      run++;
      if (run > blank) blank = run;
      continue;
    }
    run = 0;
    if (_defaultLines.contains(bare)) continue;
    if (kept.isNotEmpty) kept.addAll(List.filled(blank, ''));
    kept.add(line.trimRight());
    blank = 0;
  }
  return kept.isEmpty ? null : kept.join('\n');
}
