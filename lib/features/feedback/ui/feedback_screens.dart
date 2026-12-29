import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/snacks.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/seen_at.dart';
import '../../course/data/course_repository.dart';
import '../../course/logic/course_providers.dart';
import '../../notice/data/push_service.dart';
import '../../notice/logic/notice_providers.dart';
import '../../record/logic/record_providers.dart';
import '../../roster/logic/roster_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../data/feedback_repository.dart';
import '../logic/feedback_providers.dart';

/// 설정 > 피드백 보내기
class FeedbackWriteScreen extends ConsumerStatefulWidget {
  const FeedbackWriteScreen({super.key});

  @override
  ConsumerState<FeedbackWriteScreen> createState() => _FeedbackWriteScreenState();
}

class _FeedbackWriteScreenState extends ConsumerState<FeedbackWriteScreen> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uid = await ref.read(memberUidProvider.future);
      if (uid == null) {
        // 첫 익명 로그인이 안 됐으면(오프라인) 다음에 다시 하게
        ref.invalidate(memberUidProvider);
        throw StateError('로그인 안 됨');
      }
      final repo = ref.read(feedbackRepositoryProvider);
      final id = repo.newId();
      final confirmed = await CourseRepository.confirmedWithin(
        repo.add(
          id,
          uid: uid,
          text: _text.text.trim(),
          name: ref.read(myNameProvider),
          course: ref.read(currentCourseProvider).valueOrNull?.fullTitle ?? '',
        ),
      );
      // 관리자 폰 알림은 못 보내도 괜찮아요 (관리 화면에 숫자로 보여요)
      final user = ref.read(memberUserProvider);
      if (confirmed && user != null && PushService.available) {
        ref.read(pushServiceProvider).feedback(id, user).catchError((Object e) => debugPrint('피드백 알림 실패: $e'));
      }
      messenger.showLatest(SnackBar(content: Text(confirmed ? '피드백을 보냈어요. 고마워요.' : '인터넷이 연결되면 보내져요.')));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('피드백 보내기 실패: $e');
      if (!mounted) return;
      setState(() => _busy = false);
      await showInfoDialog(
        context,
        title: '보내지 못했어요',
        body: '인터넷 연결을 확인하고 다시 보내 주세요.${e is FirebaseException ? ' (${e.code})' : ''}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('피드백 보내기')),
    body: ListView(
      padding: AppLayout.listPadding(context, top: 12),
      children: [
        TextField(
          controller: _text,
          maxLength: 1000,
          minLines: 6,
          maxLines: 14,
          decoration: const InputDecoration(
            labelText: '내용',
            hintText: '불편한 점이나 바라는 점을 적어 주세요',
            alignLabelWithHint: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        const MutedText('이름과 반이 함께 관리자에게 가요.', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy || _text.text.trim().isEmpty ? null : _send,
          icon: const Icon(LucideIcons.send),
          label: Text(_busy ? '보내는 중' : '보내기'),
        ),
      ],
    ),
  );
}

/// 받은 피드백 (관리자만)
class FeedbackListScreen extends ConsumerStatefulWidget {
  const FeedbackListScreen({super.key});

  @override
  ConsumerState<FeedbackListScreen> createState() => _FeedbackListScreenState();
}

class _FeedbackListScreenState extends ConsumerState<FeedbackListScreen> {
  late final DateTime _seenBefore = ref.read(seenAtProvider(feedbackSeenKey));

  Future<void> _remove(FeedbackEntry f) async {
    final ok = await showConfirmDialog(context, title: '이 피드백을 지울까요?', body: '되돌릴 수 없어요.', ok: '지우기');
    if (!ok || !mounted) return;
    await saveWithNotice(context, ref.read(adminFeedbackRepositoryProvider).remove(f.id), '피드백을 지웠어요.');
  }

  @override
  Widget build(BuildContext context) {
    // 처음 그릴 때 읽어 둬야 '새 피드백' 표시가 맞아요
    final seenBefore = _seenBefore;
    final async = ref.watch(feedbackListProvider);
    final list = async.valueOrNull;
    if (list?.firstOrNull?.at case final latest?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(seenAtProvider(feedbackSeenKey).notifier).markSeen(latest);
      });
    }
    return Scaffold(
      appBar: AppBar(title: const Text('받은 피드백')),
      body: list == null
          ? async.hasError
                ? EmptyState(
                    icon: LucideIcons.cloudOff,
                    title: '피드백을 못 불러왔어요',
                    message: '인터넷 연결을 확인하고 다시 불러와 주세요.',
                    action: OutlinedButton(
                      onPressed: () => ref.invalidate(feedbackListProvider),
                      child: const Text('다시 불러오기'),
                    ),
                  )
                : const Center(child: CircularProgressIndicator())
          : list.isEmpty
          ? const EmptyState(
              icon: LucideIcons.messageSquare,
              title: '아직 받은 피드백이 없어요',
              message: '사람들이 설정 > 피드백 보내기에서 보내면 여기에 모여요.',
            )
          : ListView(
              padding: AppLayout.listPadding(context),
              children: [
                for (final f in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(f.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                    if (f.at?.isAfter(seenBefore) ?? false) const TinyBadge('새 피드백', tone: Tone.warm),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '피드백 지우기',
                                onPressed: () => _remove(f),
                                icon: const Icon(LucideIcons.trash2, size: 20),
                              ),
                            ],
                          ),
                          MutedText(
                            [if (f.course.isNotEmpty) f.course, if (f.at != null) monthDay(f.at!)].join(', '),
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(f.text, style: const TextStyle(fontSize: 15, height: 1.5)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
