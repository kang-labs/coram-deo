import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_items.dart';
import '../../../core/models/course_template.dart';
import '../../admin/ui/items_editor_screen.dart';
import '../../course/logic/course_providers.dart';
import '../../staff/logic/class_book.dart';
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../../week/logic/week_math.dart' show daysPerWeek;
import '../logic/score_math.dart';

/// 빼는 점수 이름: 'x'는 칸 종류마다 뜻이 달라요
String minusName(PartType type, String key) => switch (key) {
  'late' => '지각',
  'goal' => '주 목표 횟수',
  _ when type.isDaily => '모자란 1회마다',
  _ when type == PartType.attend => '결석',
  _ => '안 했을 때',
};

/// 칸 종류마다 적는 값 (저장 키 순서)
List<String> minusKeys(PartType type) => switch (type) {
  PartType.attend => const ['late', 'x'],
  PartType.days => const ['goal', 'x'],
  PartType.score => const [],
  _ => const ['x'],
};

/// 그 반에만 있는 칸의 배점 한 줄 ('안 했을 때 −1')
String minusLabel(PartDef part) => part.minus.isEmpty
    ? '점수 정하기'
    : [
        for (final k in minusKeys(part.type))
          '${minusName(part.type, k)} ${k == 'goal' ? '${part.minus[k] ?? 0}회' : scoreLabel(-(part.minus[k] ?? 0))}',
      ].join(', ');

/// 숫자 하나 묻기 (0~[max]). 취소하면 null.
Future<int?> _askNumber(BuildContext context, String title, String label, int now, int max) async {
  final text = await showTextInputDialog(
    context,
    title: title,
    label: label,
    initialValue: '$now',
    maxLength: 2,
    digitsOnly: true,
    helper: '0부터 $max까지 적을 수 있어요',
  );
  final n = int.tryParse(text ?? '');
  return n?.clamp(0, max);
}

/// 칸 하나의 빼는 점수를 차례로 묻기 (그 반에만 있는 항목). 취소하면 null.
Future<Map<String, int>?> showMinusDialog(BuildContext context, {required String title, required PartDef part}) async {
  final out = {...part.minus};
  for (final k in minusKeys(part.type)) {
    if (!context.mounted) return null;
    final goal = k == 'goal';
    final n = await _askNumber(
      context,
      title,
      goal ? minusName(part.type, k) : '${minusName(part.type, k)} 뺄 점수',
      out[k] ?? (goal ? 5 : 1),
      goal ? daysPerWeek : 99,
    );
    if (n == null) return null;
    out[k] = n;
  }
  return out;
}

