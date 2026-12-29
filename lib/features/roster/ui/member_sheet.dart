import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/sheets.dart';
import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../../core/phone_code.dart';
import '../../course/logic/course_providers.dart';
import '../../course/ui/course_picker_screen.dart' show CourseGroupHeader, groupCourses;
import '../../newcomer/ui/rename_sheet.dart';
import '../../staff/logic/class_book.dart';
import '../data/name_letters.dart';
import '../data/roster_repository.dart';
import '../logic/roster_providers.dart';
import 'link_records.dart';

/// 관리자 '사용자 관리'에서 사람을 누르면 올라오는 창: 반·마지막으로 올린 날,
/// '이름 바꾸기', '데이터 가져와 주기'(앱을 다시 깐 사람에게 예전 기록을 넣어 줘요), '반 옮기기', '출석부에서 지우기'(잘못 들어온 사람).
/// [courseMembers]는 그 반 출석부 전체예요(가져올 기록 후보). [phoneCid]는 그 폰이 아직 있는 반(옮기기 상자가 있을 때).
/// 부르는 쪽이 모르면([phoneKnown] 아님) '반 옮기기'를 할 때 서버에서 찾아요.
Future<void> showMemberSheet(
  BuildContext context,
  Course course,
  Member m,
  List<Member> courseMembers, {
  String? phoneCid,
  bool phoneKnown = true,
}) => showAppSheet(
  context,
  scrollable: true,
  builder: (_) => SheetPages(
    first: _MemberSheet(
      course: course,
      member: m,
      courseMembers: courseMembers,
      phoneCid: phoneCid,
      phoneKnown: phoneKnown,
    ),
  ),
);

/// 서버가 거절한 이유별 안내 (권한 거부는 인터넷 문제가 아니라 서버 규칙·관리자 로그인 문제예요)
String _failMessage(String code) => switch (code) {
  'permission-denied' => '서버가 허락하지 않았어요. 서버 규칙을 올렸는지, 관리자로 로그인했는지 확인해 주세요.',
  'unavailable' => '서버에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.',
  _ => '하지 못했어요. 잠시 뒤 다시 해 주세요. ($code)',
};

String _day(DateTime? d) => d == null ? '모름' : '${d.year}.${pad2(d.month)}.${pad2(d.day)}';

/// 문서 하나 설명: 마지막으로 올린 날 · 기록 있는 주 수 (사용자 목록·후보 목록이 같이 써요)
String memberDocLine(Member d) =>
    '마지막으로 올린 날 ${_day(d.updatedAt)}, ${d.record.isEmpty ? '기록 없음' : '${d.record.weekCount}주 기록'}';

/// 지금 반을 옮기는 중인 폰들. 창이 먼저 닫혀서, 다시 열어 또 옮기지 않게 해요.
final _movingProvider = Provider<Set<String>>((ref) => {});

class _MemberSheet extends ConsumerWidget {
  const _MemberSheet({
    required this.course,
    required this.member,
    required this.courseMembers,
    required this.phoneCid,
    required this.phoneKnown,
  });

  final Course course;
  final Member member;
  final List<Member> courseMembers;
  final String? phoneCid;
  final bool phoneKnown;

  /// 창을 닫고 서버 일을 한 뒤 알림. 끝나면 사용자 목록·출석부를 다시 읽어요.
  /// 오래 걸릴 수 있으면 [doing]을 끝날 때까지 보여 줘요. 알림에 단추가 필요하면 [done] 대신 [onDone]으로 직접 띄워요.
  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() work,
    String done, {
    void Function(ScaffoldMessengerState, NavigatorState)? onDone,
    String? doing,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final navigator = Navigator.of(context)..pop();
    if (doing != null) {
      messenger.showLatest(SnackBar(content: KeepAllText(doing), duration: const Duration(minutes: 5)));
    }
    try {
      try {
        await work();
      } finally {
        if (doing != null) messenger.hideCurrentSnackBar();
      }
      onDone == null ? messenger.showLatest(SnackBar(content: Text(done))) : onDone(messenger, navigator);
    } on ScreenOutdated {
      messenger.showLatest(const SnackBar(content: KeepAllText(ScreenOutdated.message)));
    } on FirebaseException catch (e) {
      messenger.showLatest(SnackBar(content: Text(_failMessage(e.code))));
    } catch (e) {
      messenger.showLatest(SnackBar(content: Text('하지 못했어요. 인터넷 연결을 확인해 주세요. ($e)')));
    }
    container.invalidate(adminUsersProvider);
    // 반 옮기기는 두 반이 바뀌어요
    container.invalidate(classDataProvider);
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final from = await showAppSheet<Member>(
      context,
      scrollable: true,
      builder: (_) => _ImportPicker(target: member, candidates: importCandidates(courseMembers, member)),
    );
    if (from == null || !context.mounted) return;
    final sameName = normalizeName(from.name) == normalizeName(member.name);
    final ok = await showConfirmDialog(
      context,
      title: sameName
          ? '${personName(from.name)} 기록을 가져와 줄까요?'
          : '${personName(from.name)}$nbsp기록을\n${personName(member.name)}에게$nbsp줄까요?',
      body: linkWarning(sameName ? '본인인지 먼저 확인해 주세요.' : '이름이 달라요, 꼭 확인해 주세요.', lostRoles(course, [from])),
      keepWords: true,
      ok: '가져와 주기',
    );
    if (!ok || !context.mounted) return;
    final repo = ref.read(adminRosterRepositoryProvider);
    const done = '기록을 가져와 줬어요.';
    await _run(
      context,
      ref,
      () => repo.giveBack(course.id, member, [from]),
      done,
      onDone: (messenger, navigator) => showLinked(messenger, navigator, done: done, course: course, from: [from]),
    );
  }

