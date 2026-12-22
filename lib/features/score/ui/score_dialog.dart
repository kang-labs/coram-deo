import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/widgets.dart';
import '../../roster/data/roster_repository.dart';
import '../../staff/logic/class_book.dart';
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/save_with_notice.dart';
import '../data/score_repository.dart';
import '../logic/score_math.dart';

/// 양육국: 한 사람의 그 주 총점 바꾸기 (출석부 표에서 총점을 누르면 가운데에 떠요)
Future<void> showScoreDialog(BuildContext context, ClassBook book, Member member, int week, DateTime today) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ScoreDialog(book: book, member: member, week: week, today: today),
    );

class _ScoreDialog extends ConsumerStatefulWidget {
  const _ScoreDialog({required this.book, required this.member, required this.week, required this.today});

  final ClassBook book;
  final Member member;
  final int week;
  final DateTime today;

  @override
  ConsumerState<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends ConsumerState<_ScoreDialog> {
  late final WeekScore _week = widget.book.week(widget.member, widget.week, widget.today);
  late final ScoreChange? _change = widget.book.change(widget.member, widget.week);
  late final int _max = widget.book.scores.template.max;

  /// 빼는 점수 (0 이상, 빼기 표시는 고정)
  late final _minus = TextEditingController(text: '${-(_change?.score ?? _week.counted)}');
  bool _busy = false;

  int get _value => int.tryParse(_minus.text) ?? 0;

  @override
  void dispose() {
    _minus.dispose();
    super.dispose();
  }

  void _step(int by) => setState(() => _minus.text = '${(_value + by).clamp(0, _max)}');

  Future<void> _save(ScoreChange? change, String done) async {
    setState(() => _busy = true);
    final ok = await saveWithNotice(
      context,
      ref.read(scoreRepositoryProvider).saveChange(widget.book.course.id, widget.member.uid, widget.week, change),
      done,
    );
    if (!mounted) return;
    ok ? Navigator.pop(context) : setState(() => _busy = false);
  }

  Widget _round(IconData icon, String label, VoidCallback? onTap) =>
      IconButton.outlined(tooltip: label, onPressed: onTap, iconSize: 24, icon: Icon(icon));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final change = _change;
    const big = TextStyle(fontSize: 28, fontWeight: FontWeight.w800);
    const small = TextStyle(fontSize: 13);
    return AlertDialog(
      title: Text('${widget.member.name} 님 ${widget.week}주차 총점', textAlign: TextAlign.center),
      scrollable: true,
      insetPadding: const EdgeInsets.all(24),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _round(LucideIcons.minus, '1점 더 빼기', _value < _max ? () => _step(1) : null),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: TextField(
                    controller: _minus,
                    textAlign: TextAlign.center,
                    style: big.copyWith(color: p.ink),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      // 한 주 최대 점수까지만
                      TextInputFormatter.withFunction(
                        (old, next) => (int.tryParse(next.text) ?? 0) > _max ? old : next,
                      ),
                    ],
                    decoration: InputDecoration(
                      prefixIcon: Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: Text('−', style: big.copyWith(color: p.ink)),
                      ),
                      prefixIconConstraints: const BoxConstraints(),
                      contentPadding: const EdgeInsets.fromLTRB(4, 12, 20, 12),
                    ),
                    onTap: () => _minus.selection = TextSelection(baseOffset: 0, extentOffset: _minus.text.length),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _round(LucideIcons.plus, '1점 덜 빼기', _value > 0 ? () => _step(-1) : null),
            ],
          ),
          const SizedBox(height: 12),
          const MutedText('가운데 숫자를 눌러 바로 적어도 돼요', textAlign: TextAlign.center, style: small),
          MutedText('앱이 계산한 점수: ${scoreLabel(_week.counted)}', textAlign: TextAlign.center, style: small),
          if (_week.plus > 0) MutedText('강사 특별과제 +${_week.plus}은 따로 더해져요', textAlign: TextAlign.center, style: small),
          if (change != null && change.by.isNotEmpty)
            MutedText('마지막으로 바꾼 사람: ${change.by}', textAlign: TextAlign.center, style: small),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy || _minus.text.isEmpty
                ? null
                : () => _save((
                    score: -_value,
                    by: ref.read(managerNameProvider),
                    at: DateTime.now().millisecondsSinceEpoch,
                  ), '총점을 바꿨어요.'),
            child: const Text('저장'),
          ),
          if (change != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _save(null, '계산한 점수로 되돌렸어요.'),
              child: const Text('계산한 점수로 되돌리기'),
            ),
          ],
        ],
      ),
    );
  }
}
