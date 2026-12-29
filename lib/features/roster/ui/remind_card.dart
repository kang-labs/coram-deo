import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/snacks.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../notice/data/push_service.dart';
import '../../notice/logic/notice_providers.dart';
import '../../course/logic/course_providers.dart';
import '../../staff/logic/class_book.dart';
import '../../week/logic/week_providers.dart';
import '../data/roster_repository.dart';
import '../logic/roster_providers.dart';

/// 그 주 출석을 아직 안 적은 사람과 '등록 알림 보내기' (반장·총무, 양육국).
/// 출석 칸이 없는 반이거나 방학이면 아무것도 안 보여요.
class RemindCard extends ConsumerStatefulWidget {
  const RemindCard({super.key, required this.course, required this.week, required this.members, required this.manage});

  final Course course;
  final int week;
  final List<Member> members;

  /// 양육국 화면이면 구글 로그인으로, 반장·총무면 이 폰의 로그인으로 보내요
  final bool manage;

  @override
  ConsumerState<RemindCard> createState() => _RemindCardState();
}

class _RemindCardState extends ConsumerState<RemindCard> {
  bool _busy = false;

  Future<void> _send(List<Member> to) async {
    final names = [for (final m in to) '${m.name} 님'].join(', ');
    final ok = await showConfirmDialog(
      context,
      title: '등록 알림을 보낼까요?',
      body: '$names 폰에 "${widget.week}주차 출석을 등록해 주세요" 알림이 가요.',
      ok: '보내기',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    String done;
    try {
      final user = ref.read(widget.manage ? managerUserProvider : memberUserProvider);
      await ref.read(pushServiceProvider).remind(widget.course.id, widget.week, user!);
      done = '등록 알림을 보냈어요. 알림을 꺼 둔 폰에는 안 가요.';
    } on PushException catch (e) {
      done = e.status == 429 ? '1시간 안에 이미 보냈어요. 조금 뒤에 다시 보내 주세요.' : '알림을 보내지 못했어요. (${e.status})';
    } catch (e) {
      debugPrint('등록 알림 실패: $e');
      done = '알림을 보내지 못했어요. 인터넷 연결을 확인해 주세요.';
    }
    messenger.showLatest(SnackBar(content: Text(done)));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    // 양육국은 인터넷 없이 끝낸 것도 바로 아는 쪽을 봐요
    final vacation = widget.manage
        ? ref.watch(staffSemesterProvider)?.onVacation
        : ref.watch(vacationProvider).valueOrNull;
    if ((vacation ?? false) || attendPart(widget.course) == null) return const SizedBox.shrink();
    final me = ref.watch(memberUidProvider).valueOrNull;
    final to = [
      for (final m in unregistered(widget.course, widget.members, widget.week, ref.watch(todayProvider)))
        if (m.uid != me) m,
    ];
    if (to.isEmpty) return const SizedBox.shrink();
    final last = ref
        .watch(lastRemindProvider((manage: widget.manage, course: widget.course.id, week: widget.week)))
        .valueOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${widget.week}주차 출석을 아직 안 적은 사람', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            MutedText([for (final m in to) m.name].join(', ')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy || !PushService.available ? null : () => _send(to),
              icon: const Icon(LucideIcons.bellRing),
              label: Text(_busy ? '보내는 중' : '${to.length}명에게 등록 알림 보내기'),
            ),
            if (!PushService.available)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: MutedText('폰 알림을 아직 준비하는 중이에요.', style: TextStyle(fontSize: 13)),
              )
            else if (last != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: MutedText('${dayTime(last.at)}에 ${last.by} 님이 보냈어요.', style: const TextStyle(fontSize: 13)),
              ),
          ],
        ),
      ),
    );
  }
}
