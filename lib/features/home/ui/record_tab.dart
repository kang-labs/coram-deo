import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/layout.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../roster/logic/roster_providers.dart';
import '../../roster/ui/roster_tab.dart';
import '../../schedule/ui/schedule_tab.dart';
import '../../table/ui/check_table_tab.dart';

/// 내 기록 안의 보기. 우리 반은 반장·총무에게만 보여요.
enum RecordView {
  table('체크표'),
  schedule('일정표'),
  roster('우리 반');

  const RecordView(this.label);

  final String label;
}

final recordViewProvider = StateProvider<RecordView>((ref) => RecordView.table);

/// 내 기록: 위 알약으로 체크표, 일정표, 우리 반을 골라요
class RecordTab extends ConsumerWidget {
  const RecordTab({super.key, required this.course});

  final Course course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 반을 바꾸는 중에는 이전 반 값이 남아 있으니 확인이 끝난 뒤에만 우리 반을 보여요
    final leaderState = ref.watch(isLeaderProvider);
    final leader = !leaderState.isLoading && (leaderState.valueOrNull ?? false);
    final picked = ref.watch(recordViewProvider);
    final view = picked == RecordView.roster && !leader ? RecordView.table : picked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 8, AppLayout.sidePadding, 4),
          child: SelectPills<RecordView>(
            options: SelectPills.simple({
              for (final v in RecordView.values)
                if (v != RecordView.roster || leader) v: v.label,
            }),
            selected: view,
            onSelected: (v) => ref.read(recordViewProvider.notifier).state = v ?? view,
          ),
        ),
        Expanded(
          child: switch (view) {
            RecordView.table => CheckTableTab(course: course),
            RecordView.schedule => ScheduleTab(course: course),
            RecordView.roster => RosterTab(course: course),
          },
        ),
      ],
    );
  }
}
