import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/phone_code.dart';
import '../../roster/data/name_letters.dart';
import '../../roster/data/roster_repository.dart';
import '../../roster/data/staff_name.dart';
import '../../roster/logic/roster_providers.dart';
import '../../roster/ui/link_records.dart';
import '../logic/newcomer_providers.dart';
import '../logic/roll_providers.dart';
import 'newcomer_sheet.dart' show confirmExpel, expelWork;
import 'person_row.dart';
import 'rename_sheet.dart';
import 'staff_action.dart';

/// 이미 확인된 두 사람의 이름이 같을 때 (사용자 관리의 '같은 사람인가요?'). 마지막에 올린 폰이 새 폰이에요.
Future<void> showSameNameSheet(BuildContext context, Course course, Member member) => showAppSheet(
  context,
  scrollable: true,
  builder: (_) => SheetPages(
    first: SameNamePage(course: course, member: member, others: member.older, alone: true),
  ),
);

/// 이름이 같은 폰들을 나란히 보고 같은 사람인지 다른 사람인지 정하기
class SameNamePage extends ConsumerStatefulWidget {
  const SameNamePage({
    super.key,
    required this.course,
    required this.member,
    required this.others,
    this.newcomer,
    this.alone = false,
  });

  SameNamePage.newcomer(Newcomer n, {Key? key})
    : this(key: key, course: n.course, member: n.member, others: n.same, newcomer: n);

  final Course course;

  /// 새 폰
  final Member member;
  final List<Member> others;

  /// 확인 전인 사람이면 (내보낼 수 있어요)
  final Newcomer? newcomer;
  final bool alone;

  @override
  ConsumerState<SameNamePage> createState() => _SameNamePageState();
}

class _SameNamePageState extends ConsumerState<SameNamePage> {
  bool _busy = false;

  Course get _c => widget.course;

  /// 다른 사람이라고 하면 함께 확인될 폰들. 확인된 사람이 없으면 나란히 본 새 폰 모두예요.
  late final _confirm = _unconfirmed(ref, [...widget.others, widget.member]);

