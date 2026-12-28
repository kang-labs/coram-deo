import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/dialogs.dart';
import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../roster/data/roster_repository.dart' show ScreenOutdated;
import '../../roster/logic/roster_providers.dart';
import '../../staff/logic/class_book.dart';

/// 창을 연 채로 서버 일을 해요. 못 하면 까닭을 창으로 알리고 false.
/// (아래 알림은 열린 창에 가려서 못 봐요)
Future<bool> tryInSheet(BuildContext context, Future<void> Function() work) async {
  final String problem;
  try {
    await work().timeout(const Duration(seconds: 15));
    return true;
  } catch (e) {
    debugPrint('양육국 일 실패: $e');
    problem = switch (e) {
      ScreenOutdated() => ScreenOutdated.message,
      FirebaseException(code: 'permission-denied') => '양육국 계정으로 로그인했는지 확인해 주세요.',
      _ => '인터넷 연결을 확인하고 다시 해 주세요.',
    };
  }
  if (context.mounted) {
    await showInfoDialog(context, title: '하지 못했어요', body: problem, keepWords: true);
  }
  return false;
}

/// 사람이 바뀐 반을 다시 읽어요
void refreshPeople(ProviderContainer container, String cid) => container
  ..invalidate(classDataProvider(cid))
  ..invalidate(freshDocsProvider(cid))
  ..invalidate(adminUsersProvider);

/// 창을 닫은 뒤 아래 알림. [undo]가 있으면 '실행 취소'가 보여요.
/// 앞 알림을 먼저 치워요: 줄을 서면 '실행 취소'가 방금 한 일이 아니라 그 앞의 일을 되돌려요.
void showDone(BuildContext context, ScaffoldMessengerState messenger, String text, {Future<void> Function()? undo}) {
  messenger.clearSnackBars();
  if (undo == null) {
    messenger.showSnackBar(SnackBar(content: KeepAllText(text)));
    return;
  }
  messenger.showSnackBar(
    actionSnackBar(
      context,
      text,
      label: '실행 취소',
      onPressed: () async {
        try {
          await undo();
        } catch (e) {
          debugPrint('실행 취소 실패: $e');
          if (messenger.mounted) {
            messenger.showSnackBar(const SnackBar(content: KeepAllText('되돌리지 못했어요. 인터넷 연결을 확인해 주세요.')));
          }
        }
      },
    ),
  );
}
