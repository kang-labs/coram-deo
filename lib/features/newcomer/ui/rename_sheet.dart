import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/phone_code.dart';
import '../../roster/data/name_letters.dart';
import '../../roster/data/roster_repository.dart';
import '../../roster/data/staff_name.dart';
import '../../roster/logic/roster_providers.dart';
import 'letter_dialog.dart' show plainName;
import 'letter_grid.dart';
import 'staff_action.dart';

/// 이름을 바꾸고, 되면 창을 닫고 '실행 취소'가 있는 알림을 보여요. 했으면 true.
Future<bool> renameAndTell(
  BuildContext context,
  WidgetRef ref,
  Course course,
  List<Member> docs,
  Map<Member, String> names, {
  required String done,
  List<String> confirm = const [],
}) async {
  final repo = ref.read(adminRosterRepositoryProvider);
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  late ({List<Member> docs, Map<Member, String> names}) back;
  final ok = await tryInSheet(context, () async {
    back = await repo.rename(course.id, docs, names, confirm: confirm);
  });
  if (!ok) return false;
  refreshPeople(container, course.id);
  if (!navigator.mounted) return true;
  if (context.mounted) navigator.pop();
  showDone(
    navigator.context,
    messenger,
    done,
    undo: () async {
      await repo.rename(course.id, back.docs, back.names, unconfirm: confirm);
      refreshPeople(container, course.id);
    },
  );
  return true;
}

/// 창 안의 빨간 까닭 한 줄
class ProblemText extends StatelessWidget {
  const ProblemText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: KeepAllText(
      text,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.palette.danger),
    ),
  );
}

/// 반 문서를 읽는 동안과 못 읽었을 때
class DocsPending extends StatelessWidget {
  const DocsPending({super.key, required this.async, required this.onRetry});

  final AsyncValue<Object?> async;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: async.hasError
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              const MutedText('불러오지 못했어요. 인터넷 연결을 확인해 주세요.', keepWords: true, textAlign: TextAlign.center),
              OutlinedButton(onPressed: onRetry, child: const Text('다시 시도')),
            ],
          )
        : const Center(child: CircularProgressIndicator()),
  );
}

/// 사람 창의 '이름 바꾸기'. 같은 이름이 있으면 글자를 고르고(남이 쓰는 글자는 서로 바꾸기), 직접 쓸 수도 있어요.
class RenamePage extends ConsumerStatefulWidget {
  const RenamePage({super.key, required this.course, required this.member});

  final Course course;
  final Member member;

  @override
  ConsumerState<RenamePage> createState() => _RenamePageState();
}

class _RenamePageState extends ConsumerState<RenamePage> {
  late final _name = TextEditingController(text: widget.member.name);
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _rename(List<Member> docs, Map<Member, String> names, String done) async {
    final problem = RenameProblem.of(widget.course, docs, {for (final e in names.entries) e.key.uid: e.value});
    if (problem != null) {
      setState(() => _problem = problem.message);
      return;
    }
    setState(() => _busy = true);
    final ok = await renameAndTell(context, ref, widget.course, docs, names, done: done);
    if (mounted && !ok) setState(() => _busy = false);
  }

  Future<void> _swap(List<Member> docs, Member me, Member other) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => _SwapDialog(me: me, other: other),
    );
    if (ok != true || !mounted) return;
    await _rename(docs, {me: other.name, other: me.name}, '두 사람 이름을 바꿨어요.');
  }

  void _set(String name) => setState(() {
    _name.text = name;
    _problem = null;
  });

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(freshDocsProvider(widget.course.id));
    final docs = async.valueOrNull;
    final me = docs?.where((d) => d.uid == widget.member.uid).firstOrNull;
    return SheetBody(
      header: const [SheetTitle('이름 바꾸기')],
      children: docs == null
          ? [DocsPending(async: async, onRetry: () => ref.invalidate(freshDocsProvider(widget.course.id)))]
          : me == null
          ? const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: MutedText('이 반에 이제 없는 사람이에요.', keepWords: true, textAlign: TextAlign.center),
              ),
            ]
          : _form(docs, me),
    );
  }

  List<Widget> _form(List<Member> docs, Member me) {
    final mine = splitLetter(me.name);
    final twins = [
      for (final d in docs)
        if (d.uid != me.uid && splitLetter(d.name).base == mine.base) d,
    ];
    final typed = _name.text.trim();
    final base = plainName(me.name);
    final byLetter = {for (final t in twins) splitLetter(t.name).letter: t};
    LetterCell cell(String l) {
      final other = byLetter[l];
      final current = mine.letter == l;
      return (
        name: '$base$l',
        note: current
            ? '지금'
            : other != null
            ? '폰 코드 ${phoneCode(other.uid)}'
            : null,
        selected: normalizeName(typed) == normalizeName('$base$l'),
        onTap: _busy
            ? null
            : other != null && !current
            ? () => _swap(docs, me, other)
            : () => _set('$base$l'),
      );
    }

    return [
      if (twins.isNotEmpty) ...[
        LetterGrid(
          cells: [
            for (final l in letterChoices({...byLetter.keys, mine.letter})) cell(l),
          ],
        ),
        const SizedBox(height: 16),
      ],
      MutedText(
        twins.isEmpty ? '이름' : '직접 쓰기',
        keepWords: true,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _name,
        maxLength: StaffName.maxLength,
        decoration: const InputDecoration(counterText: ''),
        onChanged: (_) => setState(() => _problem = null),
      ),
      const SizedBox(height: 14),
      // 정말 같은 사람인지 앱은 몰라서(동명이인일 수 있어요) 고른 폰만 바꿔요
      if (widget.member.older.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: MutedText(
            '같은 이름의 예전 기록 ${widget.member.older.length}개는 그대로예요.',
            keepWords: true,
            style: const TextStyle(fontSize: 13),
          ),
        ),
      if (_problem != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ProblemText(_problem!)),
      FilledButton(
        onPressed: _busy || typed.isEmpty
            ? null
            : typed == me.name
            ? SheetPages.of(context).back
            : () => _rename(docs, {me: typed}, '이름을 바꿨어요.'),
        child: const Text('저장'),
      ),
    ];
  }
}

/// 두 사람 이름을 서로 바꾸기 전에 묻기
class _SwapDialog extends StatelessWidget {
  const _SwapDialog({required this.me, required this.other});

  final Member me;
  final Member other;

  @override
  Widget build(BuildContext context) {
    Widget line(Member who, Member to) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeepAllText(
          '${who.name} → ${to.name}',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: context.palette.ink),
        ),
        MutedText('폰 코드 ${phoneCode(who.uid)}', keepWords: true, style: const TextStyle(fontSize: 13)),
      ],
    );
    return AlertDialog(
      scrollable: true,
      title: const KeepAllText('두 사람 이름을\n서로 바꿀까요?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [line(me, other), line(other, me)],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('바꾸기')),
      ],
    );
  }
}
