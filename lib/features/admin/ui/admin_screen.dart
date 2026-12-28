import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart';
import '../../../core/models/course_template.dart';
import '../../course/data/course_repository.dart';
import '../../course/data/semester_state.dart';
import '../../course/logic/course_providers.dart';
import 'course_editor_screen.dart';
import '../../roster/logic/roster_providers.dart';
import '../../roster/ui/roster_tab.dart';
import '../../staff/logic/class_book.dart';
import '../../week/logic/week_providers.dart';
import 'leaders_sheet.dart';

/// 반과 학기: 새 학기, 날짜, 반 추가·편집·복사·숨기기 (양육국 탭 > 관리에서 열어요)
class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('반과 학기')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _addCourse(context, ref),
      icon: const Icon(LucideIcons.plus),
      label: const Text('반 추가'),
    ),
    body: const _CourseAdminList(),
  );

  Future<void> _addCourse(BuildContext context, WidgetRef ref) async {
    if (_blockedBySemester(context, ref)) return;
    final list = ref.read(allCoursesProvider).valueOrNull ?? const <Course>[];
    // 지금 학기 반으로, 12주는 빈 날짜로 미리 만들어 둬요(1주 날짜를 넣으면 나머지가 7일씩 채워져요).
    final course = Course(
      id: ref.read(adminCourseRepositoryProvider).newId(),
      name: '',
      semester: _semesterOr(ref, 0),
      order: _nextOrder(list),
      visible: false,
      weeks: List.filled(defaultWeekCount, const WeekInfo(date: '')),
      items: (ref.read(templatesProvider).valueOrNull?['etc'] ?? CourseTemplate.standard).classItems,
      guide: defaultGuide,
    );
    await openCourseEditor(context, course, isNew: true);
  }
}

/// 지금 학기 번호. 양육국 쪽이 아직 모르면 훈련생 쪽 값, 그것도 모르면 [fallback].
int _semesterOr(WidgetRef ref, int fallback) =>
    ref.read(staffSemesterProvider)?.semester ?? ref.read(semesterProvider).valueOrNull ?? fallback;

/// 새 반에 적을 학기를 모르면 안내하고 true (반 추가·복사를 막아요)
bool _blockedBySemester(BuildContext context, WidgetRef ref) {
  if (!ref.read(staffSemesterUnknownProvider)) return false;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('인터넷이 연결되면 할 수 있어요.')));
  return true;
}

/// 서버 확인을 잠깐만 기다리고, 인터넷이 없으면 '나중에 올라가요' 안내 (화면이 멈추지 않게)
Future<void> _queued(BuildContext context, Future<void> write) async {
  final confirmed = await CourseRepository.confirmedWithin(write);
  if (!confirmed && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('인터넷이 연결되면 올라가요.')));
  }
}

int _nextOrder(List<Course> list) => list.fold(0, (m, c) => c.order > m ? c.order : m) + 1;

Future<void> openCourseEditor(BuildContext context, Course course, {bool isNew = false}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => CourseEditorScreen(initial: course, isNew: isNew),
  ),
);

/// 반 하나에 할 수 있는 일 (메뉴 순서대로)
enum _CourseAction { edit, roster, leaders, copy, toggleVisible, delete }

class _CourseAdminList extends ConsumerWidget {
  const _CourseAdminList();

  String _label(_CourseAction a, Course c) => switch (a) {
    _CourseAction.edit => '편집',
    _CourseAction.roster => '출석부 보기',
    _CourseAction.leaders => '반장·총무 정하기',
    _CourseAction.copy => '다음 기수로 복사',
    _CourseAction.toggleVisible => c.visible ? '숨기기' : '보이기',
    _CourseAction.delete => '삭제',
  };

