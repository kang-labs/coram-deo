import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/text/measure.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';

/// 한 주 일정의 글 칸들 (교재·훈련 내용·암송구절·나눔). 빈 칸은 숨겨요.
/// 이번 주 일정 카드와 일정표가 같이 씁니다.
class WeekDetails extends StatelessWidget {
  const WeekDetails({super.key, required this.week, this.dense = false});

  final WeekInfo week;

  /// 일정표 목록처럼 좁게
  final bool dense;

  /// 글 한 줄짜리 칸 (아이콘, 이름, 글). 암송구절은 따로 그려요.
  static List<(IconData, String, String)> textRowsOf(WeekInfo w) => [
    (LucideIcons.book, '교재', w.book),
    (LucideIcons.bookOpen, '훈련 내용', w.title),
    (LucideIcons.messagesSquare, '나눔', w.sharing),
  ];

  static List<Verse> versesOf(WeekInfo w) => [
    for (final v in w.verses)
      if (!v.isEmpty) v,
  ];

  static bool hasAny(WeekInfo w) => textRowsOf(w).any((r) => r.$3.trim().isNotEmpty) || versesOf(w).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final r in textRowsOf(week))
        if (r.$3.trim().isNotEmpty) r,
    ];
    final verses = versesOf(week);
    final gap = SizedBox(height: dense ? 8 : 12);
    // 훈련 내용 다음에 암송구절, 그 다음 나눔 (교재·훈련 내용 / 구절 / 나눔 순서)
    final before = rows.where((r) => r.$2 != '나눔').toList();
    final after = rows.where((r) => r.$2 == '나눔').toList();
    // 글자를 크게 키워 이름이 이름 칸에 안 들어가면, 모든 칸의 이름을 내용 윗줄로 올려요
    final labelStyle = DefaultTextStyle.of(context).style.merge(_LabeledRow.labelStyle(context));
    final stacked = [
      for (final r in rows) r.$2,
      if (verses.isNotEmpty) '암송구절',
    ].any((l) => textSize(context, l, labelStyle).width > _LabeledRow.labelWidth);
    final children = <Widget>[
      for (final r in before) _LabeledRow(icon: r.$1, label: r.$2, stacked: stacked, child: _plain(r.$3)),
      if (verses.isNotEmpty)
        _LabeledRow(
          icon: LucideIcons.quote,
          label: '암송구절',
          stacked: stacked,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < verses.length; i++) ...[
                // 장절만 있는 구절끼리는 훈련 내용 여러 줄처럼 붙여서, 본문이 있는 구절 사이만 띄워요
                if (i > 0 && (verses[i - 1].text.trim().isNotEmpty || verses[i].text.trim().isNotEmpty))
                  SizedBox(height: dense ? 8 : 12),
                _VerseView(verse: verses[i], dense: dense),
              ],
            ],
          ),
        ),
      for (final r in after) _LabeledRow(icon: r.$1, label: r.$2, stacked: stacked, child: _plain(r.$3)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) gap, children[i]],
      ],
    );
  }

  Widget _plain(String text) => Text(text.trim(), style: TextStyle(fontSize: dense ? 14 : 15, height: 1.45));
}

/// 아이콘 + 작은 이름 + 내용 한 묶음
class _LabeledRow extends StatelessWidget {
  const _LabeledRow({required this.icon, required this.label, required this.stacked, required this.child});

  final IconData icon;
  final String label;

  /// 이름을 내용 윗줄에
  final bool stacked;
  final Widget child;

  static const labelWidth = 64.0;
  static const _iconSize = 18.0;
  static const _iconGap = 8.0;

  static TextStyle labelStyle(BuildContext context) =>
      TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.palette.inkSoft, height: 1.5);

  @override
  Widget build(BuildContext context) {
    final iconBox = Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Icon(icon, size: _iconSize, color: context.palette.primary),
    );
    final name = KeepAllText(label, style: labelStyle(context));
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        iconBox,
        const SizedBox(width: _iconGap),
        if (stacked) Expanded(child: name) else ...[SizedBox(width: labelWidth, child: name), Expanded(child: child)],
      ],
    );
    if (!stacked) return head;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Padding(
          padding: const EdgeInsets.only(left: _iconSize + _iconGap),
          child: child,
        ),
      ],
    );
  }
}

/// 암송구절 하나: 본문 뒤에 (장절)을 붙인 한 문단. 장절은 조금 작고 흐리게. 본문이 없으면 장절만.
/// 예: 하나님의 약속은 … 영광을 돌리게 되느니라 (고후 1:20)
class _VerseView extends StatelessWidget {
  const _VerseView({required this.verse, required this.dense});

  final Verse verse;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final text = verse.text.trim();
    final ref = verse.ref.trim();
    final size = dense ? 14.0 : 15.0;
    if (text.isEmpty) return Text(ref, style: TextStyle(fontSize: size, height: 1.45));
    return Text.rich(
      TextSpan(
        text: text,
        children: [
          if (ref.isNotEmpty)
            TextSpan(
              text: ' ($ref)',
              style: TextStyle(fontSize: size - 2, fontWeight: FontWeight.w600, color: context.palette.inkSoft),
            ),
        ],
      ),
      style: TextStyle(fontSize: size + 1, height: 1.55),
    );
  }
}
