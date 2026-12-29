import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../week/logic/week_providers.dart';
import '../logic/na_providers.dart';
import 'na_sheet.dart';

/// 양육국 반 현황: 그 주에 해당 없는 항목과 고르기 단추. 다음 주보다 뒤 주에서는 아무것도 없어요.
class NaCard extends ConsumerWidget {
  const NaCard({super.key, required this.week, required this.fallback, required this.onSaved});

  /// 현황에서 고른 주차(1부터). null이면 이번 주.
  final int? week;

  /// 못 불러왔을 때 주차 제목에 쓰는, 전에 받은 반들
  final List<Course> fallback;

  /// 저장한 뒤. 보던 주와 다른 주를 바꿨으면 그 주차, 아니면 null.
  final ValueChanged<int?> onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(naBoardProvider);
    final today = ref.watch(todayProvider);
    if (async.isLoading && !async.hasValue) return const NaCardLoading();
    final failed = async.hasError;
    final now = (failed ? NaBoard(fallback) : async.requireValue).forWeek(week, today);
    if (now == null) return const SizedBox.shrink();
    final chosen = [
      for (final p in now.parts)
        if (now.chosen.contains((sunday: now.sunday, itemId: p.itemId, partId: p.partId))) p.title,
    ];
    return _Frame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            // 글자를 크게 키워 한 줄에 안 들어가면 단추가 제목 아래로
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KeepAllText(
                      '${now.number}주차 해당 없는 항목',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    if (failed) const MutedText('불러오지 못했어요', keepWords: true, style: TextStyle(fontSize: 13)),
                  ],
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  onPressed: failed
                      ? () => ref.invalidate(allCoursesProvider)
                      : () async {
                          final saved = await showNaSheet(context, now.sunday);
                          if (saved != null) onSaved(saved.sunday == now.sunday ? null : saved.number);
                        },
                  child: Text(failed ? '다시 시도' : '고르기'),
                ),
              ],
            ),
          ),
          if (chosen.isNotEmpty && !failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 4, 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [for (final t in chosen) _Chip(t)]),
            ),
        ],
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: SoftCard(padding: const EdgeInsets.fromLTRB(15, 9, 11, 9), child: child),
  );
}

/// 정한 항목 하나 (누르는 것이 아니에요)
class _Chip extends StatelessWidget {
  const _Chip(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: p.surfaceMuted, borderRadius: BorderRadius.circular(10)),
      child: DotLabel(
        title,
        dotColor: p.inkSoft,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
      ),
    );
  }
}

/// 불러오는 동안 카드 자리
class NaCardLoading extends StatelessWidget {
  const NaCardLoading({super.key});

  @override
  Widget build(BuildContext context) {
    Widget box(double width, double height, double radius) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: context.palette.line, borderRadius: BorderRadius.circular(radius)),
    );
    return Semantics(
      label: '해당 없는 항목을 불러오는 중',
      child: _Frame(
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [box(120, 14, 8), box(84, 48, 24)]),
      ),
    );
  }
}
