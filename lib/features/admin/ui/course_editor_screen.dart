import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/snacks.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart';
import '../../../core/models/course_items.dart';
import '../../../core/models/course_limits.dart';
import '../../../core/models/course_template.dart';
import '../../course/data/course_repository.dart';
import '../../course/logic/course_providers.dart';
import '../logic/course_validation.dart';
import '../../score/ui/template_screens.dart';
import '../../staff/logic/class_book.dart';
import 'editor_field.dart';
import 'items_editor_screen.dart';
import 'leaders_sheet.dart';

/// 반 편집: 기본 정보 / 일정표 / 체크 항목 / 기록요령. 저장을 눌러야 서버에 올라가요.
class CourseEditorScreen extends ConsumerStatefulWidget {
  const CourseEditorScreen({super.key, required this.initial, this.isNew = false});

  final Course initial;
  final bool isNew;

  @override
  ConsumerState<CourseEditorScreen> createState() => _CourseEditorScreenState();
}

/// 편집 탭 (이름, 화면)
enum _Section {
  basic('기본 정보'),
  schedule('일정표'),
  items('체크 항목'),
  guide('기록요령');

  const _Section(this.label);

  final String label;
}

class _CourseEditorScreenState extends ConsumerState<CourseEditorScreen> {
  late Course _draft = widget.initial;

  /// 서버에 저장된 모습 (반장·총무는 따로 바로 저장되니 그때 함께 맞춰요)
  late Course _baseline = widget.initial;
  bool _saving = false;

  /// 저장했거나 '나가기'를 골랐으면 더 묻지 않고 닫아요.
  bool _leaving = false;

  /// 목록을 통째로 바꿀 때(자동 채우기 등) 올려서, 입력 칸이 새 값으로 다시 만들어지게 합니다.
  int _gen = 0;

  bool get _dirty => widget.isNew || _draft != _baseline;

  /// 반장·총무를 저장했을 때: 편집 중인 값과 저장된 값 모두에 반영 (반 저장 때 옛 사람으로 덮지 않게)
  void _leadersSaved(Course Function(Course) apply) => setState(() {
    _draft = apply(_draft);
    _baseline = apply(_baseline);
  });

  void _update(Course next, {bool regenerate = false}) => setState(() {
    _draft = next;
    if (regenerate) _gen++;
  });

  /// 과정 바꾸기. 새 반이고 항목을 아직 안 고쳤으면 그 과정 틀의 항목으로 시작해요.
  void _setProgram(Program? p) {
    final next = _draft.copyWith(program: p?.id ?? '');
    List<ItemDef> itemsOf(Course c) =>
        (ref.read(templatesProvider).valueOrNull?[CourseTemplate.idOf(c)] ?? CourseTemplate.standard).classItems;
    final untouched = widget.isNew && listEquals(_draft.items, itemsOf(_draft));
    _update(untouched ? next.copyWith(items: itemsOf(next)) : next);
  }

  String? _validate() => validateCourse(_draft);

