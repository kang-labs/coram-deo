import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 둘을 나란히 놓되, 낱말이 쪼개질 만큼 좁아지면(글자를 크게 키운 때) 둘째를 아랫줄로 내려요.
/// 들어가는지는 자식의 최소 폭(가장 긴 낱말)으로 판단하므로 글은 [KeepAllText]처럼 낱말로 묶어 주세요.
class FitPair extends MultiChildRenderObjectWidget {
  /// 같은 폭 두 칸 (버튼 두 개). 내려가면 둘 다 한 줄을 다 써요.
  FitPair.equal({super.key, required Widget first, required Widget second, this.gap = 10})
    : equal = true,
      stackedFill = true,
      stackedAlignment = Alignment.center,
      super(children: [first, second]);

  /// 첫째가 남는 폭을 다 쓰고 둘째는 제 폭만큼 오른쪽에. 내려가면 [stackedAlignment] 쪽에 붙고,
  /// [stackedFill]이면 한 줄을 다 써요.
  FitPair.trailing({
    super.key,
    required Widget child,
    required Widget trailing,
    this.gap = 0,
    this.stackedAlignment = Alignment.centerRight,
    this.stackedFill = false,
  }) : equal = false,
       super(children: [child, trailing]);

  final bool equal;
  final double gap;
  final Alignment stackedAlignment;
  final bool stackedFill;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFitPair(equal, gap, stackedAlignment, stackedFill);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderFitPair)
    ..equal = equal
    ..gap = gap
    ..stackedAlignment = stackedAlignment
    ..stackedFill = stackedFill;
}

class _PairData extends ContainerBoxParentData<RenderBox> {}

class _RenderFitPair extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _PairData>, RenderBoxContainerDefaultsMixin<RenderBox, _PairData> {
  _RenderFitPair(this._equal, this._gap, this._stackedAlignment, this._stackedFill);

  bool _equal;
  set equal(bool v) {
    if (v == _equal) return;
    _equal = v;
    markNeedsLayout();
  }

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  Alignment _stackedAlignment;
  set stackedAlignment(Alignment v) {
    if (v == _stackedAlignment) return;
    _stackedAlignment = v;
    markNeedsLayout();
  }

  bool _stackedFill;
  set stackedFill(bool v) {
    if (v == _stackedFill) return;
    _stackedFill = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PairData) child.parentData = _PairData();
  }

  /// (전체 크기, 첫째 자리, 둘째 자리)
  (Size, Offset, Offset) _layout(BoxConstraints constraints, ChildLayouter layout) {
    final a = firstChild!;
    final b = lastChild!;
    final width = constraints.maxWidth;
    final share = max(0.0, (width - _gap) / 2);
    final bWidth = _equal ? share : b.getMaxIntrinsicWidth(double.infinity);
    final aRoom = _equal ? share : max(0.0, width - _gap - bWidth);
    final sideBySide =
        a.getMinIntrinsicWidth(double.infinity) <= aRoom &&
        (_equal ? b.getMinIntrinsicWidth(double.infinity) <= share : bWidth <= width);

    if (sideBySide) {
      final bSize = layout(b, _equal ? BoxConstraints.tightFor(width: share) : const BoxConstraints());
      final aWidth = _equal ? share : max(0.0, width - _gap - bSize.width);
      final aSize = layout(a, BoxConstraints.tightFor(width: aWidth));
      final height = max(aSize.height, bSize.height);
      return (
        constraints.constrain(Size(width, height)),
        Offset(0, (height - aSize.height) / 2),
        Offset(aWidth + _gap, (height - bSize.height) / 2),
      );
    }
    final full = BoxConstraints.tightFor(width: width);
    final aSize = layout(a, full);
    final bSize = layout(b, _stackedFill ? full : BoxConstraints(maxWidth: width));
    return (
      constraints.constrain(Size(width, aSize.height + _gap + bSize.height)),
      Offset.zero,
      Offset((_stackedAlignment.x + 1) / 2 * (width - bSize.width), aSize.height + _gap),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layout(constraints, ChildLayoutHelper.dryLayoutChild).$1;

  @override
  void performLayout() {
    final (s, a, b) = _layout(constraints, ChildLayoutHelper.layoutChild);
    size = s;
    (firstChild!.parentData! as _PairData).offset = a;
    (lastChild!.parentData! as _PairData).offset = b;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
