import 'package:excel/excel.dart';

import '../../../core/models/course.dart';
import '../../../core/models/course_items.dart';
import '../../record/logic/part_display.dart';
import '../../roster/data/roster_repository.dart';
import '../../roster/ui/fix_sheet.dart' show cellText;
import '../../staff/logic/class_book.dart';

/// 시트 이름: 엑셀이 못 쓰는 글자를 빼고 31자까지, 겹치면 뒤에 번호
String sheetName(String name, Set<String> used) {
  final clean = name.replaceAll(RegExp(r"[\[\]:*?/\\']"), ' ').trim();
  final base = clean.isEmpty ? '반' : clean;
  for (var n = 1; ; n++) {
    final suffix = n == 1 ? '' : ' $n';
    final max = 31 - suffix.length;
    final s = '${base.length > max ? base.substring(0, max) : base}$suffix';
    if (used.add(s.toLowerCase())) return s;
  }
}

CellValue _text(String s) => TextCellValue(s);

void _addSheet(Excel book, String name, List<List<CellValue?>> rows) {
  final sheet = book[name];
  rows.forEach(sheet.appendRow);
  final header = CellStyle(bold: true, horizontalAlign: HorizontalAlign.Center);
  for (var c = 0; c < rows.first.length; c++) {
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).cellStyle = header;
  }
  sheet.setColumnWidth(0, 14);
}

/// 합계 시트: 사람 × 주차 총점, 누적
List<List<CellValue?>> _summary(ClassBook b, DateTime today) {
  final weeks = [for (var w = 1; w <= b.course.weeks.length; w++) w];
  return [
    [_text('이름'), _text('역할'), for (final w in weeks) _text('$w주'), _text('누적')],
    for (final (:member, :role) in rosterOrder(b.members, b.course))
      [
        _text(member.name),
        _text(role ?? ''),
        for (final w in weeks) IntCellValue(b.total(member, w, today)),
        IntCellValue(b.sum(member, today)),
      ],
  ];
}

/// 한 주 시트: 사람 × 항목, 총점, 총점을 바꾼 사람
List<List<CellValue?>> _week(ClassBook b, int week, DateTime today) {
  final c = b.course;
  final started = weekCountsZero(c.weeks[week - 1], today);
  final cols = [
    for (final i in c.items)
      for (final p in i.parts) (i, p),
  ];
  CellValue? cell(Member m, ItemDef i, PartDef p) {
    final value = m.shownIn(c).value(week, i.id, p.id);
    final text = cellText(p, value, started: started);
    final number = int.tryParse(text);
    if (number != null) return IntCellValue(number);
    final note = m.shownIn(c).note(week, i.id, p.id);
    return _text(note == null ? text : '$text ($note)');
  }

  return [
    [_text('이름'), for (final (i, p) in cols) _text(partTitle(i, p)), _text('총점'), _text('총점 바꾼 사람')],
    for (final (:member, role: _) in rosterOrder(b.members, c))
      [
        _text(member.name),
        for (final (i, p) in cols) cell(member, i, p),
        IntCellValue(b.total(member, week, today)),
        _text(b.change(member, week)?.by ?? ''),
      ],
  ];
}

List<int> _encode(void Function(Excel book) build) {
  final book = Excel.createExcel();
  final first = book.getDefaultSheet();
  build(book);
  if (first != null) book.delete(first);
  return book.encode()!;
}

/// 반 하나: 합계 + 주차마다 한 시트
List<int> buildCourseExcel(ClassBook b, DateTime today) => _encode((book) {
  _addSheet(book, '합계', _summary(b, today));
  for (var w = 1; w <= b.course.weeks.length; w++) {
    _addSheet(book, '$w주차', _week(b, w, today));
  }
});

/// 지금 학기 전체: 반마다 합계 한 시트
List<int> buildAllExcel(List<ClassBook> books, DateTime today) => _encode((book) {
  final used = {'sheet1'};
  for (final b in books) {
    _addSheet(book, sheetName('${b.course.groupTitle} ${b.course.name}', used), _summary(b, today));
  }
});
