import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/layout.dart';
import '../../../app/sheets.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_items.dart';
import '../../record/logic/part_display.dart';
import '../../record/ui/part_inputs.dart' show markOptions, markPill;
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../../week/logic/week_math.dart';
import '../data/roster_repository.dart';
import '../logic/roster_providers.dart';

/// 양육국: 출석부 한 칸 고치기. 누가 언제 고쳤는지 남고, 본인은 그 칸을 못 바꿔요.
Future<void> showFixSheet(
  BuildContext context, {
  required Course course,
  required Member member,
  required int week,
  required ItemDef item,
  required PartDef part,
}) => showAppSheet<void>(
  context,
  scrollable: true,
  builder: (_) => _FixSheet(course: course, member: member, week: week, item: item, part: part),
);

/// 칸 값을 엑셀 글로
String cellText(PartDef part, Object? value, {bool started = false}) => switch (part.type) {
  PartType.days when value != MarkValue.dot.code => dailyCellText(value, started: started),
  _ when value is int => '$value',
  _ => MarkValue.fromCode(value)?.symbol ?? '',
};

class _FixSheet extends ConsumerStatefulWidget {
  const _FixSheet({
    required this.course,
    required this.member,
    required this.week,
    required this.item,
    required this.part,
  });

  final Course course;
  final Member member;
  final int week;
  final ItemDef item;
  final PartDef part;

  @override
  ConsumerState<_FixSheet> createState() => _FixSheetState();
}

class _FixSheetState extends ConsumerState<_FixSheet> {
  late Object? _value = widget.member.shown.value(widget.week, widget.item.id, widget.part.id);
  bool _busy = false;

  (int, String, String) get _cell => (widget.week, widget.item.id, widget.part.id);

  Future<void> _run(Future<void> write, String done) async {
    setState(() => _busy = true);
    final ok = await saveWithNotice(context, write, done);
    if (!mounted) return;
    ok ? Navigator.pop(context) : setState(() => _busy = false);
  }

  Widget _input() {
    final part = widget.part;
    if (part.type.isDaily) {
      final mask = _value is int ? _value! as int : 0;
      final date = widget.course.weeks[widget.week - 1].classDate;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < daysPerWeek; i++)
            FilterChip(
              label: Text(date == null ? '${i + 1}일째' : mdw(dayOfWeek(date, i))),
              selected: isDayOn(mask, i),
              onSelected: (_) => setState(() => _value = toggleDay(mask, i)),
            ),
        ],
      );
    }
    if (part.type.isScore) {
      return TextFormField(
        initialValue: _value is int ? '$_value' : '',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: scoreMaxDigits,
        decoration: const InputDecoration(labelText: '점수', helperText: '비우면 점수가 없어요', counterText: ''),
        onChanged: (v) => _value = int.tryParse(v),
      );
    }
    return SelectPills<String>(
      clearable: true,
      options: markOptions(part.type, asksNote: part.dotReason),
      glyph: markPill(part.type, asksNote: part.dotReason),
      selected: _value is String ? _value! as String : null,
      onSelected: (v) => setState(() => _value = v),
    );
  }

  /// 칸 값을 읽는 글로 (출석, 했어요, 5번 …)
  String _words(Object? raw) {
    final value = raw is Map ? raw['v'] : raw;
    final type = widget.part.type;
    if (type.isDaily) return '${countDays(value is int ? value : 0)}번';
    if (type.isScore && value is int) return scoreText(value);
    final mark = MarkValue.fromCode(value);
    return mark == null ? '안 적음' : type.labelOf(mark, asksNote: widget.part.dotReason);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member, item = widget.item, part = widget.part;
    final head = [
      Text('${m.name} 님', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      MutedText('${widget.week}주차 ${partTitle(item, part)}'),
    ];
    const padding = EdgeInsets.fromLTRB(AppLayout.sidePadding, 0, AppLayout.sidePadding, 16);
    // 모든 반에서 해당 없는 칸은 한 사람만 고칠 수 없어요
    if (widget.course.isNa(widget.week, item.id, part.id)) {
      return ListView(
        shrinkWrap: true,
        padding: padding,
        children: [...head, const SizedBox(height: 16), const NaLabel()],
      );
    }
    final repo = ref.read(adminRosterRepositoryProvider);
    final fix = m.fixes.at(widget.week, item.id, part.id);
    final before = fix == null ? m.record.raw(widget.week, item.id, part.id) : fix.old;
    final note = before is Map ? before['note'] : null;
    return ListView(
      shrinkWrap: true,
      padding: padding,
      children: [
        ...head,
        const SizedBox(height: 8),
        MutedText('본인이 적은 값: ${_words(before)}${note == null ? '' : ' ($note)'}'),
        if (fix != null)
          MutedText(
            '${fix.at == 0 ? '' : '${dayTime(DateTime.fromMillisecondsSinceEpoch(fix.at))} '}${fix.by} 님이 고침: ${_words(fix.value)}',
          ),
        const SizedBox(height: 16),
        _input(),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(repo.setFix(widget.course.id, m, _cell, _value, ref.read(managerNameProvider)), '고쳤어요.'),
          child: const Text('이 값으로 고치기'),
        ),
        if (fix != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy ? null : () => _run(repo.clearFix(widget.course.id, m, _cell), '고치기 전으로 되돌렸어요.'),
            child: const Text('고치기 전으로 되돌리기'),
          ),
        ],
        const SizedBox(height: 8),
        const MutedText('고친 칸은 본인 폰에도 보이고, 본인은 바꿀 수 없어요.', style: TextStyle(fontSize: 13)),
      ],
    );
  }
}
