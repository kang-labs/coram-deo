import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../../core/seen_at.dart';
import '../../../core/web_env.dart';
import '../../course/data/course_repository.dart';
import '../../course/logic/course_providers.dart';
import '../../home/logic/home_providers.dart';
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../data/notice_repository.dart';
import '../data/push_service.dart';
import '../logic/notice_providers.dart';

/// 받는 곳 글: 전체 또는 반 이름들
String noticeTarget(Notice n, List<Course> courses) {
  if (n.courseIds.isEmpty) return '전체';
  final names = [
    for (final c in courses)
      if (n.courseIds.contains(c.id)) c.name,
  ];
  return names.isEmpty ? '지난 반' : names.join(', ');
}

String noticeDay(Notice n) => n.at == null ? '올리는 중' : monthDay(n.at!);

/// 공지 한 장을 가운데 팝업으로. [preview]면 보내기 전 미리보기로, '보내기'를 눌렀을 때 true.
/// [onDelete]가 있으면(양육국장·관리자) 공지 취소 단추도 보여요 (모두에게서 지워져요).
Future<bool> showNoticeDialog(
  BuildContext context,
  Notice n,
  List<Course> courses, {
  bool preview = false,
  VoidCallback? onDelete,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        // 글자를 크게 쓰는 폰에서만 안이 밀려요
        scrollable: true,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MutedText('양육국 공지', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 4),
            Text(n.title),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (n.body.isNotEmpty) ...[
              Text(n.body, style: TextStyle(fontSize: 16, height: 1.6, color: dialog.palette.ink)),
              const SizedBox(height: 12),
            ],
            MutedText(
              '${preview ? '받는 곳: ' : '${noticeDay(n)}, '}${noticeTarget(n, courses)}',
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          if (onDelete != null)
            TextButton(
              onPressed: () {
                Navigator.pop(dialog);
                onDelete();
              },
              child: const Text('공지 취소'),
            ),
          if (preview) TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(preview ? '보내기' : '확인')),
        ],
      ),
    ) ??
    false;

/// 공지 탭: 전체 공지와 내 반 공지 (새것 먼저). 누르면 가운데 팝업.
class NoticesTab extends ConsumerStatefulWidget {
  const NoticesTab({super.key});

  @override
  ConsumerState<NoticesTab> createState() => _NoticesTabState();
}

class _NoticesTabState extends ConsumerState<NoticesTab> {
  /// 이번에 탭을 열기 전까지 본 때 ('새 공지' 표시). 탭을 떠나면 비워요.
  DateTime? _seenBefore;

  /// 폰 알림이 켜졌는지. 확인하기 전에는 null.
  bool? _pushOn;

  /// 폰 설정에서 알림을 켜거나 끄고 돌아왔을 때 다시 확인해요
  AppLifecycleListener? _resume;

  @override
  void initState() {
    super.initState();
    if (PushService.available) {
      _resume = AppLifecycleListener(onResume: _checkPush);
      _checkPush();
    }
  }

  @override
  void dispose() {
    _resume?.dispose();
    super.dispose();
  }

  Future<void> _checkPush() async {
    // 아이폰 사파리 탭은 알림 기능이 아예 없어 실패해요. 꺼진 것으로 보고 켜는 방법을 안내해요.
    final on = await ref.read(pushServiceProvider).isOn().catchError((_) => false);
    if (!mounted || on == _pushOn) return;
    final turnedOn = on && _pushOn == false;
    setState(() => _pushOn = on);
    if (turnedOn) ref.invalidate(pushSyncProvider);
  }

  Future<void> _turnOn() async {
    // 아이폰은 홈 화면 아이콘으로 연 앱에서만 알림을 켤 수 있어요
    if (kIsWeb && isAppleDevice && isBrowserTab) {
      await showInfoDialog(context, title: '홈 화면 아이콘으로 열어 주세요', body: '아이폰은 홈 화면에 추가한 아이콘으로 열어야 알림을 켤 수 있어요.');
      return;
    }
    final on = await ref.read(pushServiceProvider).ask();
    if (!mounted) return;
    setState(() => _pushOn = on);
    if (on) {
      ref.invalidate(pushSyncProvider);
    } else {
      await showInfoDialog(context, title: '알림이 꺼져 있어요', body: '폰 설정에서 하나님앞에서 앱의 알림을 켜 주세요.');
    }
  }

  Future<void> _delete(Notice n) async {
    final ok = await showConfirmDialog(
      context,
      title: '공지를 취소할까요?',
      body: '모든 사람의 공지 탭에서 사라져요. 이미 간 폰 알림은 남아요.',
      ok: '공지 취소',
      // '취소'라고 쓰면 '공지 취소'와 헷갈려요
      cancel: '그대로 두기',
    );
    if (!ok || !mounted) return;
    await saveWithNotice(context, ref.read(noticeRepositoryProvider).remove(n.id), '공지를 취소했어요.');
  }