  /// 저장 전 정리: 앞뒤 빈칸 지우고, 칸 이름이 비면 항목 이름으로
  Course _cleaned() => _draft.copyWith(
    name: _draft.name.trim(),
    term: _draft.term.trim(),
    time: _draft.time.trim(),
    // 빈 암송구절 줄은 빼고 저장
    weeks: [
      for (final w in _draft.weeks)
        w.copyWith(
          verses: [
            for (final v in w.verses)
              if (!v.isEmpty) Verse(ref: v.ref.trim(), text: v.text.trim()),
          ],
        ),
    ],
    items: [
      for (final item in _draft.items)
        item.copyWith(
          label: item.label.trim(),
          parts: [
            for (final p in item.parts) p.copyWith(label: p.label.trim().isEmpty ? item.label.trim() : p.label.trim()),
          ],
        ),
    ],
  );

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      await showInfoDialog(context, body: error);
      return;
    }
    setState(() => _saving = true);
    try {
      final confirmed = await CourseRepository.confirmedWithin(
        ref.read(adminCourseRepositoryProvider).save(_cleaned()),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showLatest(SnackBar(content: Text(confirmed ? '저장했어요' : '폰에 저장했어요. 인터넷이 연결되면 올라가요.')));
      _close();
    } on FirebaseException catch (e) {
      if (mounted) {
        await showInfoDialog(context, title: '저장하지 못했어요', body: '권한이나 인터넷 연결을 확인해 주세요.\n(${e.code})');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// PopScope가 막지 않도록 먼저 다시 그린 뒤 닫습니다.
  void _close() {
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _confirmLeave() async {
    final leave = await showConfirmDialog(context, title: '저장하지 않고 나갈까요?', body: '고친 내용이 사라져요.', ok: '나가기');
    if (leave && mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    // 과정을 고를 때 바로 쓰게 틀을 미리 받아 둬요
    ref.watch(templatesProvider);
    Widget section(_Section s) => switch (s) {
      _Section.basic => _BasicSection(
        draft: _draft,
        gen: _gen,
        onChanged: _update,
        isNew: widget.isNew,
        onLeadersSaved: _leadersSaved,
        onProgram: _setProgram,
      ),
      _Section.schedule => _ScheduleSection(draft: _draft, gen: _gen, onChanged: _update),
      _Section.items => _ItemsSection(draft: _draft, onChanged: _update),
      _Section.guide => _GuideSection(draft: _draft, gen: _gen, onChanged: _update),
    };
    return PopScope(
      canPop: _leaving || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: DefaultTabController(
        length: _Section.values.length,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.isNew ? '새 반' : '반 편집'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '저장 중' : '저장'),
                ),
              ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              tabs: [for (final s in _Section.values) Tab(text: s.label, height: 40)],
            ),
          ),
          body: TabBarView(children: [for (final s in _Section.values) section(s)]),
        ),
      ),
    );
  }
}

typedef _OnChanged = void Function(Course next, {bool regenerate});

/// 편집 탭 목록 여백 (아래는 시스템 바 높이까지)
EdgeInsets _listPadding(BuildContext context) => AppLayout.listPadding(context, top: 16, bottom: 32);

class _BasicSection extends StatelessWidget {
  const _BasicSection({
    required this.draft,
    required this.gen,
    required this.onChanged,
    required this.isNew,
    required this.onLeadersSaved,
    required this.onProgram,
  });

