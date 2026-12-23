import 'package:flutter/material.dart';

import '../theme.dart';
import 'badges.dart';

/// 숫자와 이름을 나란히 (출석 10, 지각 1 …). 0은 흐리게.
class CountRow extends StatelessWidget {
  const CountRow(this.counts, {super.key});

  final List<(String, int)> counts;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (label, n) in counts)
        Expanded(
          child: Column(
            children: [
              Text(
                '$n',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: n == 0 ? context.palette.inkSoft : context.palette.ink,
                ),
              ),
              // 글자를 크게 써도 낱말이 끊기지 않게
              FittedBox(
                fit: BoxFit.scaleDown,
                child: MutedText(label, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
    ],
  );
}
