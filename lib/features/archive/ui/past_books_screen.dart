import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/layout.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../record/logic/record_providers.dart';
import '../../roster/logic/roster_providers.dart';
import '../../table/ui/check_table_tab.dart';
import '../../week/logic/week_math.dart';
import '../../week/logic/week_providers.dart';

/// 설정 > 지난 출석부: 전에 들은 반 목록 (보기만)
class PastBooksScreen extends ConsumerWidget {
  const PastBooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(pastBooksProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('지난 출석부')),
      body: books.isEmpty
          ? const EmptyState(
              icon: LucideIcons.history,
              title: '아직 지난 출석부가 없어요',
              message: '새 학기가 시작되거나 반을 바꾸면 전에 체크한 기록이 여기에 모여요.',
            )
          : ListView.separated(
              padding: AppLayout.listPadding(context),
              itemCount: books.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final c = books[i].course;
                return SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => PastBookScreen(book: books[i]))),
                  child: Row(
                    children: [
                      const IconBubble(icon: LucideIcons.bookOpen, tone: Tone.accent, size: 40),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (books[i].justEnded) ...[
                              const TinyBadge('방금 마친 훈련', ink: true),
                              const SizedBox(height: 4),
                            ],
                            KeepAllText(
                              courseTitle(c),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            MutedText(coursePeriod(c), keepWords: true, style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                      Icon(LucideIcons.chevronRight, color: context.palette.hint),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// 기간 글 (예: 2026.9.12 ~ 11.28 · 12주)
String coursePeriod(Course c) {
  String md(DateTime d) => '${d.month}.${d.day}';
  final dates = c.classDates.nonNulls.toList();
  if (dates.isEmpty) return '${c.weeks.length}주';
  final first = dates.first, last = dates.last;
  final end = last.year == first.year ? md(last) : '${last.year}.${md(last)}';
  return '${first.year}.${md(first)} ~ $end · ${c.weeks.length}주';
}

/// 지난 출석부 한 권: 그때 체크표를 표로만 보여 줘요. 고칠 수는 없어요.
class PastBookScreen extends ConsumerWidget {
  const PastBookScreen({super.key, required this.book});

  final PastBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = book.course;
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(title: Text(c.fullTitle)),
      // 체크표 화면을 그대로 쓰되, 기록은 이 반 것으로, 고치기는 막고, 오늘 주 강조는 없앰
      body: ProviderScope(
        overrides: [
          shownRecordProvider.overrideWithValue(book.record),
          recordReadOnlyProvider.overrideWithValue(true),
          currentWeekIndexProvider.overrideWithValue(currentWeekIndex(c.classDates, today)),
          todayWeekIndexProvider.overrideWithValue(null),
        ],
        child: CheckTableTab(course: c, gridOnly: true),
      ),
    );
  }
}