  final Course draft;
  final int gen;
  final _OnChanged onChanged;
  final bool isNew;
  final void Function(Course Function(Course) apply) onLeadersSaved;
  final ValueChanged<Program?> onProgram;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return ListView(
      padding: _listPadding(context),
      children: [
        editorField(
          'name$gen',
          '반 이름',
          d.name,
          (v) => onChanged(d.copyWith(name: v)),
          hint: '예: 양육A반',
          maxLength: CourseLimits.name,
        ),
        const SheetLabel('과정'),
        SelectPills<Program>(
          options: SelectPills.simple({for (final p in Program.values) p: p.label}),
          selected: d.programInfo,
          clearable: true,
          onSelected: onProgram,
        ),
        const SizedBox(height: 16),
        editorField(
          'cohort$gen',
          '기수 (숫자)',
          d.cohort == 0 ? '' : '${d.cohort}',
          (v) => onChanged(d.copyWith(cohort: (int.tryParse(v.trim()) ?? 0).clamp(0, 9999))),
          hint: '예: 25',
          keyboard: TextInputType.number,
        ),
        MutedText(
          d.groupTitle.isEmpty ? '반 목록에서 과정·기수로 묶여 보여요.' : '반 목록에서 "${d.groupTitle}"로 묶여 보여요.',
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 16),
        editorField(
          'term$gen',
          '기수·학기 글 (과정을 안 고를 때만)',
          d.term,
          (v) => onChanged(d.copyWith(term: v)),
          hint: '예: 22기 2학기',
          maxLength: CourseLimits.term,
        ),
        const SheetLabel('훈련 요일'),
        SelectPills<int>(
          options: SelectPills.simple({for (var w = 1; w <= 7; w++) w: weekdayLabel(w)}),
          selected: d.weekday,
          onSelected: (v) => onChanged(d.copyWith(weekday: v)),
        ),
        const SizedBox(height: 16),
        editorField(
          'time$gen',
          '훈련 시간',
          d.time,
          (v) => onChanged(d.copyWith(time: v)),
          hint: '예: 18:00',
          maxLength: CourseLimits.time,
        ),
        editorField(
          'order$gen',
          '순서 (작을수록 위)',
          '${d.order}',
          (v) => onChanged(d.copyWith(order: int.tryParse(v.trim()) ?? d.order)),
          keyboard: TextInputType.number,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('반 목록에 보이기'),
          subtitle: const Text('끄면 사람들이 이 반을 고를 수 없어요. 다음 학기 반은 새 학기를 시작할 때 저절로 켜져요.'),
          value: d.visible,
          onChanged: (v) => onChanged(d.copyWith(visible: v)),
        ),
        const SizedBox(height: 8),
        MutedText('반 id: ${d.id}', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 16),
        SoftCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(icon: LucideIcons.idCard, title: '반장, 총무'),
              const SizedBox(height: 8),
              if (isNew)
                const MutedText('반을 먼저 저장한 뒤 정할 수 있어요.', style: TextStyle(fontSize: 13))
              else
                // 반 정보가 다시 그려질 때(자동 채우기 등) 입력이 지워지지 않게 반 id로만 다시 만들어요
                LeadersForm(key: ValueKey('leaders-${d.id}'), course: d, onSaved: onLeadersSaved),
            ],
          ),
        ),
      ],
    );
  }
}

/// 날짜 고르기 버튼 ('yyyy-MM-dd' 값)
class _DateButton extends StatelessWidget {
  const _DateButton({required this.value, required this.onPicked, this.empty = '날짜 고르기'});

  final String value;
  final ValueChanged<String> onPicked;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final d = tryParseYmd(value);
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: d == null ? now : DateTime(d.year, d.month, d.day),
          firstDate: DateTime(now.year - 5),
          lastDate: DateTime(now.year + 5),
        );
        if (picked != null) onPicked(ymd(picked));
      },
      icon: const Icon(LucideIcons.calendar, size: 16),
      // 한 줄로만, 그래도 좁으면 글자를 줄여요
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(d == null ? empty : '${d.year}. ${mdw(d)}', maxLines: 1, softWrap: false),
      ),
    );
  }
}

class _ScheduleSection extends StatefulWidget {
  const _ScheduleSection({required this.draft, required this.gen, required this.onChanged});

  final Course draft;
  final int gen;
  final _OnChanged onChanged;

  @override
  State<_ScheduleSection> createState() => _ScheduleSectionState();
}

class _ScheduleSectionState extends State<_ScheduleSection> {
  late String _first = widget.draft.weeks.isEmpty ? '' : widget.draft.weeks.first.date;
  late int _count = widget.draft.weeks.isEmpty ? defaultWeekCount : widget.draft.weeks.length;

  Course get d => widget.draft;

  void _setWeek(int i, WeekInfo w, {bool regenerate = false}) =>
      widget.onChanged(d.copyWith(weeks: [...d.weeks]..[i] = w), regenerate: regenerate);

