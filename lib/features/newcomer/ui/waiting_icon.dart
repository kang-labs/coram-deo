import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/phone_code.dart';
import '../../roster/logic/roster_providers.dart';
import '../logic/roll_providers.dart';

/// 양육국의 확인을 기다리는 폰에만 보이는 작은 느낌표. 누르면 말풍선으로 알려 줘요.
class WaitingIcon extends ConsumerWidget {
  const WaitingIcon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(waitingProvider).valueOrNull ?? false)) return const SizedBox.shrink();
    return Builder(
      builder: (context) => IconButton(
        tooltip: '출석부 안내',
        onPressed: () => _show(context, ref.read(memberUidProvider).valueOrNull),
        icon: Icon(LucideIcons.circleAlert, size: 20, color: context.palette.inkSoft),
      ),
    );
  }

  static void _show(BuildContext context, String? uid) {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(box.size.bottomCenter(Offset.zero));
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '닫기',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => _Bubble(at: at, uid: uid),
    );
  }
}

/// 느낌표 아래 작은 말풍선
class _Bubble extends StatelessWidget {
  const _Bubble({required this.at, required this.uid});

  /// 느낌표 단추의 아래 가운데
  final Offset at;
  final String? uid;

  static const _margin = 8.0, _arrow = 12.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = MediaQuery.sizeOf(context);
    final right = max(_margin, MediaQuery.paddingOf(context).right);
    final arrowRight = size.width - at.dx - right - _arrow / 2;
    final uid = this.uid;
    return Stack(
      children: [
        Positioned(
          top: at.dy - 2,
          right: right,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: min(320, size.width - _margin * 2)),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: _arrow / 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: p.softShadow),
                    child: Material(
                      color: p.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: p.line),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            KeepAllText(
                              '양육국이 확인하면 출석부에 올라가요',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.ink),
                            ),
                            if (uid != null)
                              MutedText(
                                '내 폰 코드 ${phoneCode(uid)}',
                                keepWords: true,
                                style: const TextStyle(fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 1,
                  right: arrowRight,
                  child: CustomPaint(size: const Size(_arrow, _arrow / 2 + 1), painter: _Arrow(p.surface, p.line)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 말풍선 꼬리 (위로 뾰족한 세모, 양옆만 테두리)
class _Arrow extends CustomPainter {
  const _Arrow(this.fill, this.line);

  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_Arrow old) => old.fill != fill || old.line != line;
}