  Future<void> _run(BuildContext context, WidgetRef ref, _CourseAction a, Course c, List<Course> all) async {
    final repo = ref.read(adminCourseRepositoryProvider);
    try {
      switch (a) {
        case _CourseAction.edit:
          await openCourseEditor(context, c);
        case _CourseAction.roster:
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminRosterScreen(course: c)));
        case _CourseAction.leaders:
          await showLeadersSheet(context, c);
        case _CourseAction.copy:
          if (_blockedBySemester(context, ref)) return;
          // 항목·기록요령·일정 내용은 그대로, 기수 +1, 날짜만 비워서 다음 학기 반으로(숨김 상태).
          // 편집 > 일정표에서 1주 날짜를 넣으면 나머지 주가 7일씩 채워져요.
          // 다음 학기 = 지금 학기 + 1 (다음 학기 반을 또 복사해도 같은 학기로)
          final current = _semesterOr(ref, c.semester);
          final copy = nextSemesterCopy(c, id: repo.newId(), semester: current + 1);
          await openCourseEditor(context, copy, isNew: true);
        case _CourseAction.toggleVisible:
          await _queued(context, repo.setVisible(c.id, !c.visible));
        case _CourseAction.delete:
          if (await repo.hasRecords(c.id)) {
            if (context.mounted) {
              await showInfoDialog(
                context,
                title: '사람 기록이 있어서 삭제할 수 없어요',
                body: '메뉴에서 숨기기를 쓰면 사람들에게 안 보여요. 서버에 있는 기록은 2년 뒤에 지워져요.',
              );
            }
            return;
          }
          if (!context.mounted) return;
          final ok = await showConfirmDialog(
            context,
            title: '${c.name}을(를) 삭제할까요?',
            body: '반이 목록에서 사라지고 되돌릴 수 없어요.\n잠시 감추려면 숨기기를 쓰세요.',
            ok: '삭제',
          );
          if (ok && context.mounted) await _queued(context, repo.delete(c.id));
      }
    } on FirebaseException catch (e) {
      if (context.mounted) {
        await showInfoDialog(context, title: '저장하지 못했어요', body: '권한이나 인터넷 연결을 확인해 주세요.\n(${e.code})');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(allCoursesProvider);
    // 학기 번호를 서버에서 확인하기 전에는 학기 넘기기를 막아요(모르는 값으로 넘기면 학기가 거꾸로 갈 수 있어요)
    final known = ref.watch(staffSemesterProvider);
    // 모르는 동안 목록을 나누는 데만 훈련생 쪽 값을 써요. 그것도 모르면 나누지 않아요
    final semester = known?.semester ?? ref.watch(semesterProvider).valueOrNull;
    return courses.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EmptyState(icon: LucideIcons.cloudOff, title: '반 목록을 못 불러왔어요', message: '$e'),
      data: (list) {
        final next = [
          for (final c in list)
            if (semester != null && c.semester > semester) c,
        ];
        final now = [
          for (final c in list)
            if (semester == null || c.semester == semester) c,
        ];
        final past = [
          for (final c in list)
            if (semester != null && c.semester < semester) c,
        ];
        // 지금 학기 반 출석부를 미리 받아 둬요 (열 때 바로 보이게)
        if (known != null) ref.watch(adminPrefetchProvider([for (final c in now) c.id].join(',')));
        // 2년 지난 서버 사본 정리 (하루 한 번)
        ref.watch(adminStaleCleanupProvider([for (final c in list) c.id].join(',')));
        Widget card(Course c) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _AdminCourseCard(course: c, onAction: (a) => _run(context, ref, a, c, list), labelOf: _label),
        );
        Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        );
        return ListView(
          padding: AppLayout.listPadding(context, bottom: 96),
          children: [
            if (known != null)
              _SemesterCard(state: known, current: now, next: next, all: list)
            else
              const MutedText('학기 정보를 확인하는 중이에요. 인터넷 연결을 확인해 주세요.'),
            if (next.isNotEmpty) ...[header('다음 학기 (준비 중, 사람들에게 아직 안 보여요)'), for (final c in next) card(c)],
            if (semester != null) header('지금 학기') else const SizedBox(height: 16),
            if (now.isEmpty) const MutedText('지금 학기 반이 없어요. 아래 버튼으로 반을 추가해 주세요.') else for (final c in now) card(c),
            if (past.isNotEmpty) ...[header('지난 학기'), for (final c in past) card(c)],
          ],
        );
      },
    );
  }
}