  /// 1주 날짜를 고르면, 날짜가 비어 있는 뒤 주들은 7일씩 바로 채워요(이미 넣은 날짜는 그대로).
  void _setFirstDate(String v) {
    final first = tryParseYmd(v);
    setState(() => _first = v);
    if (first == null || d.weeks.isEmpty) return;
    final weeks = [
      for (var i = 0; i < d.weeks.length; i++)
        i == 0
            ? d.weeks[0].copyWith(date: v)
            : d.weeks[i].date.isEmpty
            ? d.weeks[i].copyWith(date: ymd(addDays(first, i * 7)))
            : d.weeks[i],
    ];
    widget.onChanged(d.copyWith(weeks: weeks), regenerate: true);
  }

  void _setExtra(int i, ExtraRow e) => widget.onChanged(d.copyWith(extras: [...d.extras]..[i] = e));

  Future<void> _autoFill() async {
    final first = tryParseYmd(_first);
    if (first == null) return;
    if (d.weeks.isNotEmpty) {
      final ok = await showConfirmDialog(
        context,
        title: '날짜를 다시 채울까요?',
        body:
            '1주부터 7일씩 $_count주 날짜를 새로 넣어요. 주마다 따로 고친 날짜도 모두 새 날짜로 바뀌어요.\n'
            '주마다 적은 내용(교재·훈련 내용·구절·나눔·휴강)은 순서대로 그대로 남아요.'
            '${_count < d.weeks.length ? '\n${_count + 1}주부터는 지워져요.' : ''}',
        ok: '채우기',
      );
      if (!ok) return;
    }
    widget.onChanged(d.copyWith(weeks: fillWeeks(first, _count, d.weeks)), regenerate: true);
  }

  /// 마지막 주 날짜 + 7일로 한 주 더 (마지막 주 날짜가 없으면 빈 날짜)
  void _addWeek() {
    final last = d.weeks.isEmpty ? null : d.weeks.last.classDate;
    final date = last == null ? '' : ymd(addDays(last, 7));
    setState(() => _count = d.weeks.length + 1);
    widget.onChanged(
      d.copyWith(
        weeks: [
          ...d.weeks,
          WeekInfo(date: date),
        ],
      ),
      regenerate: true,
    );
  }