/// 과정 틀 목록: 지금 학기에 쓰는 과정들
class TemplatesScreen extends ConsumerWidget {
  const TemplatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates = ref.watch(templatesProvider);
    final courses = ref.watch(visibleCoursesProvider).valueOrNull ?? const <Course>[];
    int used(String id) => courses.where((c) => CourseTemplate.idOf(c) == id).length;
    final programs = [
      for (final p in Program.values) (id: p.id, label: p.label),
      if (used('etc') > 0) (id: 'etc', label: '과정을 안 고른 반'),
    ];
    final list = templates.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('과정 틀')),
      body: list == null
          ? templates.hasError
                ? EmptyState(
                    icon: LucideIcons.cloudOff,
                    title: '과정 틀을 못 불러왔어요',
                    message: '인터넷 연결을 확인하고 다시 불러와 주세요.',
                    action: OutlinedButton(
                      onPressed: () => ref.invalidate(templatesProvider),
                      child: const Text('다시 불러오기'),
                    ),
                  )
                : const Center(child: CircularProgressIndicator())
          : ListView(
              padding: AppLayout.listPadding(context),
              children: [
                const MutedText('항목과 배점을 과정마다 한 번만 정하면 그 과정 모든 반에 적용돼요.', style: TextStyle(fontSize: 13)),
                const SizedBox(height: 12),
                for (final p in programs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TemplateScreen(
                            id: p.id,
                            label: p.label,
                            used: used(p.id),
                            initial: list[p.id] ?? CourseTemplate.standard,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          const IconBubble(icon: LucideIcons.layers, size: 40),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                MutedText(
                                  used(p.id) == 0 ? '지금 쓰는 반이 없어요' : '지금 ${used(p.id)}개 반이 써요',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          Icon(LucideIcons.chevronRight, color: context.palette.hint),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// 과정 틀 하나: 출석부 순서대로 항목, 목표, 점수를 한 표로
class TemplateScreen extends ConsumerStatefulWidget {
  const TemplateScreen({super.key, required this.id, required this.label, required this.used, required this.initial});

  final String id;
  final String label;
  final int used;
  final CourseTemplate initial;

  @override
  ConsumerState<TemplateScreen> createState() => _TemplateScreenState();
}

class _TemplateScreenState extends ConsumerState<TemplateScreen> {
  late CourseTemplate _draft = widget.initial;
  bool _busy = false, _leaving = false;

  void _close() {
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _save() async {
    if (_draft.items.isEmpty || _draft.items.any((i) => i.label.trim().isEmpty)) {
      await showInfoDialog(context, body: '이름 없는 항목이 있어요. 항목 이름을 적어 주세요.');
      return;
    }
    // 칸 이름이 비면 항목 이름으로
    final clean = _draft.copyWith(
      items: [
        for (final i in _draft.items)
          i.copyWith(
            label: i.label.trim(),
            parts: [
              for (final p in i.parts) p.copyWith(label: p.label.trim().isEmpty ? i.label.trim() : p.label.trim()),
            ],
          ),
      ],
    );
    setState(() => _busy = true);
    final ok = await saveWithNotice(
      context,
      ref.read(scoreRepositoryProvider).saveTemplate(widget.id, clean, ref.read(managerNameProvider)),
      '${widget.label} 틀을 저장했어요.',
    );
    if (!mounted) return;
    ok ? _close() : setState(() => _busy = false);
  }

  Future<void> _set(ItemDef item, PartDef part, String key) async {
    final goal = key == 'goal';
    final n = await _askNumber(
      context,
      partTitle(item, part),
      goal ? minusName(part.type, key) : '${minusName(part.type, key)} 뺄 점수',
      part.minus[key] ?? 0,
      goal ? daysPerWeek : 99,
    );
    if (n == null) return;
    setState(
      () => _draft = _draft.copyWith(
        items: [
          for (final i in _draft.items)
            i.id != item.id
                ? i
                : i.copyWith(
                    parts: [
                      for (final p in i.parts) p.id != part.id ? p : p.copyWith(minus: {...p.minus, key: n}),
                    ],
                  ),
        ],
      ),
    );
  }

  Widget _number(ItemDef item, PartDef part, String key, String label) => Semantics(
    button: true,
    label: '${partTitle(item, part)} ${minusName(part.type, key)} $label',
    excludeSemantics: true,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      onPressed: () => _set(item, part, key),
      child: FittedBox(child: Text(label)),
    ),
  );

  Widget _row(Widget name, Widget? goal, Widget? score) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
    child: Row(
      children: [
        Expanded(child: name),
        SizedBox(width: 76, child: Center(child: goal)),
        SizedBox(width: 76, child: Center(child: score)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);
    const head = TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
    final rows = [
      for (final i in _draft.items)
        for (final p in i.parts)
          if (p.type.isScore)
            _row(
              Text(partTitle(i, p), style: bold),
              null,
              const MutedText('적은 만큼\n더하기', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
            )
          else
            for (final k in minusKeys(p.type))
              if (k != 'goal')
                _row(
                  Text(
                    p.type == PartType.attend ? '${i.label.split('/').first} ${minusName(p.type, k)}' : partTitle(i, p),
                    style: bold,
                  ),
                  p.type.isDaily ? _number(i, p, 'goal', '주 ${p.minus['goal'] ?? 0}회') : null,
                  _number(i, p, k, scoreLabel(-(p.minus[k] ?? 0))),
                ),
    ];
    final subtitle = Theme.of(context).textTheme.bodyMedium!.merge(const TextStyle(fontSize: 13));
    return PopScope(
      canPop: _leaving || _draft == widget.initial,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showConfirmDialog(context, title: '저장하지 않고 나갈까요?', body: '고친 내용이 사라져요.', ok: '나가기');
        if (leave && mounted) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: toolbarHeightFor(context, subtitle: subtitle),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${widget.label} 틀', overflow: TextOverflow.ellipsis),
              MutedText(widget.used == 0 ? '지금 쓰는 반이 없어요' : '지금 ${widget.used}개 반이 써요', style: subtitle),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
                onPressed: _busy ? null : _save,
                child: Text(_busy ? '저장 중' : '저장'),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: AppLayout.listPadding(context, top: 12),
          children: [
            SoftCard(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('한 주에 최대', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        MutedText('아무리 많이 빠져도 여기까지만 빼요', style: TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final n = await _askNumber(context, '한 주에 최대', '뺄 점수', _draft.max, 99);
                      if (n != null) setState(() => _draft = _draft.copyWith(max: n));
                    },
                    child: Text('${scoreLabel(-_draft.max)}점'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const MutedText('숫자를 누르면 바꿔요. 목표가 있으면 모자란 1회마다, 없으면 안 했을 때 빼요.', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            SoftCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _row(const Text('항목', style: head), const Text('목표', style: head), const Text('점수', style: head)),
                  for (final r in rows) ...[const Divider(), r],
                ],
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ItemsEditorScreen(
                    title: '${widget.label} 항목',
                    initial: _draft.items,
                    onChanged: (items) => setState(() => _draft = _draft.copyWith(items: items)),
                  ),
                ),
              ),
              icon: const Icon(LucideIcons.pencil),
              label: const Text('항목 고치기'),
            ),
            const SizedBox(height: 8),
            const MutedText('항목을 바꿔도 이미 있는 반의 항목은 그대로예요. 반마다 반 편집의 체크 항목에서 켜고 꺼요.', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
