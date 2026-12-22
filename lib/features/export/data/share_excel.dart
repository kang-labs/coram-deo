import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/dialogs.dart';
import '../../../core/dates.dart';
import '../../staff/logic/class_book.dart';
import 'roster_excel.dart';

const _xlsx = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<void> shareCourseExcel(BuildContext context, ClassBook b, DateTime today) =>
    _share(context, b.course.fullTitle, today, () => buildCourseExcel(b, today));

Future<void> shareAllExcel(BuildContext context, List<ClassBook> books, DateTime today) =>
    _share(context, '양육훈련 전체', today, () => buildAllExcel(books, today));

/// 엑셀 파일을 만들어 폰 공유 창(카톡, 메일 등)을 열어요. 공유가 안 되는 브라우저는 파일로 내려받아요.
Future<void> _share(BuildContext context, String title, DateTime today, List<int> Function() build) async {
  final ok = await showConfirmDialog(
    context,
    title: '엑셀로 공유할까요?',
    body: '$title 출석부\n이름과 훈련 기록이 들어 있어요. 받는 사람을 꼭 확인해 주세요.',
    ok: '공유',
  );
  if (!ok || !context.mounted) return;
  // 파일 이름에 못 쓰는 글자는 빼요
  final name =
      '${title.replaceAll(RegExp(r'[\\/:*?"<>|·]'), ' ').replaceAll(RegExp(' +'), ' ')} 출석부 ${ymd(today)}.xlsx';
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(Uint8List.fromList(build()), mimeType: _xlsx, name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (e) {
    debugPrint('엑셀 공유 실패: $e');
    if (context.mounted) {
      await showInfoDialog(context, title: '공유하지 못했어요', body: '잠시 뒤 다시 해 주세요.');
    }
  }
}
