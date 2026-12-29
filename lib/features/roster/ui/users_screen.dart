import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/local_storage.dart';
import '../../../core/models/course.dart';
import '../../course/logic/course_providers.dart';
import '../../course/ui/course_picker_screen.dart' show CourseGroupHeader, groupCourses;
import '../../newcomer/logic/newcomer_providers.dart';
import '../../newcomer/ui/out_people.dart';
import '../../newcomer/ui/same_name_sheet.dart';
import '../../staff/logic/class_book.dart';
import '../data/roster_repository.dart';
import '../logic/roster_providers.dart';
import 'link_records.dart';
import 'member_sheet.dart';

/// 사용자 관리 보기 방식. 고른 방식은 폰에 기억해요.
enum UsersView {
  byName('이름순', LucideIcons.arrowDownAZ),
  byCourse('반별', LucideIcons.users);

  const UsersView(this.label, this.icon);

  final String label;
  final IconData icon;

  static const _key = 'usersView';

  static UsersView fromName(String? name) => values.firstWhere((v) => v.name == name, orElse: () => byName);
}

/// 관리자 '사용자 관리': 모든 반 사람을 이름순(옆에 반 이름) 또는 반별로. 이름으로 찾고,
/// 누르면 데이터 가져와 주기·반 옮기기·출석부에서 지우기 창이 떠요.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  String _query = '';
  late UsersView _view = UsersView.fromName(ref.read(sharedPreferencesProvider).getString(UsersView._key));

  void _setView(UsersView v) {
    setState(() => _view = v);
    ref.read(sharedPreferencesProvider).setString(UsersView._key, v.name);
  }

  /// 반별: '25기 양육훈련' 같은 묶음 머리글 → 반 이름(사람 수) → 그 반 사람들(이름순)
  List<Widget> _byCourse(List<UserEntry> shown, List<UserEntry> all) {
    final byCourse = <String, List<UserEntry>>{};
    final courses = <String, Course>{};
    for (final u in shown) {
      byCourse.putIfAbsent(u.course.id, () => []).add(u);
      courses[u.course.id] = u.course;
    }
    return [
      for (final (title, group) in groupCourses(courses.values.toList())) ...[
        if (title.isNotEmpty) CourseGroupHeader(title, padding: const EdgeInsets.only(top: 20)),
        for (final c in group) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: KeepAllText(
              '${c.name.isEmpty ? '(이름 없는 반)' : c.name} ${byCourse[c.id]!.length}명',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          for (final u in byCourse[c.id]!) _UserTile(entry: u, all: all, showCourse: false),
        ],
      ],
    ];
  }

  Future<void> _refresh() => ref.refresh(adminUsersProvider.future);

  @override
  Widget build(BuildContext context) {
    final users = ref.watch(adminUsersProvider);
    final semester = ref.watch(semesterProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('사용자 관리')),
      body: users.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: LucideIcons.cloudOff,
          title: '사용자 목록을 못 불러왔어요',
          message: '인터넷 연결을 확인해 주세요.\n($e)',
          keepWords: true,
          action: OutlinedButton(onPressed: _refresh, child: const Text('다시 불러오기')),
        ),
        data: (all) {
          final shown = [
            for (final u in all)
              if (nameMatches(u.member.name, _query)) u,
          ];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: AppLayout.listPadding(context),
              children: [
                TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.search), hintText: '이름으로 찾기'),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 10),
                SegmentedButton<UsersView>(
                  segments: [
                    for (final v in UsersView.values) ButtonSegment(value: v, label: Text(v.label), icon: Icon(v.icon)),
                  ],
                  selected: {_view},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => _setView(s.first),
                ),
                const SizedBox(height: 8),
                // 새 폰 이어 주기: 지금 학기에 같은 이름이 둘인 사람
                if (_query.isEmpty)
                  for (final u in all)
                    if (u.member.older.isNotEmpty && u.course.semester == semester)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _SamePersonCard(entry: u),
                      ),
                MutedText(
                  '${all.length}명, 앱에서 반을 고른 사람이 보여요. 아래로 당기면 새로 불러와요.',
                  keepWords: true,
                  style: const TextStyle(fontSize: 13),
                ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: MutedText(
                      all.isEmpty ? '아직 사용자가 없어요.' : '찾는 이름이 없어요.',
                      keepWords: true,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (_view == UsersView.byName)
                  for (final u in shown) _UserTile(entry: u, all: all)
                else
                  ..._byCourse(shown, all),
                const _OutPeopleRow(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 맨 아래 조용한 '내보낸 사람 N명'. 아무도 없으면 안 보여요.
class _OutPeopleRow extends ConsumerWidget {
  const _OutPeopleRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(outPeopleProvider).valueOrNull?.length ?? 0;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextButton(
        style: TextButton.styleFrom(foregroundColor: context.palette.inkSoft, minimumSize: const Size.fromHeight(48)),
        onPressed: () => showOutPeopleSheet(context),
        child: KeepAllText('내보낸 사람 $count명'),
      ),
    );
  }
}

/// 같은 반에 같은 이름이 둘일 때: 한 번 눌러 예전 기록을 새 폰에 이어 줘요.
/// 이름만으로는 다른 사람일 수 있어서 저절로 잇지 않아요.
class _SamePersonCard extends ConsumerWidget {
  const _SamePersonCard({required this.entry});

  final UserEntry entry;

  static String _day(DateTime? d) => d == null ? '모르는 날' : monthDay(d);

  Future<void> _same(BuildContext context, WidgetRef ref) async {
    final (:course, :member, phoneCid: _) = entry;
    final container = ProviderScope.containerOf(context);
    final ok = await showConfirmDialog(
      context,
      title: '${personName(member.name)} 기록을 이을까요?',
      body: linkWarning('본인인지 먼저 확인해 주세요.', lostRoles(course, member.older)),
      ok: '같은 사람',
      keepWords: true,
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(adminRosterRepositoryProvider).giveBack(course.id, member, member.older);
      showLinked(messenger, navigator, done: '기록을 이었어요.', course: course, from: member.older);
    } on ScreenOutdated {
      messenger.showLatest(const SnackBar(content: KeepAllText(ScreenOutdated.message)));
    } catch (e) {
      // 서버에서 먼저 읽어야 해서 인터넷 없이는 못 해요
      debugPrint('기록 잇기 실패: $e');
      messenger.showLatest(const SnackBar(content: Text('잇지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.')));
    }
    container.invalidate(adminUsersProvider);
    container.invalidate(classDataProvider(course.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:course, :member, phoneCid: _) = entry;
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(child: MutedText(label)),
          // 글자를 크게 쓰면 두 줄로
          Expanded(
            flex: 3,
            child: KeepAllText(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KeepAllText('같은 사람인가요?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          MutedText(
            '${course.name}에 "${member.name}" 이름이 ${member.older.length + 1}개예요',
            keepWords: true,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 4),
          line('예전 폰', '${_day(member.older.first.updatedAt)}까지 기록'),
          line('새 폰', '${_day(member.updatedAt)}에 올림'),
          const SizedBox(height: 12),
          FitPair.equal(
            gap: 8,
            first: FilledButton(onPressed: () => _same(context, ref), child: const KeepAllText('같은 사람')),
            second: OutlinedButton(
              onPressed: () => showSameNameSheet(context, course, member),
              child: const KeepAllText('다른 사람'),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.entry, required this.all, this.showCourse = true});

  final UserEntry entry;
  final List<UserEntry> all;

  /// 반별 보기에서는 반 이름이 머리글에 있어서 빼요
  final bool showCourse;

  @override
  Widget build(BuildContext context) {
    final (:course, :member, :phoneCid) = entry;
    final older = member.older.length;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      // 이름 옆에 반 이름 배지, 안 들어가면 아랫줄에
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(member.name, overflow: TextOverflow.ellipsis),
          if (showCourse) TinyBadge(course.name.isEmpty ? '(이름 없는 반)' : course.name, tone: Tone.neutral),
        ],
      ),
      subtitle: KeepAllText(
        '${member.device == null ? '' : '${member.device!.label}, '}'
        '${memberDocLine(member)}${older == 0 ? '' : ', 같은 이름 예전 $older'}',
      ),
      trailing: const Icon(LucideIcons.chevronRight),
      onTap: () => showMemberSheet(context, course, member, [
        for (final u in all)
          if (u.course.id == course.id) u.member,
      ], phoneCid: phoneCid),
    );
  }
}
