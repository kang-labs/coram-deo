import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/phone_code.dart';
import '../../roster/logic/roster_providers.dart';
import '../../staff/logic/staff_providers.dart';
import '../logic/newcomer_providers.dart';
import '../logic/roll_providers.dart';
import 'out_people.dart';
import 'person_row.dart';
import 'same_name_sheet.dart';
import 'staff_action.dart';

/// 양육국 탭 맨 위 '새로 들어온 사람 N명'. 기다리는 사람이 없으면 아무것도 없어요.
class NewcomerCard extends ConsumerWidget {
  const NewcomerCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(newcomerCountProvider);
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onTap: () => showNewcomerSheet(context),
        child: Row(
          children: [
            _icon,
            const SizedBox(width: 12),
            Expanded(
              child: KeepAllText(
                '새로 들어온 사람 $count명',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Icon(LucideIcons.chevronRight, color: context.palette.hint),
          ],
        ),
      ),
    );
  }
}

const _icon = IconBubble(icon: LucideIcons.userPlus, tone: Tone.warm, size: 36);

/// 새로 들어온 사람을 확인하거나 내보내는 창 (모든 반을 한곳에서)
Future<void> showNewcomerSheet(BuildContext context) =>
    showAppSheet(context, scrollable: true, builder: (_) => const SheetPages(first: _NewcomerList()));

/// 이 창에서 방금 처리한 사람
typedef _Done = ({Newcomer who, String text, Future<void> Function() undo});

class _NewcomerList extends ConsumerStatefulWidget {
  const _NewcomerList();

  @override
  ConsumerState<_NewcomerList> createState() => _NewcomerListState();
}

class _NewcomerListState extends ConsumerState<_NewcomerList> {
  /// 처음 본 순서. 처리해도 줄이 움직이지 않아 다른 사람을 잘못 누르지 않아요.
  final _order = <String>[];
  final _done = <String, _Done>{};

  /// 서버에 보내는 중인 사람. 폰에서는 목록이 먼저 바뀌어서, 끝날 때까지 줄을 그대로 두려고 사람도 담아요.
  final _busy = <String, Newcomer>{};

  /// 처리한 뒤 목록에서 빠진 사람. 다시 나타나면(되돌리기 등) 새로 들어온 사람으로 다시 보여요.
  final _left = <String>{};

  void _onList(List<Newcomer>? list) {
    if (list == null) return;
    final now = {for (final n in list) _key(n)};
    final again = [
      for (final k in _done.keys)
        if (now.contains(k) && _left.contains(k)) k,
    ];
    _left
      ..addAll(_done.keys.where((k) => !now.contains(k)))
      ..removeAll(again);
    if (again.isNotEmpty) setState(() => again.forEach(_done.remove));
  }

  static String _key(Newcomer n) => '${n.course.id}/${n.member.uid}';

