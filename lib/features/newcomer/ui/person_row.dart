import 'package:flutter/material.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';

/// 창 안의 사람 한 줄: 이름(+폰 코드), 반, 오른쪽 단추들. 글자를 크게 쓰면 단추가 아랫줄로 내려가요.
class PersonRow extends StatelessWidget {
  const PersonRow({super.key, required this.name, required this.sub, required this.action, this.code});

  final String name;
  final String sub;
  final String? code;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: FitPair.trailing(
        trailing: action,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KeepAllText(
                  name,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.ink),
                ),
                if (code != null)
                  Text(
                    code!,
                    semanticsLabel: '폰 코드 $code',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.inkSoft),
                  ),
              ],
            ),
            MutedText(sub, keepWords: true, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// 줄 사이에 선이 있는 하얀 카드
class PersonCard extends StatelessWidget {
  const PersonCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => SoftCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    child: Column(
      children: [
        for (final (i, r) in rows.indexed) ...[if (i > 0) const Divider(), r],
      ],
    ),
  );
}

/// 줄 안의 작은 단추 모양 (높이 40, 누르는 자리는 48)
final smallButton = ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
);