  @override
  Widget build(BuildContext context) {
    // 처음 열 때 권한 창에 답한 뒤에도 다시 확인해요 (이 탭은 답하기 전에 미리 만들어져요)
    if (PushService.available) {
      ref.listen(pushSyncProvider, (_, s) {
        if (!s.isLoading) _checkPush();
      });
    }
    final async = ref.watch(noticesProvider);
    final courses = ref.watch(allCoursesProvider).valueOrNull ?? const <Course>[];
    final canDelete = ref.watch(isDirectorProvider);
    final list = async.valueOrNull;
    // 탭을 보고 있을 때만 본 것으로 (하단 탭은 모두 미리 만들어져요)
    if (ref.watch(homeTabProvider) != HomeTab.notice) {
      _seenBefore = null;
    } else {
      final DateTime seenBefore = _seenBefore ?? ref.read(seenAtProvider(noticeSeenKey));
      _seenBefore = seenBefore;
      final latest = list?.firstOrNull?.at;
      if (latest != null && latest.isAfter(seenBefore)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(seenAtProvider(noticeSeenKey).notifier).markSeen(latest);
        });
      }
    }
    return Column(
      children: [
        if (_pushOn == false)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 8, AppLayout.sidePadding, 0),
            child: SoftCard(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
              child: Row(
                children: [
                  const Expanded(child: Text('폰 알림이 꺼져 있어요')),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
                    onPressed: _turnOn,
                    child: const Text('알림 켜기'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: list == null
              ? async.hasError
                    ? const EmptyState(
                        icon: LucideIcons.cloudOff,
                        title: '공지를 못 불러왔어요',
                        message: '인터넷 연결을 확인하고 다시 열어 주세요.',
                      )
                    : const Center(child: CircularProgressIndicator())
              : list.isEmpty
              ? const EmptyState(icon: LucideIcons.megaphone, title: '아직 공지가 없어요', message: '양육국에서 공지를 보내면 여기에 모여요.')
              : ListView(
                  padding: AppLayout.listPadding(context),
                  children: [
                    for (final n in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SoftCard(
                          padding: const EdgeInsets.all(16),
                          onTap: () =>
                              showNoticeDialog(context, n, courses, onDelete: canDelete ? () => _delete(n) : null),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      n.title,
                                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  if (_seenBefore != null && (n.at?.isAfter(_seenBefore!) ?? false))
                                    const TinyBadge('새 공지', tone: Tone.warm),
                                ],
                              ),
                              if (n.body.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(n.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: MutedText(noticeDay(n), style: const TextStyle(fontSize: 13))),
                                  MutedText(noticeTarget(n, courses), style: const TextStyle(fontSize: 13)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// 공지 쓰기 (양육국·관리자): 전체 또는 반을 골라 보내요
class NoticeWriteScreen extends ConsumerStatefulWidget {
  const NoticeWriteScreen({super.key});

  @override
  ConsumerState<NoticeWriteScreen> createState() => _NoticeWriteScreenState();
}

class _NoticeWriteScreenState extends ConsumerState<NoticeWriteScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  /// 고른 반. 비면 전체.
  final _courses = <String>{};
  bool _all = true;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send(List<Course> courses) async {
    final repo = ref.read(noticeRepositoryProvider);
    final notice = Notice(
      id: repo.newId(),
      title: _title.text.trim(),
      body: _body.text.trim(),
      courseIds: _all ? const [] : [..._courses],
      by: ref.read(managerNameProvider),
    );
    // 받는 사람이 볼 팝업을 먼저 보여 주고 물어봐요
    if (!await showNoticeDialog(context, notice, courses, preview: true) || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final confirmed = await CourseRepository.confirmedWithin(repo.add(notice));
      final sent = confirmed && await _push(notice.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            !confirmed
                ? '인터넷이 연결되면 공지가 올라가요. 폰 알림은 가지 않아요.'
                : sent
                ? '공지를 올리고 폰 알림을 보냈어요.'
                : '공지는 올렸어요. 폰 알림은 보내지 못했어요.',
          ),
        ),
      );
      if (mounted) Navigator.pop(context);
    } on FirebaseException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await showInfoDialog(context, title: '공지를 올리지 못했어요', body: '권한이나 인터넷 연결을 확인해 주세요. (${e.code})');
    }
  }

  Future<bool> _push(String id) async {
    final user = ref.read(managerUserProvider);
    if (!PushService.available || user == null) return false;
    try {
      await ref.read(pushServiceProvider).send(id, user);
      return true;
    } catch (e) {
      debugPrint('폰 알림 보내기 실패: $e');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(visibleCoursesProvider).valueOrNull ?? const <Course>[];
    return Scaffold(
      appBar: AppBar(title: const Text('공지 보내기')),
      body: ListView(
        padding: AppLayout.listPadding(context),
        children: [
          const SheetLabel('받는 곳'),
          SelectPills<bool>(
            options: SelectPills.simple({true: '전체', false: '반 고르기'}),
            selected: _all,
            onSelected: (v) => setState(() => _all = v ?? true),
          ),
          if (!_all) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in courses)
                  FilterChip(
                    label: Text(c.name),
                    selected: _courses.contains(c.id),
                    onSelected: (on) => setState(() => on ? _courses.add(c.id) : _courses.remove(c.id)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          TextField(
            controller: _title,
            maxLength: 20,
            decoration: const InputDecoration(labelText: '제목'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            maxLength: 100,
            minLines: 4,
            maxLines: 6,
            // 팝업 한 장에 보이게 네 줄까지
            inputFormatters: [
              TextInputFormatter.withFunction((old, next) => '\n'.allMatches(next.text).length > 3 ? old : next),
            ],
            decoration: const InputDecoration(labelText: '내용', helperText: '줄은 네 줄까지', alignLabelWithHint: true),
          ),
          const SizedBox(height: 20),
          ListenableBuilder(
            listenable: _title,
            builder: (context, _) => FilledButton.icon(
              onPressed: _busy || _title.text.trim().isEmpty || (!_all && _courses.isEmpty)
                  ? null
                  : () => _send(courses),
              icon: const Icon(LucideIcons.megaphone),
              label: Text(_busy ? '보내는 중' : '보내기'),
            ),
          ),
        ],
      ),
    );
  }
}