  static const _movingText = '반을 옮기는 중이에요.';

  Future<void> _move(BuildContext context, WidgetRef ref) async {
    final moving = ref.read(_movingProvider);
    if (moving.contains(member.uid)) {
      await showInfoDialog(context, body: _movingText);
      return;
    }
    final to = await showAppSheet<Course>(
      context,
      scrollable: true,
      builder: (_) => _CoursePicker(name: member.name, exclude: course.id),
    );
    if (to == null || !context.mounted) return;
    final older = member.older.length;
    final ok = await showConfirmDialog(
      context,
      title: '${member.name} 님 반을 옮길까요?',
      body:
          '${course.fullTitle} → ${to.fullTitle}\n'
          '지금 바로 새 반 출석부로 옮겨지고(같은 체크 항목 기록만), 지금 반의 반장·총무 인정은 풀려요.\n'
          '그 사람 폰은 다음에 앱을 열면 새 반으로 바뀌고, 예전 반 기록은 그 폰의 지난 출석부에 남아요.'
          '${older == 0 ? '' : '\n같은 이름 예전 기록 $older개도 같이 옮겨요.'}',
      ok: '옮기기',
    );
    if (!ok || !context.mounted) return;
    final repo = ref.read(adminRosterRepositoryProvider);
    await _run(
      context,
      ref,
      () async {
        moving.add(member.uid);
        try {
          final phone = phoneKnown
              ? phoneCid
              : await repo.fetchPhoneCourse(member.uid).timeout(const Duration(seconds: 15));
          await repo.moveMember(course, member, to, phoneCid: phone);
        } finally {
          moving.remove(member.uid);
        }
      },
      '${member.name} 님을 ${to.name}(으)로 옮겼어요.',
      doing: _movingText,
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final older = member.older.length;
    final ok = await showConfirmDialog(
      context,
      title: '${member.name} 님을 출석부에서 지울까요?',
      body:
          '${course.fullTitle} 출석부에서 빠지고, 반장·총무로 인정돼 있었다면 그것도 풀려요.\n'
          '그 사람 폰에는 다음에 앱을 열 때 반 고르기 화면이 떠요.\n'
          '그 사람 폰의 체크 기록은 지워지지 않아요.'
          '${older == 0 ? '' : '\n같은 이름의 예전 기록 $older개는 남아요.'}',
      ok: '지우기',
    );
    if (!ok || !context.mounted) return;
    final repo = ref.read(adminRosterRepositoryProvider);
    await _run(context, ref, () => repo.removeMember(course.id, member), '${member.name} 님을 출석부에서 지웠어요.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = importCandidates(courseMembers, member);
    final canImport = c.sameName.isNotEmpty || c.others.isNotEmpty;
    final phone = phoneCid;
    final twin = member.older.isNotEmpty || splitLetter(member.name).letter.isNotEmpty || member.ask != null;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(member.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            // 이름이 같거나 A, B로 나뉜 사람은 누구 폰인지 헷갈려서 폰 코드도
            if (twin)
              Semantics(
                label: '폰 코드 ${phoneCode(member.uid)}',
                excludeSemantics: true,
                child: MutedText(
                  phoneCode(member.uid),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        MutedText(course.fullTitle, keepWords: true, style: const TextStyle(fontSize: 13)),
        MutedText(memberDocLine(member), keepWords: true, style: const TextStyle(fontSize: 13)),
        if (c.sameName.isNotEmpty)
          MutedText(
            '같은 이름 예전 기록 ${c.sameName.length}개 (앱을 다시 깔았거나 동명이인이면 생겨요)',
            keepWords: true,
            style: const TextStyle(fontSize: 13),
          ),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => SheetPages.of(context).push(RenamePage(course: course, member: member)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Icon(LucideIcons.pencil, size: 18, color: context.palette.inkSoft),
                const SizedBox(width: 8),
                const Expanded(
                  child: MutedText(
                    '이름 바꾸기',
                    keepWords: true,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(LucideIcons.chevronRight, color: context.palette.hint),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: canImport ? () => _import(context, ref) : null,
          icon: const Icon(LucideIcons.rotateCcw),
          label: KeepAllText(canImport ? '데이터 가져와 주기' : '가져올 기록이 없어요'),
        ),
        const SizedBox(height: 4),
        const MutedText(
          '앱을 다시 깔아 기록이 비었을 때, 같은 반의 예전 기록을 이 사람 폰에 넣어 줘요.',
          keepWords: true,
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _move(context, ref),
          icon: const Icon(LucideIcons.arrowLeftRight),
          label: const KeepAllText('반 옮기기'),
        ),
        if (phone != null && phone != course.id) ...[
          const SizedBox(height: 4),
          MutedText(
            '그 사람 폰은 아직 ${courseTitleOf(ref, phone)}에 있어요. 다음에 앱을 열면 이 반으로 바뀌어요.',
            keepWords: true,
            style: const TextStyle(fontSize: 13),
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _remove(context, ref),
          icon: const Icon(LucideIcons.userMinus),
          label: const KeepAllText('출석부에서 지우기'),
        ),
      ],
    );
  }
}

/// 가져올 기록 고르기: 같은 이름 기록을 먼저 보여 주고, 이름으로 찾아 고를 수도 있어요. 고른 문서를 돌려줘요.
class _ImportPicker extends StatefulWidget {
  const _ImportPicker({required this.target, required this.candidates});

  final Member target;
  final ({List<Member> sameName, List<Member> others}) candidates;

  @override
  State<_ImportPicker> createState() => _ImportPickerState();
}

class _ImportPickerState extends State<_ImportPicker> {
  String _query = '';

  Widget _tile(Member d) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(d.name),
    subtitle: Text(memberDocLine(d)),
    trailing: const Icon(LucideIcons.chevronRight),
    onTap: () => Navigator.of(context).pop(d),
  );

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 2),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  @override
  Widget build(BuildContext context) {
    final same = [
      for (final d in widget.candidates.sameName)
        if (nameMatches(d.name, _query)) d,
    ];
    final others = [
      for (final d in widget.candidates.others)
        if (nameMatches(d.name, _query)) d,
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Text('${widget.target.name} 님에게 가져올 기록', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const MutedText('같은 반 기록만 가져올 수 있어요.', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.search), hintText: '이름으로 찾기'),
          onChanged: (v) => setState(() => _query = v),
        ),
        if (same.isNotEmpty) ...[_header('같은 이름 기록'), for (final d in same) _tile(d)],
        if (others.isNotEmpty) ...[_header('다른 이름 기록'), for (final d in others) _tile(d)],
        if (same.isEmpty && others.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: MutedText('찾는 이름이 없어요.', textAlign: TextAlign.center),
          ),
      ],
    );
  }
}

/// 반 id → 보이는 이름 (모르는 반이면 '다른 반')
String courseTitleOf(WidgetRef ref, String id) {
  for (final c in ref.watch(allCoursesProvider).valueOrNull ?? const <Course>[]) {
    if (c.id == id) return c.fullTitle;
  }
  return '다른 반';
}

/// 옮길 반 고르기: 사람들이 고를 수 있는 반(지금 학기·보이기 켠 반) 중 지금 반을 뺀 것. 고른 반을 돌려줘요.
class _CoursePicker extends ConsumerWidget {
  const _CoursePicker({required this.name, required this.exclude});

  final String name;
  final String exclude;

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: MutedText(text, textAlign: TextAlign.center),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(visibleCoursesProvider);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Text('$name 님을 옮길 반', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const MutedText('지금 학기에 보이는 반만 고를 수 있어요.', style: TextStyle(fontSize: 13)),
        ...courses.when(
          loading: () => const [
            Padding(
              padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (e, _) => [_note('반 목록을 못 불러왔어요. 인터넷 연결을 확인해 주세요.')],
          data: (list) {
            final groups = groupCourses([
              for (final c in list)
                if (c.id != exclude) c,
            ]);
            if (groups.isEmpty) return [_note('옮길 수 있는 다른 반이 없어요.')];
            return [
              for (final (title, group) in groups) ...[
                if (title.isNotEmpty) CourseGroupHeader(title, padding: const EdgeInsets.only(top: 20, bottom: 0)),
                for (final c in group)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      c.name.isEmpty ? '(이름 없는 반)' : c.name,
                      style: TextStyle(color: context.palette.ink, fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(LucideIcons.chevronRight),
                    onTap: () => Navigator.of(context).pop(c),
                  ),
              ],
            ];
          },
        ),
      ],
    );
  }
}
