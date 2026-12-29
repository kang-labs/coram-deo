import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'text/keep_all.dart';

/// 아래에서 올라오는 창. 휴대폰 하단 바(제스처·버튼)와 키보드에 가리지 않게 여백을 넣고,
/// 넓은 화면(폴드 펼침, 가로)에서는 가운데에 알맞은 폭으로 띄웁니다.
///
/// [scrollable]이면 화면 높이까지 커질 수 있습니다 (스크롤은 내용 쪽에서 둡니다).
/// [ownHandle]이면 손잡이를 내용이 직접 그려요. 끌어서 닫기는 PopScope를 거치지 않아서, 닫기 전에 물어야 하는 창에 써요.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollable = false,
  bool ownHandle = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollable,
    showDragHandle: !ownHandle,
    enableDrag: !ownHandle,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: sheetMaxWidth),
    builder: (context) {
      final child = builder(context);
      // 키보드가 올라오면 그만큼, 아니면 하단 바만큼 띄웁니다.
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(top: false, child: child),
      );
    },
  );
}

/// 시트·대화상자의 최대 폭
const sheetMaxWidth = 560.0;

/// 한 창 안에서 다음 쪽으로 넘어가고 돌아오기. 창 위에 창이 겹치지 않아요.
/// 안쪽 위젯이 `SheetPages.of(context).push(...)`로 넘기고, 뒤로 가기는 앞쪽부터 돌아가요.
class SheetPages extends StatefulWidget {
  const SheetPages({super.key, required this.first});

  final Widget first;

  static SheetPagesState of(BuildContext context) => context.findAncestorStateOfType<SheetPagesState>()!;

  @override
  State<SheetPages> createState() => SheetPagesState();
}

class SheetPagesState extends State<SheetPages> {
  final _pages = <Widget>[];

  void push(Widget page) => setState(() => _pages.add(page));

  void back() {
    if (mounted && _pages.isNotEmpty) setState(_pages.removeLast);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _pages.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) back();
    },
    // 앞쪽은 숨겨만 둬서, 돌아왔을 때 보던 상태가 그대로예요
    child: Stack(
      children: [
        for (final (i, page) in [widget.first, ..._pages].indexed)
          Offstage(
            key: ValueKey(i),
            offstage: i < _pages.length,
            child: ExcludeFocus(excluding: i < _pages.length, child: page),
          ),
      ],
    ),
  );
}

/// 창 제목 줄. [leading]이 없으면 [SheetPages]의 앞쪽으로 돌아가는 화살표가 나와요.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.leading});

  final String title;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(leading == null ? 8 : 20, 0, 20, 12),
    child: Row(
      children: [
        leading ??
            IconButton(tooltip: '뒤로', onPressed: SheetPages.of(context).back, icon: const Icon(LucideIcons.arrowLeft)),
        SizedBox(width: leading == null ? 4 : 12),
        Expanded(
          child: KeepAllText(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
}

/// 창 내용: 제목은 위에, 단추([footer])는 아래에 두고 가운데만 밀려요.
/// 낮은 화면(가로 모드)이나 아주 큰 글자에서는 모두 함께 밀려요.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.header, required this.children, this.footer = const []});

  final List<Widget> header;
  final List<Widget> children;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final fixed = MediaQuery.sizeOf(context).height / MediaQuery.textScalerOf(context).scale(1) >= 480;
    const side = EdgeInsets.symmetric(horizontal: 20);
    final foot = footer.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: footer),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fixed) ...header,
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.only(bottom: foot == null ? 20 : 0),
            children: [
              if (!fixed) ...header,
              for (final c in children) Padding(padding: side, child: c),
              if (!fixed) ?foot,
            ],
          ),
        ),
        if (fixed) ?foot,
      ],
    );
  }
}
