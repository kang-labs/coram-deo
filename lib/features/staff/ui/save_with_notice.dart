import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';

import '../../../app/dialogs.dart';
import '../../../app/snacks.dart';
import '../../course/data/course_repository.dart';

/// 서버에 저장하고 결과를 알려요. 못 했으면 창으로, 인터넷이 없으면 나중에 올라간다고. 끝까지 했으면 true.
Future<bool> saveWithNotice(BuildContext context, Future<void> write, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final confirmed = await CourseRepository.confirmedWithin(write);
    messenger.showLatest(SnackBar(content: Text(confirmed ? done : '인터넷이 연결되면 올라가요.')));
    return true;
  } on FirebaseException catch (e) {
    if (context.mounted) {
      await showInfoDialog(
        context,
        title: '저장하지 못했어요',
        body: e.code == 'permission-denied' ? '이 일을 할 권한이 없어요. 양육국장에게 확인해 주세요.' : '인터넷 연결을 확인하고 다시 해 주세요. (${e.code})',
      );
    }
    return false;
  }
}
