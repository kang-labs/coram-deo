import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../newcomer/logic/newcomer_providers.dart' show staffOfflineProvider;
import '../../newcomer/ui/staff_action.dart' show showDone;
import '../../week/logic/week_providers.dart';
import '../data/na_repository.dart';
import '../logic/na_providers.dart';

/// 해당 없는 항목 고르기 창. 처음에는 [sunday] 주간을 보여 줘요.
/// 저장했으면 바꾼 주간(여럿이면 늦은 쪽), 저장하지 않고 닫으면 null.
Future<NaWeek?> showNaSheet(BuildContext context, String sunday) => showAppSheet<NaWeek>(
  context,
  scrollable: true,
  // 끌어내리면 저장할지 묻지 않고 닫혀서, 손잡이를 창 안에서 직접 다뤄요
  ownHandle: true,
  builder: (_) => _NaSheet(sunday: sunday),
);

/// 닫기 전에 물었을 때의 답
enum _Leave { save, discard }

class _NaSheet extends ConsumerStatefulWidget {
  const _NaSheet({required this.sunday});

  final String sunday;

  @override
  ConsumerState<_NaSheet> createState() => _NaSheetState();
}

class _NaSheetState extends ConsumerState<_NaSheet> {
  late String _sunday = widget.sunday;

  /// 여기서 누른 칸들 (모든 주간). 서버 값과 같아지면 빠져요.
  final _want = <NaCell, bool>{};

  /// 마지막으로 받은 값. 보는 동안 연결이 끊겨도 고른 것이 사라지지 않게요.
  NaBoard? _board;

  bool _busy = false;
  bool _failed = false;

  /// 내용이 화면보다 길어 밀리는지 (저장 단추 위에 선)
  bool _scrolls = false;

  /// 이 창에서 보여 준 주간들
  final _seen = <String>{};

  /// 실패로 끝난 저장이 서버에 보내던 것들. 시간이 지나 실패로 보여도 뒤늦게 저장될 수 있어요.
  final _tries = <List<NaChange>>[];

  /// 사람이 바꾼 칸. 보는 사이 없어진 주간이나 칸은 빼요.
  Map<NaCell, bool> get _changes => {
    for (final w in _board!.weeks)
      for (final p in w.parts)
        if ((sunday: w.sunday, itemId: p.itemId, partId: p.partId) case final cell)
          if (_want[cell] case final on? when on != w.chosen.contains(cell)) cell: on,
  };

  /// 켜진 것으로 보이지만 안 켜진 반이 남은 칸. 저장할 때 함께 켜요. 못 본 주간은 건드리지 않아요.
  Map<NaCell, bool> get _rest => {
    for (final w in _board!.weeks)
      if (_seen.contains(w.sunday))
        for (final cell in w.partial)
          if (_want[cell] ?? true) cell: true,
  };

  /// 실패로 보였지만 저장된 것들
  List<NaChange> get _landed {
    final na = {for (final c in _board!.courses) c.id: c.na};
    return _tried((t) => na[t.cid]?.contains(t.cell) == t.on);
  }

  /// 보내던 것 중 [test]에 맞는 것과 [done]. 같은 반의 같은 칸은 하나만.
  List<NaChange> _tried(bool Function(NaChange) test, [List<NaChange> done = const []]) =>
      {for (final t in _tries.expand((l) => l).where(test).followedBy(done)) (t.cid, t.cell): t}.values.toList();

  void _toggle(NaCell cell, bool on) => setState(() => _want[cell] = !on);