  /// 서버 일을 하고, 되면 창을 닫고 알려요
  Future<void> _run(Future<void> Function() work, void Function(NavigatorState, ScaffoldMessengerState) done) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final ok = await tryInSheet(context, () async {
      try {
        await work();
      } on ScreenOutdated {
        // 다시 열었을 때 옛 사람들이 또 보이지 않게
        refreshPeople(container, _c.id);
        rethrow;
      }
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    navigator.pop();
    done(navigator, messenger);
  }

  /// 다른 사람: 본인들이 앱에서 A, B…를 골라요
  Future<void> _different() async {
    final repo = ref.read(adminRosterRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final people = [...widget.others, widget.member];
    if (RenameProblem.losesRole(_c, RosterRepository.toAsk(people))) {
      await showInfoDialog(context, body: RenameProblem.leader.message, keepWords: true);
      return;
    }
    late AskedLetters ask;
    await _run(
      () async {
        ask = await repo.askLetters(_c.id, {for (final m in people) m.uid}, confirm: _confirm);
        refreshPeople(container, _c.id);
      },
      (navigator, messenger) => showDone(
        navigator.context,
        messenger,
        ask.asked.isEmpty ? '이미 본인이 골랐어요.' : '앱을 열면 본인에게 이름을 물어봐요.',
        undo: () async {
          await repo.unaskLetters(_c.id, ask, unconfirm: _confirm);
          refreshPeople(container, _c.id);
        },
      ),
    );
  }

  /// 같은 사람: 예전 폰의 기록을 새 폰으로
  Future<void> _same(Member from) async {
    final repo = ref.read(adminRosterRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final ok = await showConfirmDialog(
      context,
      title: '기록을 새 폰으로 옮겨요',
      body: linkWarning('본인인지 먼저 확인해 주세요.', lostRoles(_c, [from])),
      ok: '옮기기',
      keepWords: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await repo.giveBack(_c.id, widget.member, [from]);
      refreshPeople(container, _c.id);
    }, (navigator, messenger) => showLinked(messenger, navigator, done: '기록을 새 폰으로 옮겼어요.', course: _c, from: [from]));
  }

  void _pickSame() => widget.others.length == 1
      ? _same(widget.others.single)
      : SheetPages.of(context).push(_WhichPhone(others: widget.others, onPick: _same));

  Future<void> _expel(Newcomer n) async {
    if (!await confirmExpel(context, n) || !mounted) return;
    final (:work, :undo) = expelWork(ref, n);
    await _run(
      work,
      (navigator, messenger) =>
          showDone(navigator.context, messenger, '${personName(n.member.name)}을 내보냈어요.', undo: undo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(staffOfflineProvider).valueOrNull ?? false;
    final off = _busy || offline;
    final cards = [
      for (final m in widget.others) _PhoneCard(course: _c, member: m),
      _PhoneCard(course: _c, member: widget.member, isNew: true),
    ];
    final quiet = TextButton.styleFrom(
      foregroundColor: context.palette.inkSoft,
      minimumSize: const Size.fromHeight(48),
    );
    return SheetBody(
      header: [
        SheetTitle(
          '이름이 같아요',
          leading: widget.alone ? const IconBubble(icon: LucideIcons.users, tone: Tone.warm, size: 36) : null,
        ),
      ],
      children: [
        for (var i = 0; i < cards.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: i + 1 < cards.length ? FitPair.equal(first: cards[i], second: cards[i + 1]) : cards[i],
          ),
        _Choice(icon: LucideIcons.users, title: '다른 사람이에요', sub: '본인이 A, B를 골라요', onTap: off ? null : _different),
        const SizedBox(height: 10),
        _Choice(icon: LucideIcons.arrowLeftRight, title: '같은 사람이에요', sub: '폰을 바꿨어요', onTap: off ? null : _pickSame),
        const SizedBox(height: 4),
        if (offline)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: MutedText('인터넷이 연결되면 할 수 있어요.', keepWords: true, textAlign: TextAlign.center),
          ),
        TextButton(
          style: quiet,
          onPressed: off
              ? null
              : () => SheetPages.of(context).push(
                  SplitNamesPage(
                    course: _c,
                    uids: [for (final m in widget.others) m.uid, widget.member.uid],
                    confirm: _confirm,
                  ),
                ),
          child: const KeepAllText('이름을 직접 정하기'),
        ),
        if (widget.newcomer case final n?)
          TextButton(style: quiet, onPressed: off ? null : () => _expel(n), child: const KeepAllText('새로 온 폰 내보내기')),
      ],
    );
  }
}

List<String> _unconfirmed(WidgetRef ref, List<Member> people) {
  final roll = ref.read(rollProvider).valueOrNull;
  return [
    if (roll != null)
      for (final m in people)
        if (!roll.contains(m.uid)) m.uid,
  ];
}

/// 폰 하나: 폰 코드, 반, 기록한 주 수, 마지막으로 올린 날
class _PhoneCard extends StatelessWidget {
  const _PhoneCard({required this.course, required this.member, this.isNew = false});

  final Course course;
  final Member member;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final at = member.updatedAt;
    Widget line(String s, {bool muted = false}) =>
        KeepAllText(s, style: TextStyle(fontSize: 14, height: 1.45, color: muted ? p.inkSoft : p.ink));
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeepAllText(
              isNew ? '새로 온 폰' : '기존',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isNew ? p.warm : p.primary),
            ),
            KeepAllText(
              member.name,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink),
            ),
            KeepAllText(
              '폰 코드 ${phoneCode(member.uid)}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink),
            ),
            const SizedBox(height: 6),
            line(course.name),
            line(member.record.isEmpty ? '기록 없음' : '기록 ${member.record.weekCount}주'),
            line(at == null ? '올린 날 모름' : '${at.month}/${at.day}에 올림', muted: true),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.title, required this.sub, required this.onTap});

  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.5 : 1,
    child: SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          IconBubble(icon: icon, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeepAllText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                MutedText(sub, keepWords: true, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, color: context.palette.hint),
        ],
      ),
    ),
  );
}

