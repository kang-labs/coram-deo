import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/layout.dart';
import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/theme.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart';
import '../../course/logic/course_providers.dart';
import '../../record/logic/part_display.dart';
import '../../record/ui/part_inputs.dart';
import '../../week/logic/week_math.dart';
import '../logic/guide_content.dart';

/// 기록요령: 누르는 방법을 그림(견본)과 짧은 줄로, 반에서 따로 적은 글은 '우리 반 안내'로
void showGuideSheet(BuildContext context) {
  showAppSheet<void>(
    context,
    scrollable: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (_, controller) => _GuideBody(controller),
    ),
  );
}

class _GuideBody extends ConsumerWidget {
  const _GuideBody(this.controller);

  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(currentCourseProvider);
    // 반을 안 골랐거나 못 읽었으면 기본 항목으로
    final course = async.valueOrNull;
    final note = classNote(course?.guide ?? '');
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 0, AppLayout.sidePadding, 24),
      children: [
        const CardHeader(icon: LucideIcons.fileText, title: '기록요령', tone: Tone.success),
        const SizedBox(height: 14),
        if (async.isLoading && !async.hasValue)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          for (final (i, card) in guideCards(course?.items ?? defaultItems, guide: course?.guide ?? '').indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            _GuideCardView(card),
          ],
          if (note != null) ...[const SizedBox(height: 10), _ClassNote(note)],
        ],
      ],
    );
  }
}

/// 카드 하나: 제목, 누르지 못하는 견본, 짧은 줄. 낭독기는 카드를 한 번에 읽어요.
class _GuideCardView extends StatelessWidget {
  const _GuideCardView(this.card);

  final GuideCard card;

  /// 요일 견본에서 한 날 (일·월·화·목·금)
  static const _sampleDays = 0x37;

  Widget? _sample() => switch (card.kind) {
    GuideKind.attend || GuideKind.check => SelectPills<String>(
      dense: true,
      options: markOptions(card.sample!),
      glyph: markPill(card.sample!),
      selected: MarkValue.o.code,
      onSelected: (_) {},
    ),
    GuideKind.days => Row(
      children: [
        for (var i = 0; i < daysPerWeek; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            // 2023-01-01은 일요일
            child: DayChip(day: DateTime.utc(2023, 1, 1 + i), on: isDayOn(_sampleDays, i), showDate: false),
          ),
        ],
      ],
    ),
    GuideKind.score => null,
  };

  Widget? _trailing() => switch (card.kind) {
    GuideKind.days => TinyBadge(dailySummary(_sampleDays)),
    GuideKind.score => FilledButton.tonal(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () {},
      child: Text(scoreText(5), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
    ),
    _ => null,
  };

  /// 그림은 눌리지도(초점도), 단추로 읽히지도 않게
  static Widget _picture(Widget child) => IgnorePointer(
    child: ExcludeFocus(child: ExcludeSemantics(child: child)),
  );

  @override
  Widget build(BuildContext context) {
    final sample = _sample();
    final trailing = _trailing();
    final spoken = [card.kind.title, card.kind.spoken, for (final l in card.lines) l.join(' ')];
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken.where((s) => s.isNotEmpty).join('. '),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: KeepAllText(
                    card.kind.title,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                if (trailing != null) _picture(trailing),
              ],
            ),
            if (sample != null) ...[const SizedBox(height: 10), _picture(sample)],
            if (card.lines.isNotEmpty) SizedBox(height: sample == null ? 4 : 10),
            for (final line in card.lines)
              Wrap(spacing: 4, children: [for (final s in line) KeepAllText(s, style: const TextStyle(fontSize: 14))]),
          ],
        ),
      ),
    );
  }
}

/// 반에서 따로 적은 글
class _ClassNote extends StatelessWidget {
  const _ClassNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(color: context.palette.warmSoft, borderRadius: BorderRadius.circular(AppTheme.radius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const KeepAllText('우리 반 안내', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          SelectableText(text, style: const TextStyle(fontSize: 14, height: 1.5)),
        ],
      ),
    );
  }
}
