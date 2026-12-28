import 'package:flutter/material.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';

/// 이름 고르기 칸 하나. [onTap]이 없으면 못 고르는 칸, [selected]면 지금 고른 칸.
typedef LetterCell = ({String name, String? note, bool selected, VoidCallback? onTap});

/// 이름 뒤 글자 고르기: '김철수A' 같은 큰 단추를 두 칸씩. 이름이 길거나 글자가 크면 한 줄에 하나씩.
/// [strong]이면 훈련생용으로 테두리와 글자를 더 또렷하게.
class LetterGrid extends StatelessWidget {
  const LetterGrid({super.key, required this.cells, this.strong = false});

  final List<LetterCell> cells;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final hasNote = cells.any((c) => c.note != null);
    Widget cell(int i) => _Cell(cells[i], strong: strong, noteSpace: hasNote);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (var i = 0; i < cells.length; i += 2)
          if (i + 1 < cells.length) FitPair.equal(first: cell(i), second: cell(i + 1)) else cell(i),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.cell, {required this.strong, required this.noteSpace});

  final LetterCell cell;
  final bool strong;

  /// 옆 칸에 작은 글이 있으면 키를 맞춰요
  final bool noteSpace;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (:name, :note, :selected, :onTap) = cell;
    final off = onTap == null && !selected;
    final (bg, fg, border) = selected
        ? (p.primary, p.onPrimary, p.primary)
        : off
        ? (p.surfaceMuted, p.inkSoft, p.surfaceMuted)
        : (p.surface, p.primary, strong ? p.primary : p.line);
    final scaler = MediaQuery.textScalerOf(context);
    final small = TextStyle(
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: selected ? p.onPrimary : p.inkSoft,
    );
    return Semantics(
      button: true,
      enabled: !off,
      selected: selected,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: noteSpace ? 20 + scaler.scale(46) : 68),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeepAllText(
                  name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: strong ? 20 : 17,
                    height: 1.3,
                    fontWeight: off ? FontWeight.w600 : FontWeight.w800,
                    color: fg,
                  ),
                ),
                if (note != null) KeepAllText(note, textAlign: TextAlign.center, style: small),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
