import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/sheets.dart';
import '../../../app/widgets.dart';
import '../data/staff_repository.dart';
import '../logic/staff_providers.dart';
import 'save_with_notice.dart';

/// 양육국 등록 (국장·관리자만): 구글로 로그인하고 기다리는 사람을 국원·국장으로 정하거나 빼요
class StaffMembersScreen extends ConsumerWidget {
  const StaffMembersScreen({super.key});

  Future<void> _set(BuildContext context, WidgetRef ref, StaffEntry e, StaffRole role) async {
    final ok = await showConfirmDialog(
      context,
      title: '${e.name} 님을 ${role.label}으로 정할까요?',
      body:
          '${e.email}\n모든 반의 기록을 보고 고칠 수 있어요.'
          '${role == StaffRole.director ? ' 다른 양육국 사람을 등록하고 뺄 수도 있어요.' : ''}',
      ok: '정하기',
    );
    if (!ok || !context.mounted) return;
    await saveWithNotice(
      context,
      ref.read(staffRepositoryProvider).save(e, role),
      '${e.name} 님을 ${role.label}으로 정했어요.',
    );
  }

  /// 기다리는 사람은 목록에서 지우고, 등록한 사람은 양육국에서 빼요
  Future<void> _remove(BuildContext context, WidgetRef ref, StaffEntry e) async {
    final waiting = e.role == null;
    final ok = await showConfirmDialog(
      context,
      title: waiting ? '${e.name} 님을 목록에서 지울까요?' : '${e.name} 님을 양육국에서 뺄까요?',
      body: waiting ? '그 사람이 다시 로그인하면 또 나와요.' : '바로 다른 반을 볼 수 없게 돼요. 본인 체크 기록은 그대로예요.',
      ok: waiting ? '지우기' : '빼기',
    );
    if (!ok || !context.mounted) return;
    final repo = ref.read(staffRepositoryProvider);
    await saveWithNotice(
      context,
      waiting ? repo.rejectRequest(e.uid) : repo.remove(e.uid),
      waiting ? '목록에서 지웠어요.' : '${e.name} 님을 양육국에서 뺐어요.',
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, StaffEntry e) async {
    final other = StaffRole.values.firstWhere((r) => r != e.role);
    final change = await showAppSheet<bool>(
      context,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 0, AppLayout.sidePadding, 16),
        children: [
          Text(e.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          MutedText('${e.role!.label}, ${e.email}'),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(sheet, true), child: Text('${other.label}으로 바꾸기')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.pop(sheet, false), child: const Text('양육국에서 빼기')),
        ],
      ),
    );
    if (change == null || !context.mounted) return;
    await (change ? _set(context, ref, e, other) : _remove(context, ref, e));
  }

  Widget _waiting(BuildContext context, WidgetRef ref, StaffEntry e) => SoftCard(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(e.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: '${e.name} 님을 목록에서 지우기',
              onPressed: () => _remove(context, ref, e),
              icon: const Icon(LucideIcons.x, size: 20),
            ),
          ],
        ),
        MutedText(e.email, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () => _set(context, ref, e, StaffRole.member),
                  child: const FittedBox(child: Text('양육국원으로')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _set(context, ref, e, StaffRole.director),
                  child: const FittedBox(child: Text('양육국장으로')),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _member(BuildContext context, WidgetRef ref, StaffEntry e) => SoftCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    onTap: () => _edit(context, ref, e),
    child: Row(
      children: [
        IconBubble(icon: e.role == StaffRole.director ? LucideIcons.crown : LucideIcons.user, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              MutedText('${e.role!.label}, ${e.email}', style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
        Icon(LucideIcons.chevronRight, color: context.palette.hint),
      ],
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffListProvider);
    final requests = ref.watch(staffRequestsProvider);
    final waiting = requests.valueOrNull, list = staff.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('양육국 등록')),
      body: staff.hasError || requests.hasError
          ? EmptyState(
              icon: LucideIcons.cloudOff,
              title: '양육국 명단을 못 불러왔어요',
              message: '인터넷 연결을 확인해 주세요. 양육국장만 볼 수 있어요.',
              action: OutlinedButton(
                onPressed: () {
                  ref.invalidate(staffListProvider);
                  ref.invalidate(staffRequestsProvider);
                },
                child: const Text('다시 불러오기'),
              ),
            )
          : waiting == null || list == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: AppLayout.listPadding(context),
              children: [
                const SheetLabel('기다리는 사람'),
                if (waiting.isEmpty) const MutedText('기다리는 사람이 없어요. 양육국 사람이 앱의 설정 > 양육국 로그인에서 구글로 로그인하면 여기에 나와요.'),
                for (final e in waiting)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: _waiting(context, ref, e)),
                const SheetLabel('등록한 사람', top: 16),
                if (list.isEmpty) const MutedText('아직 등록한 사람이 없어요.'),
                for (final e in list)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: _member(context, ref, e)),
              ],
            ),
    );
  }
}