  Future<void> _save() async {
    if (_busy) return;
    final changes = _changes;
    final all = {..._rest, ...changes};
    if (all.isEmpty) return _close();
    // 창을 연 채로 여러 번 저장해도 보낸 것을 저마다 기억해요
    final at = _tries.length;
    _tries.add(const []);
    setState(() => _busy = true);
    final List<NaChange> done;
    try {
      done = await ref
          .read(naRepositoryProvider)
          .save([for (final c in _board!.courses) c.id], all, onTry: (sent) => _tries[at] = sent);
    } catch (e) {
      debugPrint('해당 없는 항목 저장 실패: $e');
      // 고른 것은 그대로 둬요
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    // 앞서 실패로 보인 저장이 이미 되어 있었으면 그것도 되돌릴 수 있게
    _finish(_tried((t) => (_want[t.cell] ?? true) == t.on, done), changes.keys);
  }

  /// 저장된 것으로 닫고 알려요. [undo]는 실행 취소로 되돌릴 것, [changed]는 사람이 바꾼 칸.
  void _finish(List<NaChange> undo, Iterable<NaCell> changed) {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(naRepositoryProvider);
    // 바꾼 주간 중 늦은 쪽. 남은 반만 채웠으면 보던 주간.
    final sunday = changed.isEmpty
        ? _sunday
        : changed.map((c) => c.sunday).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    // 저장하는 사이 그 주간이 없어졌으면 옮겨 가지 않아요
    navigator.pop(_board!.weeks.where((w) => w.sunday == sunday).firstOrNull);
    showDone(navigator.context, messenger, '모든 반에 저장했어요', undo: undo.isEmpty ? null : () => repo.undo(undo));
  }

  /// 더 저장할 것 없이 닫기. 실패로 보였지만 저장된 것이 있으면 알려요.
  void _close() {
    final landed = _landed;
    if (landed.isEmpty) return Navigator.of(context).pop();
    _finish(landed, landed.map((t) => t.cell).where(_want.containsKey));
  }

  Future<void> _askLeave() async {
    if (_busy) return;
    // 실패로 보였던 저장이 그사이 됐으면 물을 것이 없어요
    if (_changes.isEmpty) return _close();
    final answer = await showDialog<_Leave>(
      context: context,
      builder: (context) => AlertDialog(
        title: const KeepAllText('저장할까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, _Leave.discard), child: const Text('저장 안 함')),
          FilledButton(
            style: dialogButton,
            onPressed: () => Navigator.pop(context, _Leave.save),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    // 바깥을 눌러 닫으면 계속 골라요
    if (answer == _Leave.save) await _save();
    if (answer == _Leave.discard) _close();
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    final scrolls = n.metrics.maxScrollExtent > 0;
    if (scrolls != _scrolls) setState(() => _scrolls = scrolls);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final board = _board = ref.watch(naBoardProvider).valueOrNull ?? _board;
    final offline = ref.watch(staffOfflineProvider).valueOrNull ?? false;
    final open = board?.open(ref.watch(todayProvider)) ?? const <NaWeek>[];
    // 보는 사이 반 일정이 바뀌어 그 주간이 없어졌으면 가장 늦은 주간
    var at = open.indexWhere((w) => w.sunday == _sunday);
    if (at < 0) at = open.length - 1;
    final week = at < 0 ? null : open[at];
    if (week != null) _seen.add(week.sunday);
    final off = offline || _busy;
    final changed = board != null && _changes.isNotEmpty;
    final landed = board != null && !changed && _landed.isNotEmpty;
    final save = off || week == null ? null : _save;

    return PopScope(
      canPop: !_busy && !changed && !landed,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _askLeave();
      },
      child: ConstrainedBox(
        // 위로 뒤 화면이 조금 보이게
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Handle(),
            if (week != null) ...[
              _WeekRow(
                week: week,
                onBefore: at > 0 ? () => setState(() => _sunday = open[at - 1].sunday) : null,
                onAfter: at < open.length - 1 ? () => setState(() => _sunday = open[at + 1].sunday) : null,
              ),
              Flexible(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onMetrics,
                  child: SingleChildScrollView(
                    key: ValueKey(week.sunday),
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (offline)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: _Banner(icon: LucideIcons.wifiOff, text: '인터넷이 연결되면 할 수 있어요'),
                          ),
                        _Tiles(
                          offline: offline,
                          tiles: [
                            for (final p in week.parts)
                              if ((sunday: week.sunday, itemId: p.itemId, partId: p.partId) case final cell)
                                if (_want[cell] ?? week.chosen.contains(cell) case final on)
                                  (title: p.title, on: on, onTap: off ? null : () => _toggle(cell, on)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: _scrolls ? context.palette.line : Colors.transparent)),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, _scrolls ? 12 : 0, 20, 16),
                child: _failed && !landed
                    ? FitPair.trailing(
                        gap: 8,
                        stackedFill: true,
                        trailing: FilledButton(onPressed: save, child: const Text('다시 저장')),
                        child: const _Banner(icon: LucideIcons.triangleAlert, text: '저장하지 못했어요', bad: true),
                      )
                    : FilledButton(onPressed: save, child: const KeepAllText('모든 반에 저장')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 손잡이와 닫기. 아래로 끌면 닫기와 같아요(바꾼 것이 있으면 물어요).
class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragEnd: (d) {
      if ((d.primaryVelocity ?? 0) > 0) Navigator.maybePop(context);
    },
    child: SizedBox(
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(color: context.palette.hint, borderRadius: BorderRadius.circular(4)),
          ),
          Positioned(
            right: 20,
            top: -2,
            child: IconButton(
              tooltip: '닫기',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(LucideIcons.x),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 지난 주, 'N주차 해당 없는 항목 11/8 주간', 다음 주
class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.week, required this.onBefore, required this.onAfter});

  final NaWeek week;
  final VoidCallback? onBefore;
  final VoidCallback? onAfter;

  @override
  Widget build(BuildContext context) {
    const title = TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.3);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Row(
        children: [
          IconButton(tooltip: '지난 주', onPressed: onBefore, icon: const Icon(LucideIcons.chevronLeft, size: 32)),
          Expanded(
            // 좁으면 날짜부터, 더 좁으면 주차도 따로 한 줄
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: MediaQuery.textScalerOf(context).scale(5),
              children: [
                KeepAllText('${week.number}주차', style: title),
                const KeepAllText('해당 없는 항목', textAlign: TextAlign.center, style: title),
                MutedText(
                  '${md(tryParseYmd(week.sunday)!)} 주간',
                  keepWords: true,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          IconButton(tooltip: '다음 주', onPressed: onAfter, icon: const Icon(LucideIcons.chevronRight, size: 32)),
        ],
      ),
    );
  }
}

typedef _TileData = ({String title, bool on, VoidCallback? onTap});

/// 칸들을 두 줄로. 가장 긴 낱말이 안 들어가면 한 줄로.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.tiles, required this.offline});

  final List<_TileData> tiles;
  final bool offline;

  static const _gap = 8.0;

  /// 칸 안에 글이 들어가는지: 글을 가장 긴 낱말 폭까지 좁혀 봐요
  bool _fits(BuildContext context, double room) {
    final painter = TextPainter(textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context));
    final style = DefaultTextStyle.of(context).style.merge(_Tile.titleStyle);
    final words = {for (final t in tiles) ...t.title.split(' ')};
    final fits = words.every((w) {
      painter
        ..text = TextSpan(text: w, style: style)
        ..layout();
      return painter.width.ceilToDouble() <= room;
    });
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final half = (box.maxWidth - _gap) / 2;
      final columns = _fits(context, half - _Tile.inset * 2) ? 2 : 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          for (var i = 0; i < tiles.length; i += columns)
            // 같은 줄은 높이도 같게
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _gap,
                children: [
                  for (var k = i; k < i + columns; k++)
                    Expanded(child: k < tiles.length ? _Tile(tiles[k], offline: offline) : const SizedBox.shrink()),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.data, {required this.offline});

  final _TileData data;
  final bool offline;

  static const titleStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.35);

  /// 테두리와 안쪽 여백
  static const inset = 5.5;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (:title, :on, :onTap) = data;
    final (back, line, ink, sub) = switch ((on, offline)) {
      (true, false) => (p.primary, p.primary, p.onPrimary, p.primarySoft),
      (true, true) => (p.inkSoft, p.inkSoft, p.surface, p.surface),
      (false, false) => (p.surface, p.line, p.ink, p.ink),
      (false, true) => (p.surfaceMuted, p.line, p.inkSoft, p.inkSoft),
    };
    final name = KeepAllText(
      title,
      textAlign: TextAlign.center,
      style: titleStyle.copyWith(color: ink),
    );
    final chosen = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        name,
        NaLabel(color: sub, fontSize: 12, gap: 6),
      ],
    );
    final radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: on,
      label: on ? '$title 해당 없음' : title,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: back,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: line, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.all(inset),
              // 고르기 전에도 '해당 없음' 자리까지 높이를 잡아서, 눌러도 줄이 움직이지 않아요
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (!on) Visibility.maintain(visible: false, child: chosen),
                  on ? chosen : name,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 한 줄 알림 상자 (인터넷 없음, 저장 실패)
class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.bad = false});

  final IconData icon;
  final String text;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg) = (bad ? Tone.danger : Tone.neutral).colors(p);
    return Semantics(
      liveRegion: true,
      child: Container(
        constraints: BoxConstraints(minHeight: bad ? 52 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Expanded(
              // 글이 한 줄에 안 들어가면 단추가 아랫줄로 가게 띄어쓰기에서도 안 끊어요
              child: KeepAllText(
                bad ? text.replaceAll(' ', nbsp) : text,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: bad ? fg : p.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