  /// [people]에게 [work]를 하고, 남은 사람이 있으면 그 줄에서, 없으면 창을 닫고 알려요.
  Future<void> _run(
    List<Newcomer> people, {
    required Future<void> Function() work,
    required Future<void> Function() undo,
    required String row,
    required String text,
    bool close = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final keys = {for (final n in people) _key(n)};
    setState(() => _busy.addAll({for (final n in people) _key(n): n}));
    final ok = await tryInSheet(context, work);
    if (!mounted) return;
    setState(() {
      keys.forEach(_busy.remove);
      if (ok) {
        for (final n in people) {
          _done[_key(n)] = (who: n, text: row, undo: undo);
        }
      }
    });
    if (!ok) return;
    // 보내는 사이에 이미 목록에서 빠졌으면 여기서 알아 둬요
    _onList(ref.read(newcomersProvider).valueOrNull);
    final left = [
      for (final n in ref.read(newcomersProvider).valueOrNull ?? const <Newcomer>[])
        if (!_done.containsKey(_key(n))) n,
    ];
    if (close || left.isEmpty) {
      navigator.pop();
      showDone(navigator.context, messenger, text, undo: undo);
    }
  }

  void _confirm(List<Newcomer> people, {bool all = false}) {
    final roll = ref.read(rollRepositoryProvider);
    final uids = {for (final n in people) n.member.uid};
    _run(
      people,
      work: () => roll.confirm(uids),
      undo: () => roll.unconfirm(uids),
      row: '확인했어요',
      text: people.length == 1 ? '${personName(people.single.member.name)}을 확인했어요.' : '${people.length}명을 확인했어요.',
      close: all,
    );
  }

  Future<void> _expel(Newcomer n) async {
    if (!await confirmExpel(context, n) || !mounted) return;
    final (:work, :undo) = expelWork(ref, n);
    await _run([n], work: work, undo: undo, row: '내보냈어요', text: '${personName(n.member.name)}을 내보냈어요.');
  }

  Future<void> _undo(String key) async {
    final d = _done[key]!;
    setState(() => _busy[key] = d.who);
    final ok = await tryInSheet(context, d.undo);
    if (!mounted) return;
    setState(() {
      _busy.remove(key);
      if (ok) _done.remove(key);
    });
  }

  Widget _row(String key, Newcomer n, bool offline) {
    final done = _done[key];
    final off = offline || _busy.containsKey(key);
    final Widget action;
    if (done != null) {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MutedText(done.text, keepWords: true, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          TextButton(style: smallButton, onPressed: off ? null : () => _undo(key), child: const Text('실행 취소')),
        ],
      );
    } else if (n.same.isNotEmpty) {
      action = OutlinedButton(
        style: smallButton,
        onPressed: off ? null : () => SheetPages.of(context).push(SameNamePage.newcomer(n)),
        child: const Text('누군지 보기'),
      );
    } else {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          OutlinedButton(style: smallButton, onPressed: off ? null : () => _expel(n), child: const Text('내보내기')),
          FilledButton(style: smallButton, onPressed: off ? null : () => _confirm([n]), child: const Text('확인')),
        ],
      );
    }
    return PersonRow(
      key: ValueKey(key),
      name: n.member.name,
      code: n.same.isEmpty ? null : phoneCode(n.member.uid),
      sub: n.course.name,
      action: action,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(newcomersProvider, (_, v) => _onList(v.valueOrNull));
    final async = ref.watch(newcomersProvider);
    final offline = ref.watch(staffOfflineProvider).valueOrNull ?? false;
    final out = ref.watch(outPeopleProvider).valueOrNull?.length ?? 0;
    final list = async.valueOrNull;
    final waiting = {
      for (final n in list ?? const <Newcomer>[])
        if (!_done.containsKey(_key(n))) _key(n): n,
    };
    // 같은 이름이 있는 사람 먼저
    for (final same in [true, false]) {
      for (final e in waiting.entries) {
        if (e.value.same.isNotEmpty == same && !_order.contains(e.key)) _order.add(e.key);
      }
    }
    final rows = [
      for (final k in _order)
        if (waiting[k] ?? _busy[k] ?? _done[k]?.who case final n?) _row(k, n, offline),
    ];
    final easy = [
      for (final n in waiting.values)
        if (n.same.isEmpty) n,
    ];
    final title = list == null || waiting.isEmpty ? '새로 들어온 사람' : '새로 들어온 사람 ${waiting.length}명';
    final content = <Widget>[
      if (list == null && async.hasError)
        _Failed(onRetry: () => refreshNewcomers(ref))
      else if (list == null)
        const _Loading()
      else if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: MutedText('기다리는 사람이 없어요.', keepWords: true, textAlign: TextAlign.center),
        )
      else
        PersonCard(rows: rows),
    ];
    final footer = <Widget>[
      if (easy.isNotEmpty)
        OutlinedButton(
          onPressed: offline || _busy.isNotEmpty ? null : () => _confirm(easy, all: true),
          child: KeepAllText(easy.length == waiting.length ? '모두 확인' : '모두 확인 (${easy.length}명)'),
        ),
      if (out > 0)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.palette.inkSoft, minimumSize: const Size.fromHeight(48)),
          onPressed: () => SheetPages.of(context).push(const OutPeoplePage()),
          child: KeepAllText('내보낸 사람 $out명'),
        ),
    ];
    return SheetBody(
      header: [
        SheetTitle(title, leading: _icon),
        if (offline) const _Offline(),
      ],
      footer: footer,
      children: content,
    );
  }
}

/// 내보내기 전에 묻기
Future<bool> confirmExpel(BuildContext context, Newcomer n) => showConfirmDialog(
  context,
  title: '${personName(n.member.name)}을 내보낼까요?',
  body: '이 폰은 어느 반에도 기록을 올릴 수 없어요.\n반을 잘못 골랐으면 확인한 뒤 옮겨 주세요.',
  ok: '내보내기',
  keepWords: true,
);

/// 내보내기와 되돌리기. 창을 닫은 뒤에도 되돌릴 수 있게 필요한 것을 먼저 읽어 둬요.
({Future<void> Function() work, Future<void> Function() undo}) expelWork(WidgetRef ref, Newcomer n) {
  final repo = ref.read(adminRosterRepositoryProvider);
  final by = ref.read(managerNameProvider);
  final container = ProviderScope.containerOf(ref.context, listen: false);
  return (
    work: () async {
      await repo.expel(n.course.id, n.member, by);
      refreshPeople(container, n.course.id);
    },
    undo: () async {
      await repo.readmit(n.member.uid);
      refreshPeople(container, n.course.id);
    },
  );
}

class _Offline extends StatelessWidget {
  const _Offline();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: p.surfaceMuted, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Icon(LucideIcons.wifiOff, size: 18, color: p.inkSoft),
            const SizedBox(width: 8),
            Expanded(
              child: KeepAllText(
                '인터넷이 연결되면 할 수 있어요.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 불러오는 동안 줄 두 개 자리
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: p.surfaceMuted, borderRadius: BorderRadius.circular(h / 2)),
    );
    return Semantics(
      label: '새로 들어온 사람을 불러오는 중',
      child: PersonCard(
        rows: [
          for (final w in const [96.0, 72.0])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [bar(w, 14), bar(64, 14)],
                  ),
                  const Spacer(),
                  bar(120, 40),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: IconBubble(icon: LucideIcons.triangleAlert, tone: Tone.neutral, size: 56),
        ),
        const SizedBox(height: 16),
        const KeepAllText(
          '명단을 불러오지 못했어요',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const MutedText('잠시 뒤 다시 해 주세요.', keepWords: true, textAlign: TextAlign.center),
        const SizedBox(height: 20),
        OutlinedButton(onPressed: onRetry, child: const Text('다시 시도')),
      ],
    ),
  );
}
