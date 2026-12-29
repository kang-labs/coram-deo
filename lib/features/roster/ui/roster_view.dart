import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/layout.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_items.dart';
import '../../export/data/share_excel.dart';
import '../../record/logic/part_display.dart';
import '../../score/data/score_repository.dart';
import '../../score/logic/score_math.dart';
import '../../score/ui/score_dialog.dart';
import '../../staff/logic/class_book.dart';
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../../table/ui/record_grid.dart';
import '../../table/ui/table_image_export.dart';
import '../../week/logic/week_math.dart';
import '../../week/logic/week_providers.dart';
import '../../week/ui/week_range_text.dart';
import '../data/roster_repository.dart';
import 'fix_sheet.dart';
import 'member_sheet.dart';
import 'remind_card.dart';

/// 넓은 화면(가로·폴드 펼침) 기준. 체크표와 같게.
const double _wideWidth = 600;

/// 반 출석부: 주차를 고르면 반 사람들 × 항목 표.
/// 반장·총무(내 기록 > 우리 반)는 보기만 하고, 안 적은 사람에게 등록 알림을 보낼 수 있어요. 점수는 안 보여요.
/// [manage]면(양육국·관리자) 칸과 총점을 눌러 고치고, 검토·그림 저장·엑셀 공유도 해요.
/// 이름을 누르면 사람 창(이름 바꾸기, 기록 가져와 주기, 반 옮기기, 지우기)이 떠요.
class RosterView extends ConsumerStatefulWidget {
  const RosterView({
    super.key,
    required this.course,
    required this.members,
    this.manage = false,
    this.scores = const AsyncLoading(),
    this.week,
  });

  final Course course;
  final AsyncValue<List<Member>> members;
  final bool manage;

  /// 점수 자료. 못 받았으면 출석부만 보여요.
  final AsyncValue<ClassScores> scores;

  /// 처음 보여 줄 주차(1부터). 없으면 오늘 주.
  final int? week;

  @override
  ConsumerState<RosterView> createState() => _RosterViewState();
}

class _RosterViewState extends ConsumerState<RosterView> {
  /// 고른 주차 순번(0부터). 처음엔 오늘 주.
  late int _week =
      (widget.week != null
              ? widget.week! - 1
              : currentWeekIndex(widget.course.classDates, ref.read(todayProvider)) ?? 0)
          .clamp(0, widget.course.weeks.isEmpty ? 0 : widget.course.weeks.length - 1);

  Course get _c => widget.course;

  /// 이름 옆에 붙는 점수 열 (표를 그대로 쓰려고 항목 모양으로)
  static const _totalId = '#total', _sumId = '#sum';

  static ItemDef _scoreColumn(String id, String label) => ItemDef(
    id: id,
    label: label,
    parts: [PartDef(id: 'main', label: '', type: PartType.score)],
  );

