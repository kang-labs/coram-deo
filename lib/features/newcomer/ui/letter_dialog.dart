import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/theme.dart';
import '../../record/logic/record_providers.dart';
import '../../roster/data/name_letters.dart';
import '../../roster/logic/roster_providers.dart';
import 'letter_grid.dart';

/// 동명이인인 본인에게 A, B… 중 누구인지 물어요. 골라서 저장했으면 새 이름, 닫았으면 null.
Future<String?> showLetterDialog(BuildContext context, LetterQuestion question) =>
    showDialog<String>(context: context, builder: (_) => _LetterDialog(question));

/// 뒤 글자를 뺀 이름 ('김철수A' → '김철수')
String plainName(String name) {
  final n = name.trim();
  return splitLetter(n).letter.isEmpty ? n : n.substring(0, n.length - 1).trim();
}

class _LetterDialog extends ConsumerStatefulWidget {
  const _LetterDialog(this.question);

  final LetterQuestion question;

  @override
  ConsumerState<_LetterDialog> createState() => _LetterDialogState();
}

class _LetterDialogState extends ConsumerState<_LetterDialog> {
  late final _base = plainName(widget.question.name);
  late Set<String> _used = widget.question.used;

  /// 눌러 본 글자 (아직 저장 전)
  String? _letter;
  bool _saving = false;
  String? _problem;

  /// 글자를 빠르게 두 번 눌러도 바로 저장되지 않게, 묻는 쪽으로 바뀐 뒤 잠깐은 단추를 눌러도 가만히 있어요
  static const _settle = Duration(milliseconds: 500);
  Timer? _settling;

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

  void _choosing(String letter) => setState(() {
    _letter = letter;
    _settling?.cancel();
    _settling = Timer(_settle, () {});
  });

  VoidCallback? _tap(VoidCallback then) => _saving
      ? null
      : () {
          if (!(_settling?.isActive ?? false)) then();
        };

  Future<void> _save() async {
    final (:cid, :id, :uid, name: _, picked: _, used: _) = widget.question;
    final letter = _letter!;
    final repo = ref.read(nameLetterRepositoryProvider);
    final names = ref.read(myNameProvider.notifier);
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final saved = await repo.pick(cid, id, uid, letter).timeout(const Duration(seconds: 15));
      await names.set('$_base$saved');
      if (mounted) Navigator.pop(context, '$_base$saved');
    } on LetterTaken {
      _again({..._used, letter}, '방금 다른 분이 골랐어요. 다시 골라 주세요.');
    } catch (e) {
      debugPrint('이름 뒤 글자 저장 실패: $e');
      _again(_used, '저장하지 못했어요. 인터넷 연결을 확인해 주세요.');
    }
  }

  void _again(Set<String> used, String problem) {
    if (!mounted) return;
    setState(() {
      _used = used;
      _letter = null;
      _saving = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final letter = _letter;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: letter == null ? _choose(context) : _sure(context, '$_base$letter'),
          ),
        ),
      ),
    );
  }

  static const _title = TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.35);

  List<Widget> _choose(BuildContext context) {
    final p = context.palette;
    return [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('${personName(_base)},', style: _title),
      ),
      const KeepAllText('같은 이름이 있어요', textAlign: TextAlign.center, style: _title),
      const SizedBox(height: 6),
      KeepAllText(
        _problem ?? '어느 쪽이세요?',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 16,
          color: _problem == null ? p.inkSoft : p.danger,
          fontWeight: _problem == null ? null : FontWeight.w600,
        ),
      ),
      const SizedBox(height: 18),
      LetterGrid(
        strong: true,
        cells: [
          for (final l in letterChoices(_used))
            (
              name: '$_base$l',
              note: _used.contains(l) ? '이미 있어요' : null,
              selected: false,
              onTap: _used.contains(l) ? null : () => _choosing(l),
            ),
        ],
      ),
    ];
  }

  List<Widget> _sure(BuildContext context, String name) {
    const text = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
    return [
      // 이름이 길거나 글자가 커도 한 줄로
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          name,
          style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.3, color: context.palette.primary),
        ),
      ),
      const KeepAllText('맞으세요?', textAlign: TextAlign.center, style: _title),
      const SizedBox(height: 18),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), textStyle: text),
        onPressed: _tap(_save),
        child: _saving
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            : const KeepAllText('맞아요'),
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(60), textStyle: text),
        onPressed: _tap(() => setState(() => _letter = null)),
        child: const KeepAllText('다시 고르기'),
      ),
    ];
  }
}