/// 반 한 줄 (이름, 과정·기수, 요일, 주 수, 메뉴)
class _AdminCourseCard extends StatelessWidget {
  const _AdminCourseCard({required this.course, required this.onAction, required this.labelOf});

  final Course course;
  final ValueChanged<_CourseAction> onAction;
  final String Function(_CourseAction, Course) labelOf;

  @override
  Widget build(BuildContext context) {
    final c = course;
    return Opacity(
      opacity: c.visible ? 1 : 0.6,
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        onTap: () => openCourseEditor(context, c),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.name.isEmpty ? '(이름 없음)' : c.name,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (!c.visible) ...[const SizedBox(width: 6), const TinyBadge('숨김', tone: Tone.neutral)],
                    ],
                  ),
                  MutedText(
                    [
                      if (c.groupTitle.isNotEmpty) c.groupTitle,
                      c.scheduleLabel,
                      '${c.weeks.length}주',
                      '순서 ${c.order}',
                    ].join(', '),
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (c.chief.isNotEmpty || c.treasurer.isNotEmpty)
                    MutedText(
                      [
                        if (c.chief.isNotEmpty) '반장 ${c.chief}',
                        if (c.treasurer.isNotEmpty) '총무 ${c.treasurer}',
                      ].join(', '),
                      style: const TextStyle(fontSize: 13),
                    ),
                ],
              ),
            ),
            PopupMenuButton<_CourseAction>(
              tooltip: '더 보기',
              onSelected: onAction,
              itemBuilder: (_) => [
                for (final a in _CourseAction.values) PopupMenuItem(value: a, child: Text(labelOf(a, c))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 학기 넘기기: 다음 학기 반이 없으면 '다음 학기 준비하기', 있으면 '새 학기 시작하기'.
/// 훈련 중이면 '훈련 종료하기', 방학이면 '훈련 다시 열기'도.
class _SemesterCard extends ConsumerWidget {
  const _SemesterCard({required this.state, required this.current, required this.next, required this.all});

  final SemesterState state;
  final List<Course> current;
  final List<Course> next;
  final List<Course> all;

  int get semester => state.semester;

  Future<void> _prepare(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirmDialog(
      context,
      title: '다음 학기 반을 만들까요?',
      body:
          '지금 학기 반 ${current.length}개를 기수 +1로 복사해요. 일정 내용은 그대로 두고 날짜만 비워요.\n'
          '사람들에게는 새 학기를 시작할 때까지 안 보여요. 반마다 1주 날짜를 넣어 주세요.',
      ok: '만들기',
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => _queued(context, ref.read(adminCourseRepositoryProvider).prepareNextSemester(current, semester + 1)),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final undated = [
      for (final c in next)
        if (c.classDates.every((d) => d == null)) c.name,
    ];
    final ok = await showConfirmDialog(
      context,
      title: '새 학기를 시작할까요?',
      body:
          '다음 학기 반 ${next.length}개가 열리고 지금 반은 모두 숨겨져요.\n'
          '사람들은 앱을 열면 새 학기 반 고르기부터 하고, 하던 기록은 덜 끝났어도 설정 > 지난 출석부로 옮겨져요. 되돌릴 수 없어요.'
          '${undated.isEmpty ? '' : '\n\n아직 날짜가 없는 반: ${undated.join(', ')}'}',
      ok: '시작하기',
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => _queued(context, ref.read(adminCourseRepositoryProvider).startSemester(all, semester + 1)),
    );
  }

  Future<void> _end(BuildContext context, WidgetRef ref) async {
    final today = ref.read(todayProvider);
    final left = current.where((c) => c.classDates.nonNulls.any((d) => d.isAfter(today))).length;
    final ok = await showConfirmDialog(
      context,
      title: '훈련을 종료할까요?',
      caution: '모든 반(${current.length}개)이 한꺼번에 끝나요.',
      cautionMore: left == 0 ? null : '아직 훈련이 남은 반이 $left개 있어요.',
      body: '반장·총무 권한도 함께 끝나요.\n새 학기 전까지 다시 열 수 있어요.',
      ok: '종료하기',
    );
    if (ok && context.mounted) await _SemesterSwitch.of(context, ref).end(state);
  }

  Future<void> _reopen(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirmDialog(
      context,
      title: '훈련을 다시 열까요?',
      body: '모든 반이 다시 열려요.\n반장·총무 권한도 돌아와요.',
      ok: '다시 열기',
      keepWords: true,
    );
    if (ok && context.mounted) await _SemesterSwitch.of(context, ref).reopen();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vacation = state.onVacation;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(
            icon: LucideIcons.calendarSync,
            title: '학기 넘기기',
            tone: Tone.warm,
            trailing: vacation ? const TinyBadge('방학', tone: Tone.warm, ink: true) : const TinyBadge('훈련 중', ink: true),
          ),
          const SizedBox(height: 8),
          MutedText(
            next.isNotEmpty
                ? '다음 학기 반이 준비됐어요.'
                : vacation
                ? '다음 학기 반을 준비해 주세요.'
                : semester == 0
                ? '아직 학기를 넘긴 적이 없어요.'
                : '지금은 $semester번째 학기예요.',
            keepWords: true,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (next.isEmpty)
            OutlinedButton.icon(
              onPressed: current.isEmpty ? null : () => _prepare(context, ref),
              icon: const Icon(LucideIcons.copy),
              label: const KeepAllText('다음 학기 준비하기'),
            )
          else
            FilledButton.icon(
              onPressed: () => _start(context, ref),
              icon: const Icon(LucideIcons.play),
              label: const KeepAllText('새 학기 시작하기'),
            ),
          const SizedBox(height: 8),
          if (vacation)
            TextButton.icon(
              onPressed: () => _reopen(context, ref),
              icon: const Icon(LucideIcons.rotateCcw),
              label: const KeepAllText('훈련 다시 열기'),
            )
          else
            OutlinedButton.icon(
              onPressed: current.isEmpty ? null : () => _end(context, ref),
              icon: const Icon(LucideIcons.circleStop),
              label: const KeepAllText('훈련 종료하기'),
            ),
        ],
      ),
    );
  }
}

/// 훈련 종료와 다시 열기. 아래 알림의 '실행 취소'는 화면을 나간 뒤에도 눌리므로, 필요한 것을 미리 잡아 둬요.
class _SemesterSwitch {
  _SemesterSwitch.of(BuildContext context, WidgetRef ref)
    : _repo = ref.read(adminCourseRepositoryProvider),
      _messenger = ScaffoldMessenger.of(context),
      _navigator = Navigator.of(context);

  final CourseRepository _repo;
  final ScaffoldMessengerState _messenger;
  final NavigatorState _navigator;

  Future<void> end(SemesterState now) => _write(
    () => _repo.endSemester(now),
    failTitle: '종료하지 못했어요',
    done: (confirmed) =>
        actionSnackBar(_navigator.context, confirmed ? '훈련을 종료했어요.' : '연결되면 종료돼요.', label: '실행 취소', onPressed: reopen),
  );

  Future<void> reopen() => _write(
    _repo.reopenSemester,
    failTitle: '다시 열지 못했어요',
    done: (confirmed) => SnackBar(content: KeepAllText(confirmed ? '훈련을 다시 열었어요.' : '연결되면 다시 열려요.')),
  );

  Future<void> _write(
    Future<void> Function() write, {
    required String failTitle,
    required SnackBar Function(bool confirmed) done,
  }) async {
    try {
      final confirmed = await CourseRepository.confirmedWithin(write());
      if (!_messenger.mounted || !_navigator.mounted) return;
      _messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(done(confirmed));
    } on FirebaseException catch (e) {
      debugPrint('$failTitle: $e');
      if (_navigator.mounted) {
        await showInfoDialog(_navigator.context, title: failTitle, body: '양육국 로그인을 확인하고 다시 해 주세요.', keepWords: true);
      }
    }
  }
}

/// 권한·인터넷 오류를 안내로 바꿔요
Future<void> _guard(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } on FirebaseException catch (e) {
    if (context.mounted) {
      await showInfoDialog(context, title: '저장하지 못했어요', body: '권한이나 인터넷 연결을 확인해 주세요.\n(${e.code})');
    }
  }
}
