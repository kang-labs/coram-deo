import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../../core/models/course.dart';
import '../../admin/ui/leaders_sheet.dart';
import '../../course/logic/course_providers.dart';
import '../data/roster_repository.dart';

/// 기록을 이으면 [from] 문서들이 없어지면서 비는 역할: '반장'·'총무'·'반장·총무', 없으면 ''.
/// 권한은 새 폰으로 넘어가지 않아서 양육국이 다시 정해요 ([RosterRepository.giveBack]).
String lostRoles(Course course, Iterable<Member> from) {
  final roles = {for (final m in from) course.leaderRole(m.uid, m.name)};
  return [
    for (final r in const ['반장', '총무'])
      if (roles.contains(r)) r,
  ].join('·');
}

/// 받침에 맞는 조사 ('반장은'·'총무는')
String _josa(String role, String afterFinal, String afterVowel) =>
    '$role${(role.codeUnitAt(role.length - 1) - 0xAC00) % 28 == 0 ? afterVowel : afterFinal}';

/// 기록을 잇기 전 확인 창의 본문. [first]는 가장 먼저 확인할 것.
String linkWarning(String first, String roles) =>
    [first, if (roles.isNotEmpty) '${_josa(roles, '은', '는')} 다시 정해야 해요.', '되돌릴 수 없어요.'].join('\n');

/// 기록을 이은 뒤 알림. 역할이 비었으면 [navigator] 화면에서 바로 정할 수 있는 단추도 보여요.
/// 그사이 화면이나 창이 닫혀도 되게 [navigator]·[messenger]는 미리 받아 둔 것을 써요.
void showLinked(
  ScaffoldMessengerState messenger,
  NavigatorState navigator, {
  required String done,
  required Course course,
  required List<Member> from,
}) {
  if (!messenger.mounted || !navigator.mounted) return;
  final roles = lostRoles(course, from);
  if (roles.isEmpty) {
    messenger.showSnackBar(SnackBar(content: KeepAllText(done)));
    return;
  }
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  messenger.showSnackBar(
    actionSnackBar(
      navigator.context,
      '$done\n${_josa(roles, '을', '를')} 다시 정해 주세요.',
      label: '정하기',
      onPressed: () {
        if (!navigator.mounted) return;
        // 이미 다른 사람을 정해 뒀을 수 있어서 지금 반 정보로 열어요
        final now = (container.read(allCoursesProvider).valueOrNull ?? const <Course>[])
            .where((c) => c.id == course.id)
            .firstOrNull;
        showLeadersSheet(navigator.context, _without(now ?? course, from));
      },
    ),
  );
}

/// 반 정보가 아직 옛것이어도 없어진 폰이 골라져 있지 않게
Course _without(Course c, List<Member> from) {
  final leaders = RosterRepository.leadersWithout(c, {for (final m in from) m.uid: m.name});
  return leaders == null ? c : Course.fromMap(c.id, {...c.toMap(), 'leaders': leaders});
}
