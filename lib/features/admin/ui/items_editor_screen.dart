import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../../core/models/course_defaults.dart';
import '../../../core/models/course_limits.dart';
import 'editor_field.dart';

/// 항목 편집 (이름, 순서, 종류, 칸, 항목 넣고 빼기). 고칠 때마다 [onChanged]로 앞 화면에 알리고, 저장은 앞 화면에서 해요.
/// 과정 틀과 반 편집이 같이 써요.
class ItemsEditorScreen extends StatefulWidget {
  const ItemsEditorScreen({
    super.key,
    required this.title,
    required this.initial,
    required this.onChanged,
    this.addNew = false,
  });

  final String title;
  final List<ItemDef> initial;
  final ValueChanged<List<ItemDef>> onChanged;

  /// 열자마자 맨 끝에 빈 항목을 넣어요
  final bool addNew;

  @override
  State<ItemsEditorScreen> createState() => _ItemsEditorScreenState();
}

class _ItemsEditorScreenState extends State<ItemsEditorScreen> {
  late List<ItemDef> items = [...widget.initial, if (widget.addNew) _newItem(widget.initial)];
  final _scroll = ScrollController();

  /// 목록을 통째로 바꿀 때 올려서, 입력 칸이 새 값으로 다시 만들어지게 해요
  int gen = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.addNew) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onChanged(items);
      // 목록이 길어서 끝 높이를 한 번에 몰라요. 몇 번 내려가면 맨 끝이에요.
      _toEnd(4);
    });
  }

  void _toEnd(int times) {
    if (times == 0 || !_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(times - 1));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static ItemDef _newItem(List<ItemDef> items) => ItemDef(
    id: newItemId(items.map((e) => e.id)),
    label: '',
    parts: [PartDef(id: newPartId(const []), label: '', type: PartType.mark)],
  );

  void _set(List<ItemDef> next, {bool regenerate = false}) {
    setState(() {
      items = next;
      if (regenerate) gen++;
    });
    widget.onChanged(next);
  }

  void _setItem(int i, ItemDef item, {bool regenerate = false}) => _set([...items]..[i] = item, regenerate: regenerate);

  void _setPart(int i, int k, PartDef part, {bool regenerate = false}) =>
      _setItem(i, items[i].copyWith(parts: [...items[i].parts]..[k] = part), regenerate: regenerate);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: _list(context),
  );

  Widget _list(BuildContext context) {
    return ReorderableListView.builder(
      scrollController: _scroll,
      padding: AppLayout.listPadding(context, top: 16, bottom: 32),
      buildDefaultDragHandles: false,
      header: const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: MutedText('왼쪽 손잡이를 끌어 순서를 바꿔요. 다 고쳤으면 뒤로 가서 저장을 눌러 주세요.', style: TextStyle(fontSize: 13)),
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: OutlinedButton.icon(
          onPressed: items.length >= CourseLimits.items ? null : () => _set([...items, _newItem(items)]),
          icon: const Icon(LucideIcons.plus),
          label: const Text('항목 추가'),
        ),
      ),
      itemCount: items.length,
      onReorderItem: (from, to) {
        final list = [...items];
        list.insert(to, list.removeAt(from));
        _set(list);
      },
      itemBuilder: (context, i) {
        final item = items[i];
        final typeOptions = {for (final t in PartType.values) t: t.label};
        return Padding(
          key: ValueKey(item.id),
          padding: const EdgeInsets.only(bottom: 12),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: const Padding(padding: EdgeInsets.all(10), child: Icon(LucideIcons.gripVertical)),
                    ),
                    Expanded(
                      child: editorField(
                        '${item.id}/label/$gen',
                        '항목 이름',
                        item.label,
                        (v) => _setItem(i, item.copyWith(label: v)),
                        maxLength: CourseLimits.itemLabel,
                      ),
                    ),
                    IconButton(
                      tooltip: '항목 지우기',
                      onPressed: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: '${item.label.isEmpty ? '이 항목' : item.label}을(를) 지울까요?',
                          body: '저장하면 사람들 화면에서 이 항목이 사라져요.',
                          ok: '지우기',
                        );
                        if (ok) _set([...items]..removeAt(i), regenerate: true);
                      },
                      icon: const Icon(LucideIcons.trash2),
                    ),
                  ],
                ),
                for (var k = 0; k < item.parts.length; k++)
                  Padding(
                    padding: const EdgeInsets.only(left: 44),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 칸 이름 아래에 종류를 둬요 (좁은 화면에서도 넘치지 않게)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              editorField(
                                '${item.id}/${item.parts[k].id}/$gen',
                                '칸 ${k + 1} 이름',
                                item.parts[k].label,
                                (v) => _setPart(i, k, item.parts[k].copyWith(label: v)),
                                maxLength: CourseLimits.partLabel,
                              ),
                              AppDropdown<PartType>(
                                expand: true,
                                options: typeOptions,
                                value: item.parts[k].type,
                                onChanged: (t) => _setPart(i, k, item.parts[k].copyWith(type: t)),
                              ),
                              // '사유 있음'이 있는 칸(mark)만
                              if (item.parts[k].type == PartType.mark)
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title: const Text('사유 있음을 고를 때 사유 받기'),
                                  value: item.parts[k].dotReason,
                                  onChanged: (v) => _setPart(i, k, item.parts[k].copyWith(dotReason: v)),
                                ),
                              const SizedBox(height: 14),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '칸 지우기',
                          onPressed: item.parts.length > 1
                              ? () => _setItem(i, item.copyWith(parts: [...item.parts]..removeAt(k)), regenerate: true)
                              : null,
                          icon: const Icon(LucideIcons.circleMinus),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 36),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: item.parts.length >= CourseLimits.partsPerItem
                            ? null
                            : () => _setItem(
                                i,
                                item.copyWith(
                                  parts: [
                                    ...item.parts,
                                    PartDef(id: newPartId(item.parts.map((p) => p.id)), label: '', type: PartType.mark),
                                  ],
                                ),
                              ),
                        icon: const Icon(LucideIcons.plus, size: 18),
                        label: const Text('칸 추가'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'id: ${item.id}',
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: context.palette.inkSoft),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
