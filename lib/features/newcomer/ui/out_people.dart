import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../roster/logic/roster_providers.dart';
import '../../roster/ui/member_sheet.dart' show courseTitleOf;
import '../data/roll_repository.dart';
import '../logic/newcomer_providers.dart';
import 'person_row.dart';
import 'staff_action.dart';

/// 관리 > 사용자 관리에서 여는 '내보낸 사람' 창
Future<void> showOutPeopleSheet(BuildContext context) =>
    showAppSheet(context, scrollable: true, builder: (_) => const SheetPages(first: OutPeoplePage(alone: true)));

/// 내보낸 사람과 되돌리기. 되돌리면 새로 들어온 사람으로 돌아와요.
class OutPeoplePage extends ConsumerStatefulWidget {
  const OutPeoplePage({super.key, this.alone = false});

  /// 앞쪽 없이 바로 연 창 (돌아가는 화살표가 없어요)
  final bool alone;

  @override
  ConsumerState<OutPeoplePage> createState() => _OutPeoplePageState();
}

class _OutPeoplePageState extends ConsumerState<OutPeoplePage> {
  final _busy = <String>{};

  Future<void> _back(OutPerson who, int left) async {
    final repo = ref.read(adminRosterRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final pages = SheetPages.of(context);
    setState(() => _busy.add(who.uid));
    final ok = await tryInSheet(context, () => repo.readmit(who.uid));
    if (ok) refreshPeople(container, who.courseId);
    if (!mounted) return;
    setState(() => _busy.remove(who.uid));
    if (!ok || left > 0) return;
    if (widget.alone) {
      navigator.pop();
      showDone(navigator.context, messenger, '${personName(who.name)}을 되돌렸어요.');
    } else {
      pages.back();
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(outPeopleProvider);
    final people = async.valueOrNull ?? const <OutPerson>[];
    final offline = ref.watch(staffOfflineProvider).valueOrNull ?? false;
    final note = async.hasError
        ? '명단을 불러오지 못했어요. 잠시 뒤 다시 열어 주세요.'
        : async.isLoading
        ? '불러오는 중이에요.'
        : '내보낸 사람이 없어요.';
    return SheetBody(
      header: [
        SheetTitle(
          people.isEmpty ? '내보낸 사람' : '내보낸 사람 ${people.length}명',
          leading: widget.alone ? const SizedBox.shrink() : null,
        ),
      ],
      children: [
        if (people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: MutedText(note, keepWords: true, textAlign: TextAlign.center),
          )
        else
          PersonCard(
            rows: [
              for (final o in people)
                PersonRow(
                  key: ValueKey(o.uid),
                  name: o.name,
                  sub: courseTitleOf(ref, o.courseId),
                  action: OutlinedButton(
                    style: smallButton,
                    onPressed: offline || _busy.contains(o.uid) ? null : () => _back(o, people.length - 1),
                    child: const Text('되돌리기'),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
