import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_template.dart';
import '../../course/logic/course_providers.dart';
import '../../staff/logic/class_book.dart';
import '../logic/roster_providers.dart';
import 'roster_view.dart';

/// 반장·총무: 내 기록 > 우리 반 (보기와 등록 알림만)
class RosterTab extends ConsumerWidget {
  const RosterTab({super.key, required this.course});

  final Course course;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      RosterView(course: course, members: ref.watch(myClassMembersProvider));
}

/// 양육국·관리자: 반 출석부 보기·고치기·점수. 위에서 같은 학기 다른 반으로 바로 넘어가요.
class AdminRosterScreen extends ConsumerStatefulWidget {
  const AdminRosterScreen({super.key, required this.course, this.week});

  final Course course;

  /// 처음 보여 줄 주차(1부터). 없으면 오늘 주.
  final int? week;

  @override
  ConsumerState<AdminRosterScreen> createState() => _AdminRosterScreenState();
}

class _AdminRosterScreenState extends ConsumerState<AdminRosterScreen> {
  late String _id = widget.course.id;

  @override
  Widget build(BuildContext context) {
    // 배점·일정을 고치면 바로 바뀌게 서버의 지금 반을 봐요
    final classes = [
      for (final c in ref.watch(allCoursesProvider).valueOrNull ?? const <Course>[])
        if (c.semester == widget.course.semester) c,
    ];
    final course = classes.firstWhere((c) => c.id == _id, orElse: () => widget.course);
    final subtitle = Theme.of(context).textTheme.bodyMedium!.merge(const TextStyle(fontSize: 13));
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: toolbarHeightFor(context, subtitle: course.groupTitle.isEmpty ? null : subtitle),
        title: PopupMenuButton<String>(
          tooltip: '다른 반 보기',
          enabled: classes.length > 1,
          initialValue: course.id,
          onSelected: (id) => setState(() => _id = id),
          itemBuilder: (_) => [
            for (final c in classes) PopupMenuItem(value: c.id, child: Text([c.groupTitle, c.name].join(' ').trim())),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(course.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (classes.length > 1) ...[const SizedBox(width: 4), const Icon(LucideIcons.chevronDown, size: 20)],
                ],
              ),
              if (course.groupTitle.isNotEmpty) MutedText(course.groupTitle, style: subtitle),
            ],
          ),
        ),
      ),
      body: RosterView(
        key: ValueKey(course.id),
        course: course,
        week: course.id == widget.course.id ? widget.week : null,
        members: ref.watch(adminClassMembersProvider(course.id)),
        manage: true,
        scores: ref.watch(classScoresProvider((course.id, CourseTemplate.idOf(course)))),
      ),
    );
  }
}