  Future<void> _removeLastWeek() async {
    final last = d.weeks.last;
    final hasContent = WeekInfo(date: last.date) != last;
    if (hasContent) {
      final ok = await showConfirmDialog(
        context,
        title: '${d.weeks.length}주를 뺄까요?',
        body: '이 주에 적은 내용이 지워져요.',
        ok: '빼기',
      );
      if (!ok) return;
    }
    setState(() => _count = d.weeks.length > 1 ? d.weeks.length - 1 : defaultWeekCount);
    widget.onChanged(d.copyWith(weeks: [...d.weeks]..removeLast()), regenerate: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final g = widget.gen;
    final first = tryParseYmd(_first);
    return ListView(
      padding: _listPadding(context),
      children: [
        SoftCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHeader(icon: LucideIcons.calendarRange, title: '날짜 자동 채우기'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _DateButton(
                    value: _first,
                    empty: '1주 날짜',
                    // 아직 날짜가 하나도 없으면 고르자마자 채워요
                    onPicked: (v) =>
                        d.classDates.every((x) => x == null) ? _setFirstDate(v) : setState(() => _first = v),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '한 주 빼기',
                        onPressed: _count > 1 ? () => setState(() => _count--) : null,
                        icon: const Icon(LucideIcons.circleMinus),
                      ),
                      Text('$_count주', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      IconButton(
                        tooltip: '한 주 더하기',
                        onPressed: _count < CourseLimits.weeks ? () => setState(() => _count++) : null,
                        icon: const Icon(LucideIcons.circlePlus),
                      ),
                    ],
                  ),
                ],
              ),
              if (first != null && first.weekday != d.weekday)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '1주 날짜가 ${weekdayLabel(first.weekday)}요일이에요. 훈련 요일(${weekdayLabel(d.weekday)})과 달라요.',
                    style: TextStyle(color: p.danger, fontSize: 13),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: first == null ? null : _autoFill, child: const Text('7일씩 채우기')),
            ],
          ),
        ),
        for (var i = 0; i < d.weeks.length; i++) ...[
          const SizedBox(height: 12),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            color: d.weeks[i].off ? p.surfaceMuted : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('${i + 1}주', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    // 날짜 버튼이 남는 폭을 다 써요 (Spacer와 반씩 나누면 좁아져 글자가 꺾였어요)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _DateButton(
                          value: d.weeks[i].date,
                          onPicked: (v) => i == 0 ? _setFirstDate(v) : _setWeek(i, d.weeks[i].copyWith(date: v)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('휴강'),
                    Switch(
                      value: d.weeks[i].off,
                      onChanged: (v) => _setWeek(i, d.weeks[i].copyWith(off: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final f in _weekFields)
                  editorField(
                    'w$i/${f.key}/$g',
                    f.label,
                    f.get(d.weeks[i]),
                    (v) => _setWeek(i, f.set(d.weeks[i], v)),
                    maxLines: f.multiline ? 4 : 1,
                    maxLength: f.multiline ? CourseLimits.weekText : CourseLimits.book,
                  ),
                _VersesEditor(
                  keyPrefix: 'w$i',
                  gen: g,
                  verses: d.weeks[i].verses,
                  onChanged: (list, {regenerate = false}) =>
                      _setWeek(i, d.weeks[i].copyWith(verses: list), regenerate: regenerate),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: d.weeks.length >= CourseLimits.weeks ? null : _addWeek,
              icon: const Icon(LucideIcons.plus),
              label: const Text('주 하나 더하기'),
            ),
            OutlinedButton.icon(
              onPressed: d.weeks.isEmpty ? null : _removeLastWeek,
              icon: const Icon(LucideIcons.minus),
              label: const Text('마지막 주 빼기'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const CardHeader(icon: LucideIcons.calendar, title: '추가 줄 (개강·졸업예배 등)', tone: Tone.accent),
        for (var i = 0; i < d.extras.length; i++) ...[
          const SizedBox(height: 12),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: _DateButton(
                        value: d.extras[i].date,
                        onPicked: (v) => _setExtra(i, d.extras[i].copyWith(date: v)),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '이 줄 지우기',
                      onPressed: () =>
                          widget.onChanged(d.copyWith(extras: [...d.extras]..removeAt(i)), regenerate: true),
                      icon: const Icon(LucideIcons.trash2),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                editorField(
                  'e$i/label/$g',
                  '이름',
                  d.extras[i].label,
                  (v) => _setExtra(i, d.extras[i].copyWith(label: v)),
                  hint: '예: 개강',
                  maxLength: CourseLimits.extraLabel,
                ),
                editorField(
                  'e$i/title/$g',
                  '내용',
                  d.extras[i].title,
                  (v) => _setExtra(i, d.extras[i].copyWith(title: v)),
                  hint: '예: OT',
                  maxLength: CourseLimits.extraTitle,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: d.extras.length >= CourseLimits.extras
              ? null
              : () => widget.onChanged(
                  d.copyWith(
                    extras: [
                      ...d.extras,
                      const ExtraRow(label: '', date: ''),
                    ],
                  ),
                  regenerate: true,
                ),
          icon: const Icon(LucideIcons.plus),
          label: const Text('줄 추가'),
        ),
      ],
    );
  }
}

/// 주마다 고치는 글 칸 (데이터로 정의해서 칸마다 코드를 복사하지 않아요)
typedef _WeekField = ({
  String key,
  String label,
  bool multiline,
  String Function(WeekInfo) get,
  WeekInfo Function(WeekInfo, String) set,
});

final List<_WeekField> _weekFields = [
  (key: 'book', label: '교재', multiline: false, get: (w) => w.book, set: (w, v) => w.copyWith(book: v)),
  (key: 'title', label: '훈련 내용', multiline: true, get: (w) => w.title, set: (w, v) => w.copyWith(title: v)),
  (key: 'sharing', label: '나눔', multiline: true, get: (w) => w.sharing, set: (w, v) => w.copyWith(sharing: v)),
];

/// 반마다 다른 항목: 칸마다 켜고 꺼요. 틀에만 있는 칸도 같이 보여요. 끈 칸은 점수에서도 빠져요.
class _ItemsSection extends ConsumerStatefulWidget {
  const _ItemsSection({required this.draft, required this.onChanged});

  final Course draft;
  final _OnChanged onChanged;

  @override
  ConsumerState<_ItemsSection> createState() => _ItemsSectionState();
}

class _ItemsSectionState extends ConsumerState<_ItemsSection> with AutomaticKeepAliveClientMixin {
  /// 행복모임은 반마다 둘 중 하나거나 없어요. 같은 항목에 이름만 달라서 바꿔도 기록과 배점이 이어져요.
  static const _happyId = 'happy', _happyLabels = ['행복모임', '행복모임 인도'];

  /// 이 화면에서 끈 칸도 다시 켤 수 있게 처음 항목을 기억해요
  late List<ItemDef> _known = widget.draft.items;

  @override
  bool get wantKeepAlive => true;

  Course get _d => widget.draft;

  void _set(List<ItemDef> items) => widget.onChanged(_d.copyWith(items: items));

  void _openEditor({bool add = false}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ItemsEditorScreen(
        title: '이름, 순서, 항목',
        initial: _d.items,
        addNew: add,
        onChanged: (items) {
          setState(() => _known = allKnownItems(items, _known));
          _set(items);
        },
      ),
    ),
  );

  Future<void> _toggle(List<ItemDef> known, ItemDef item, PartDef part, bool on, bool inTemplate) async {
    if (!on && !inTemplate) {
      final ok = await showConfirmDialog(
        context,
        title: '${partTitle(item, part)}을(를) 끌까요?',
        body: '이 반에만 있는 항목이라, 끄고 저장하면 이 목록에서도 사라져요.',
        ok: '끄기',
      );
      if (!ok) return;
    }
    _set(on ? withPart(_d.items, known, item.id, part.id) : withoutPart(_d.items, item.id, part.id));
  }

  Widget _row(String title, bool on, ValueChanged<bool> onChanged, {String? note, VoidCallback? onNote}) =>
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        subtitle: !on
            ? const Text('점수에서 빠져요')
            : note == null
            ? null
            : Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                  onPressed: onNote,
                  child: Text(note),
                ),
              ),
        value: on,
        onChanged: onChanged,
      );

  Future<void> _setMinus(ItemDef item, PartDef part) async {
    final minus = await showMinusDialog(context, title: partTitle(item, part), part: part);
    if (minus == null) return;
    _set([
      for (final i in _d.items)
        i.id != item.id
            ? i
            : i.copyWith(parts: [for (final p in i.parts) p.id != part.id ? p : p.copyWith(minus: minus)]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final template = ref.watch(templatesProvider).valueOrNull?[CourseTemplate.idOf(_d)] ?? CourseTemplate.standard;
    final known = allKnownItems(allKnownItems(_d.items, _known), template.items);
    ItemDef? current(ItemDef i, PartDef p) =>
        _d.items.where((e) => e.id == i.id && e.parts.any((q) => q.id == p.id)).firstOrNull;
    final happy = _d.items.where((i) => i.id == _happyId).firstOrNull;
    final rows = <Widget>[
      for (final i in known)
        if (i.id == _happyId && i.parts.length == 1)
          for (final label in _happyLabels)
            _row(
              label,
              happy != null && happy.label.contains('인도') == label.contains('인도'),
              (on) => _set(
                !on
                    ? withoutPart(_d.items, i.id, i.parts.first.id)
                    : [
                        for (final e in withPart(_d.items, known, i.id, i.parts.first.id))
                          e.id == i.id ? e.copyWith(label: label) : e,
                      ],
              ),
            )
        else
          for (final p in i.parts)
            _row(
              partTitle(i, p),
              current(i, p) != null,
              (on) => _toggle(known, i, p, on, template.has(i.id, p.id)),
              note: template.covers(i.id, p) || p.type.isScore
                  ? null
                  : '${template.has(i.id, p.id) ? '틀과 종류가 다른 칸' : '이 반에만 있는 항목'}, ${minusLabel((current(i, p) ?? i).parts.firstWhere((q) => q.id == p.id))}',
              onNote: () => _setMinus(i, (current(i, p) ?? i).parts.firstWhere((q) => q.id == p.id)),
            ),
    ];
    return ListView(
      padding: _listPadding(context),
      children: [
        MutedText(
          '${_d.programInfo?.label ?? '기본'} 틀에서 가져왔어요. 이 반에 없는 항목은 꺼 주세요. 꺼도 체크 기록은 남아요.',
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        SoftCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var k = 0; k < rows.length; k++) ...[if (k > 0) const Divider(), rows[k]],
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _d.items.length >= CourseLimits.items ? null : () => _openEditor(add: true),
          icon: const Icon(LucideIcons.plus),
          label: const Text('이 반에만 있는 항목 넣기'),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: _openEditor, child: const Text('이름과 순서 바꾸기')),
      ],
    );
  }
}

class _GuideSection extends StatelessWidget {
  const _GuideSection({required this.draft, required this.gen, required this.onChanged});

  final Course draft;
  final int gen;
  final _OnChanged onChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: _listPadding(context),
      children: [
        editorField(
          'guide$gen',
          '기록요령',
          draft.guide,
          (v) => onChanged(draft.copyWith(guide: v)),
          maxLines: 30,
          maxLength: CourseLimits.guide,
          showCounter: true,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final ok = await showConfirmDialog(context, title: '기본 글로 되돌릴까요?', body: '지금 적은 글은 사라져요.', ok: '되돌리기');
              if (ok) onChanged(draft.copyWith(guide: defaultGuide), regenerate: true);
            },
            icon: const Icon(LucideIcons.rotateCcw, size: 18),
            label: const Text('기본 글로 되돌리기'),
          ),
        ),
      ],
    );
  }
}

