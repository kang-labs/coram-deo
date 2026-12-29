import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/layout.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../archive/ui/past_books_screen.dart';
import '../../roster/logic/roster_providers.dart';
import '../logic/vacation_providers.dart';

/// 방학 동안 '이번 주'와 '내 기록': 안내, 방금 마친 훈련 요약, 지난 출석부 단추.
/// 반을 받는 중이면 요약 자리만 비워 두고, 못 받았거나 고른 반이 없으면 안내와 단추만 보여요.
class VacationView extends ConsumerWidget {
  const VacationView({super.key, required this.course});

  final AsyncValue<Course?> course;

  static const _maxWidth = 480.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height;
    final summary = switch (course) {
      AsyncValue(valueOrNull: final c?) => _SummaryCard(course: c),
      AsyncValue(isLoading: true) => const _LoadingCard(),
      _ => null,
    };
    final button = FilledButton(
      style: FilledButton.styleFrom(minimumSize: Size(wide ? 150 : 200, wide ? 44 : 52)),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PastBooksScreen())),
      child: const KeepAllText('지난 출석부 보기', textAlign: TextAlign.center),
    );
    final head = _Head(compact: wide);
    // 가로 화면은 안내와 단추를 왼쪽, 요약을 오른쪽에 (낮아서 위아래로 쌓으면 잘려요)
    final content = wide && summary != null
        ? Row(
            children: [
              Expanded(child: Column(children: [head, const SizedBox(height: 10), button])),
              const SizedBox(width: 20),
              Expanded(child: summary),
            ],
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: Column(
              children: [
                head,
                SizedBox(height: wide ? 10 : 24),
                if (summary != null) ...[summary, const SizedBox(height: 20)],
                button,
              ],
            ),
          );
    return Column(
      children: [
        if (ref.watch(vacationOfflineProvider).valueOrNull ?? false) const _OfflineBanner(),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: AppLayout.sidePadding, vertical: wide ? 8 : 24),
              child: content,
            ),
          ),
        ),
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      IconCircle(icon: LucideIcons.calendarCheck, size: compact ? 48 : 104),
      SizedBox(height: compact ? 8 : 24),
      KeepAllText('지금은 방학이에요', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
      SizedBox(height: compact ? 2 : 8),
      const MutedText('새 훈련이 시작되면 반을 골라 주세요.', textAlign: TextAlign.center, keepWords: true),
    ],
  );
}

/// 방금 마친 훈련: 반, 기간, 내 출석 수. 체크한 것이 없으면 그렇다고만.
class _SummaryCard extends ConsumerWidget {
  const _SummaryCard({required this.course});

  final Course course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(shownRecordProvider);
    // 양육국이 정한 '해당 없음'만 있으면 체크한 것이 없는 거예요
    final empty = ref.watch(fixedRecordProvider.select((r) => r.isEmpty));
    final at = empty ? null : myAttendance(course, record);
    final align = empty ? TextAlign.center : TextAlign.start;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MutedText(
            '방금 마친 훈련',
            keepWords: true,
            textAlign: align,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          KeepAllText(
            courseTitle(course),
            textAlign: align,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          MutedText(
            empty ? '체크한 기록이 없어요.' : coursePeriod(course),
            keepWords: true,
            textAlign: align,
            style: const TextStyle(fontSize: 13),
          ),
          if (at != null) ...[
            const Divider(height: 25),
            CountRow([('출석', at.o), ('지각', at.late), ('결석', at.x)]),
          ],
        ],
      ),
    );
  }
}

/// 반 정보를 받는 동안 요약 자리
class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, double height) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: width,
      child: Container(
        height: height,
        margin: const EdgeInsets.only(top: 8),
        decoration: BoxDecoration(color: context.palette.surfaceMuted, borderRadius: BorderRadius.circular(8)),
      ),
    );
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MutedText('불러오는 중이에요', keepWords: true, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          bar(0.7, 14),
          bar(0.55, 14),
          bar(1, 40),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      color: p.warmSoft,
      padding: const EdgeInsets.symmetric(horizontal: AppLayout.sidePadding, vertical: 10),
      child: Row(
        children: [
          Icon(LucideIcons.cloudOff, size: 18, color: p.warm),
          const SizedBox(width: 10),
          Expanded(
            child: KeepAllText('인터넷 연결이 없어요.', style: TextStyle(color: p.ink, fontSize: 14)),
          ),
        ],
      ),
    );
  }
}