/// 이름이 같은 예전 폰이 여럿일 때 어느 폰의 기록인지 고르기
class _WhichPhone extends StatelessWidget {
  const _WhichPhone({required this.others, required this.onPick});

  final List<Member> others;
  final void Function(Member) onPick;

  @override
  Widget build(BuildContext context) => SheetBody(
    header: const [SheetTitle('어느 폰을 쓰던 분인가요?')],
    children: [
      PersonCard(
        rows: [
          for (final m in others)
            PersonRow(
              name: m.name,
              code: phoneCode(m.uid),
              sub: m.record.isEmpty ? '기록 없음' : '기록 ${m.record.weekCount}주',
              action: OutlinedButton(
                style: smallButton,
                onPressed: () {
                  SheetPages.of(context).back();
                  onPick(m);
                },
                child: const Text('이 폰'),
              ),
            ),
        ],
      ),
    ],
  );
}

/// 양육국이 두 사람 이름을 직접 나누기 (옛 앱이거나 본인이 못 고를 때)
class SplitNamesPage extends ConsumerStatefulWidget {
  const SplitNamesPage({super.key, required this.course, required this.uids, required this.confirm});

  final Course course;

  /// 마지막이 새 폰
  final List<String> uids;

  /// 함께 확인할 폰
  final List<String> confirm;

  @override
  ConsumerState<SplitNamesPage> createState() => _SplitNamesPageState();
}

class _SplitNamesPageState extends ConsumerState<SplitNamesPage> {
  /// 사람마다 이름 칸. 처음에는 안 쓰는 글자를 차례로 넣어 둬요.
  Map<String, TextEditingController>? _names;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _names?.values ?? const <TextEditingController>[]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, TextEditingController> _fill(List<Member> docs) {
    final people = [for (final u in widget.uids) ...docs.where((d) => d.uid == u)];
    final ask = {for (final m in RosterRepository.toAsk(people)) m.uid};
    final used = {
      for (final d in docs)
        if (!ask.contains(d.uid) &&
            people.isNotEmpty &&
            splitLetter(d.name).base == splitLetter(people.first.name).base)
          splitLetter(d.name).letter,
    };
    final out = <String, TextEditingController>{};
    for (final m in people) {
      var name = m.name;
      if (ask.contains(m.uid)) {
        final l = freeLetter(used);
        used.add(l);
        name = '${plainName(m.name)}$l';
      }
      out[m.uid] = TextEditingController(text: name);
    }
    return out;
  }

  Future<void> _save(List<Member> docs) async {
    final names = {for (final e in _names!.entries) e.key: e.value.text.trim()};
    final problem = RenameProblem.of(widget.course, docs, names);
    if (problem != null) {
      setState(() => _problem = problem.message);
      return;
    }
    setState(() => _busy = true);
    final done = await renameAndTell(
      context,
      ref,
      widget.course,
      docs,
      {
        for (final d in docs)
          if (names[d.uid] case final String n) d: n,
      },
      done: '이름을 나눴어요.',
      confirm: widget.confirm,
    );
    if (mounted && !done) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(freshDocsProvider(widget.course.id));
    final docs = async.valueOrNull;
    if (docs != null) _names ??= _fill(docs);
    return SheetBody(
      header: const [SheetTitle('이름을 나눠요')],
      children: docs == null
          ? [DocsPending(async: async, onRetry: () => ref.invalidate(freshDocsProvider(widget.course.id)))]
          : [
              for (final (i, e) in _names!.entries.indexed) ...[
                MutedText(
                  '${i == _names!.length - 1 ? '새로 온 폰' : '기존'} (폰 코드 ${phoneCode(e.key)})',
                  keepWords: true,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: e.value,
                  maxLength: StaffName.maxLength,
                  decoration: const InputDecoration(counterText: ''),
                  onChanged: (_) => setState(() => _problem = null),
                ),
                const SizedBox(height: 14),
              ],
              if (_problem != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ProblemText(_problem!)),
              FilledButton(onPressed: _busy ? null : () => _save(docs), child: const Text('저장')),
            ],
    );
  }
}