/// 한 주의 암송구절들: 구절마다 장절 + 본문(여러 줄), 추가·삭제.
/// 본문은 관리자가 직접 적어요 (앱에 성경 본문을 넣지 않아요).
class _VersesEditor extends StatelessWidget {
  const _VersesEditor({required this.keyPrefix, required this.gen, required this.verses, required this.onChanged});

  final String keyPrefix;
  final int gen;
  final List<Verse> verses;
  final void Function(List<Verse> next, {bool regenerate}) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetLabel('암송구절'),
        for (var k = 0; k < verses.length; k++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    editorField(
                      '$keyPrefix/v$k/ref/$gen',
                      '장절 ${k + 1}',
                      verses[k].ref,
                      (v) => onChanged([...verses]..[k] = verses[k].copyWith(ref: v)),
                      hint: '예: 요 4:35',
                      maxLength: CourseLimits.verseRef,
                    ),
                    editorField(
                      '$keyPrefix/v$k/text/$gen',
                      '본문 (비우면 장절만 보여요)',
                      verses[k].text,
                      (v) => onChanged([...verses]..[k] = verses[k].copyWith(text: v)),
                      maxLines: 5,
                      maxLength: CourseLimits.verseText,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '구절 지우기',
                onPressed: () => onChanged([...verses]..removeAt(k), regenerate: true),
                icon: const Icon(LucideIcons.circleMinus),
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: verses.length >= CourseLimits.versesPerWeek
                ? null
                : () => onChanged([...verses, const Verse(ref: '')], regenerate: true),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('구절 추가'),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