  /// 그 주 총점 단추 (누르면 바꾸기)
  Widget _totalCell(ClassBook book, Member m, GridMetrics metrics) {
    final p = context.palette;
    final today = ref.read(todayProvider);
    final changed = book.change(m, _week + 1) != null;
    final label = scoreLabel(book.total(m, _week + 1, today));
    return Semantics(
      button: true,
      label: '${m.name} 총점 $label${changed ? ', 바꾼 점수' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showScoreDialog(context, book, m, _week + 1, today),
        // 줄이 낮은 가로 화면에서는 칸에 맞게 줄여요
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 36),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border.all(color: p.primary, width: 1.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: metrics.dailyFont - 1, fontWeight: FontWeight.w800),
                ),
              ),
              if (changed) Text('조정', style: TextStyle(fontSize: 10, height: 1.2, color: p.inkSoft)),
            ],
          ),
        ),
      ),
    );
  }

  /// 양육국 표의 칸: 누르면 고치기
  Widget _editable(Member m, ItemDef item, PartDef part, Widget child) {
    return Semantics(
      button: true,
      label: '${m.name} ${partTitle(item, part)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showFixSheet(context, course: _c, member: m, week: _week + 1, item: item, part: part),
        child: SizedBox.expand(child: Center(child: child)),
      ),
    );
  }

  /// 양육국이 고친 칸은 모서리에 연필 (해당 없는 칸은 점만)
  Widget _marked(Member m, ItemDef item, PartDef part, Widget child) =>
      m.fixes.at(_week + 1, item.id, part.id) == null || _c.isNa(_week + 1, item.id, part.id)
      ? child
      : Stack(
          alignment: Alignment.center,
          children: [
            Center(child: child),
            Positioned(
              top: 3,
              right: 3,
              child: Icon(LucideIcons.pencil, size: 11, color: context.palette.primary, semanticLabel: '양육국이 고친 칸'),
            ),
          ],
        );

  /// [book]이 있으면 점수 열이 붙어요. [editable]이면 칸을 눌러 고쳐요 (그림으로 저장할 때는 둘 다 빼요).
  RecordGrid _grid(
    List<Member> unsorted, {
    required GridLayoutMode mode,
    GridDensity density = GridDensity.regular,
    bool editable = false,
    ClassBook? book,
  }) {
    final rows = rosterOrder(unsorted, _c);
    final members = [for (final r in rows) r.member];
    final today = ref.read(todayProvider);
    final started = weekCountsZero(_c.weeks[_week], today);
    return RecordGrid(
      items: [
        // 폰 세로 화면에서도 밀지 않고 보이게 이름 바로 옆에
        if (book != null) ...[_scoreColumn(_totalId, '총점'), _scoreColumn(_sumId, '누적')],
        ..._c.items,
      ],
      headerLabel: '이름',
      firstColumnWidth: 84,
      mode: mode,
      density: density,
      rows: [
        for (final r in rows)
          RecordGridRow(
            title: r.member.name,
            subtitle: [
              ?r.role,
              // 같은 이름은 최근 것만 보여서, 숨은 사람이 있을 수 있다고 알려요
              if (editable && r.member.older.isNotEmpty) '같은 이름 ${r.member.older.length + 1}명',
            ].join('\n'),
            onTap: editable ? () => _openMember(r.member, members) : null,
          ),
      ],
      cellBuilder: (i, item, part, metrics) {
        final m = members[i];
        if (item.id == _totalId) return _totalCell(book!, m, metrics);
        if (item.id == _sumId) {
          return Text(
            scoreLabel(book!.sum(m, today)),
            style: TextStyle(fontSize: metrics.dailyFont - 1, fontWeight: FontWeight.w700),
          );
        }
        final entry = m.shownIn(_c).entry(_week + 1, item.id, part.id);
        final cell = _marked(
          m,
          item,
          part,
          RecordCellView(
            // 고치는 표에서는 칸을 누르면 고치기 창이 떠서 사유도 거기서 봐요
            entry: editable ? (value: entry.value, note: null) : entry,
            type: part.type,
            noteTitle: '${m.name} 사유',
            metrics: metrics,
            started: started,
          ),
        );
        return editable ? _editable(m, item, part, cell) : cell;
      },
    );
  }

  bool _memberOpen = false;

  /// 양육국: 이름을 누르면 사람 창 (이름 바꾸기, 반 옮기기 등). 빠르게 두 번 눌러도 하나만 떠요.
  Future<void> _openMember(Member m, List<Member> members) async {
    if (_memberOpen) return;
    _memberOpen = true;
    await showMemberSheet(context, _c, m, members, phoneKnown: false);
    _memberOpen = false;
  }

  Future<void> _save(List<Member> members) {
    final now = DateTime.now();
    final date = _c.weeks[_week].classDate;
    return exportGridImage(
      context,
      baseName: 'coram_deo_${_c.id}_${_week + 1}w_${now.year}${pad2(now.month)}${pad2(now.day)}',
      lines: [
        ExportLine(_c.fullTitle),
        ExportLine(
          '${_week + 1}주차${date == null ? '' : ' · ${md(weekRange(date).start)} ~ ${md(weekRange(date).end)}'}',
          ExportLineStyle.big,
        ),
        ExportLine('${members.length}명 · 저장일: ${now.year}.${pad2(now.month)}.${pad2(now.day)}', ExportLineStyle.small),
      ],
      grid: _grid(members, mode: GridLayoutMode.full),
    );
  }

  /// 양육국: 그 주 점수 검토
  Widget _review(ClassBook book) {
    final today = ref.read(todayProvider);
    final week = _week + 1;
    final phase = WeekPhase.of(_c.weeks[_week], today);
    final totals = book.totals(week, today);
    final review = book.scores.reviews[week];
    final state = ReviewState.of(review, totals);
    final missing = book.members.fold(0, (a, m) => a + book.week(m, week, today).missing);
    Future<void> save(Review? r) => saveWithNotice(
      context,
      ref.read(scoreRepositoryProvider).saveReview(_c.id, week, r),
      r == null ? '검토를 취소했어요.' : '$week주차 검토를 마쳤어요.',
    );
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$week주차 ${state.label}', style: const TextStyle(fontWeight: FontWeight.w800)),
                if (review != null) MutedText('검토한 사람: ${review.by}', style: const TextStyle(fontSize: 13)),
                if (phase == WeekPhase.none)
                  const MutedText('휴강이거나 아직 시작 전이라 점수를 빼지 않아요', style: TextStyle(fontSize: 13))
                else if (missing > 0)
                  MutedText(
                    phase == WeekPhase.ended ? '안 적은 칸 $missing개는 안 한 것으로 빼요' : '안 적은 칸이 $missing개 있어요. 훈련날이 지나면 빼요',
                    style: const TextStyle(fontSize: 13),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (state == ReviewState.done)
            TextButton(onPressed: () => save(null), child: const Text('검토 취소'))
          else
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
              onPressed: () => save((by: ref.read(managerNameProvider), totals: totals)),
              child: Text(state == ReviewState.changed ? '다시 검토 완료' : '검토 완료'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scores = widget.scores;
    final manage = widget.manage;
    if (_c.weeks.isEmpty) {
      return const EmptyState(icon: LucideIcons.users, title: '아직 일정표가 없어요', message: '일정이 생기면 주차별 출석부가 보여요.');
    }
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height || size.width >= _wideWidth;
    final last = _c.weeks.length - 1;
    final header = Row(
      children: [
        IconButton(
          tooltip: '지난 주',
          onPressed: _week > 0 ? () => setState(() => _week--) : null,
          icon: const Icon(LucideIcons.chevronLeft, size: 32),
        ),
        Expanded(
          child: Column(
            children: [
              Text('${_week + 1}주차', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              WeekRangeText(
                classDate: _c.weeks[_week].classDate,
                style: TextStyle(fontSize: 13, color: p.inkSoft, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: '다음 주',
          onPressed: _week < last ? () => setState(() => _week++) : null,
          icon: const Icon(LucideIcons.chevronRight, size: 32),
        ),
      ],
    );
    return widget.members.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EmptyState(icon: LucideIcons.cloudOff, title: '출석부를 못 불러왔어요', message: '인터넷 연결을 확인해 주세요.\n($e)'),
      data: (members) {
        final ready = scores.valueOrNull;
        final book = !manage || ready == null ? null : (course: _c, members: members, scores: ready);
        return ListView(
          padding: AppLayout.listPadding(context, top: 4, side: wide ? 8 : AppLayout.sidePadding),
          children: [
            header,
            const SizedBox(height: 8),
            if (members.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 32),
                child: MutedText('아직 올라온 기록이 없어요. 반 사람들이 앱에서 이 반을 고르면 여기에 보여요.', textAlign: TextAlign.center),
              )
            else ...[
              _grid(
                members,
                mode: wide ? GridLayoutMode.fit : GridLayoutMode.scroll,
                density: wide ? GridDensity.compact : GridDensity.regular,
                editable: manage,
                book: book,
              ),
              const SizedBox(height: 12),
              MutedText(
                '${members.length}명이에요. '
                '${manage ? '총점이나 체크 칸을 누르면 바꿀 수 있어요.' : '반장, 총무가 먼저 나오고 보기만 할 수 있어요.'}'
                '${wide ? '' : ' 표를 옆으로 밀거나 폰을 가로로 돌려 보세요.'}',
                style: const TextStyle(fontSize: 13),
              ),
              if (manage && members.any((m) => m.older.isNotEmpty))
                const MutedText(
                  '같은 이름은 최근에 올린 사람만 보여요. 관리 > 사용자 관리에서 같은 사람인지 확인해 주세요.',
                  style: TextStyle(fontSize: 13),
                ),
              const SizedBox(height: 12),
              RemindCard(course: _c, week: _week + 1, members: members, manage: manage),
              if (manage) ...[
                if (book != null) ...[
                  _review(book),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => shareCourseExcel(context, book, ref.read(todayProvider)),
                    icon: const Icon(LucideIcons.share2),
                    label: const Text('이 반 엑셀로 공유'),
                  ),
                ] else
                  MutedText(scores.hasError ? '점수를 못 불러왔어요. 인터넷 연결을 확인하고 다시 열어 주세요.' : '점수를 불러오는 중이에요.'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _save(members),
                  icon: const Icon(LucideIcons.image),
                  label: Text('${_week + 1}주차 출석부 그림으로 저장'),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}
