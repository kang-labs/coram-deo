// 기록요령 시트: 반에 있는 항목의 카드와 줄만, 따로 적은 글만 '우리 반 안내'로, 견본은 안 눌려요
import 'dart:async';

import 'package:coram_deo/app/text/keep_all.dart';
import 'package:coram_deo/app/theme.dart';
import 'package:coram_deo/app/widgets.dart';
import 'package:coram_deo/core/models/course.dart';
import 'package:coram_deo/core/models/course_defaults.dart';
import 'package:coram_deo/features/course/logic/course_providers.dart';
import 'package:coram_deo/features/settings/logic/guide_content.dart';
import 'package:coram_deo/features/settings/ui/guide_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/fake_course.dart';
import 'helpers/kr_finders.dart';

const _sasayu = '사유가 있으면 사유를 적어요';
const _prep = '(5절 이상은 첫 절·끝 절)';
const _pray = '기도는 1시간 한 날';
const _dawn = '모자라면 1회마다 −1';
const _abs = '결석 3회면 과락,';
const _score = '강사 특별과제 점수를 적어요';

Future<void> _open(WidgetTester tester, Stream<Course?> course, {bool settle = true}) async {
  tester.view.physicalSize = const Size(400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [currentCourseProvider.overrideWith((ref) => course)],
      child: MaterialApp(
        theme: AppTheme.of(AppThemeId.fallback),
        home: Builder(
          builder: (context) => TextButton(onPressed: () => showGuideSheet(context), child: const Text('열기')),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> _openItems(WidgetTester tester, Set<String> ids, {String guide = defaultGuide}) => _open(
  tester,
  Stream.value(fakeCourse().copyWith(items: defaultItems.where((i) => ids.contains(i.id)).toList(), guide: guide)),
);

/// 카드 제목과 줄 (견본 단추 글은 빼고)
Finder _text(String s) => find.byWidgetPredicate((w) => w is KeepAllText && w.data == s);

void _shows(List<String> yes, List<String> no) {
  for (final s in yes) {
    expect(_text(s), findsOneWidget, reason: s);
  }
  for (final s in no) {
    expect(_text(s), findsNothing, reason: s);
  }
}

void main() {
  testWidgets('기본 반: 카드 네 개와 줄, 안내 상자는 없어요', (tester) async {
    await _open(tester, Stream.value(fakeCourse()));
    _shows(['기록요령', '출석', '체크', '요일', '점수', _abs, _sasayu, _prep, _pray, '새벽기도는 주 3회,', _dawn, _score], ['우리 반 안내']);
    expect(findKr('5/7'), findsOneWidget);
    expect(findKr('+5'), findsOneWidget);
    expect(findKr('사유'), findsOneWidget);
  });

  testWidgets('반을 안 골랐으면 기본 항목으로', (tester) async {
    await _open(tester, Stream.value(null));
    _shows(['출석', '체크', '요일', '점수', _pray, _dawn], ['우리 반 안내']);
  });

  testWidgets('반을 읽는 중이면 돌아가는 표시', (tester) async {
    final course = StreamController<Course?>();
    addTearDown(course.close);
    await _open(tester, course.stream, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_text('체크'), findsNothing);
  });

  testWidgets('새벽기도·특별과제·교재예습이 없으면 그 줄과 카드는 빠져요', (tester) async {
    await _openItems(tester, {'attend', 'prayer', 'cell'});
    _shows(['출석', '체크', '요일', _abs, _sasayu, _pray], ['점수', _score, _prep, _dawn, '새벽기도는 주 3회,']);
  });

  testWidgets('출석·요일 칸이 없는 반: 그 카드가 없어요', (tester) async {
    await _openItems(tester, {'cell', 'task'});
    _shows(['체크', '점수'], ['출석', '요일', _abs, _pray]);
  });

  testWidgets('○/X 칸만 있으면 사유 단추와 사유 줄이 없어요', (tester) async {
    await _openItems(tester, {'verse'});
    _shows(['체크'], [_sasayu]);
    expect(findKr('안 했어요'), findsOneWidget);
    expect(findKr('사유'), findsNothing);
  });

  test('· 사유를 안 받는 칸뿐이면 사유 줄이 없어요', () {
    final cards = guideCards(const [
      ItemDef(
        id: 'x',
        label: '과제',
        parts: [PartDef(id: 'main', label: '과제', type: PartType.mark, dotReason: false)],
      ),
    ]);
    expect(cards.single.lines, isEmpty);
  });

  test('기본 글 그대로거나 공백·CRLF만 다르면 안내가 없어요', () {
    expect(classNote(defaultGuide), isNull);
    expect(classNote('  ${defaultGuide.replaceAll('\n', ' \r\n')}\r\n\r\n'), isNull);
    expect(classNote(''), isNull);
    expect(classNote(' \n '), isNull);
  });

  test('덧붙인 줄만 보여요 (CRLF도)', () {
    expect(classNote('$defaultGuide\n\n- 추가\n'), '- 추가');
    expect(classNote('$defaultGuide\n- 추가'.replaceAll('\n', '\r\n')), '- 추가');
  });

  test('고친 줄은 그 줄 전체가 보여요', () {
    final changed = defaultGuide.replaceFirst('하루 1시간', '하루 30분');
    expect(classNote(changed), "- 기도: 한 시간만큼 기록 / 하루 30분, 일주일간 7시간 했으면 '7'이라고 표시");
  });

  test('기본 줄을 지우기만 하면 안내가 없어요', () {
    expect(classNote(defaultGuide.split('\n').skip(2).join('\n')), isNull);
  });

  test('새로 쓴 글은 빈 줄 묶음까지 그대로, 맨 앞뒤 빈 줄만 빼요', () {
    const own = '- 첫째\n  - 들여쓴 줄\n\n\n- 둘째';
    expect(classNote('\n\n$own\n\n'), own);
  });

  test('사이의 기본 줄이 빠져 빈 줄이 겹치면 하나로', () {
    final line = defaultGuide.split('\n').first;
    expect(classNote('가\n\n$line\n\n나'), '가\n\n나');
  });

  testWidgets('기본 글을 고친 규칙의 문장만 카드에서 빠져요', (tester) async {
    await _open(tester, Stream.value(fakeCourse().copyWith(guide: defaultGuide.replaceFirst('하루 1시간', '하루 30분'))));
    _shows([_abs, _prep, '새벽기도는 주 3회,', _dawn, '우리 반 안내'], [_pray]);
  });

  testWidgets('과락 줄을 지운 반은 출석 카드에 과락 문장이 없어요', (tester) async {
    final guide = defaultGuide.split('\n').where((l) => !l.startsWith(GuideRule.attend.prefix)).join('\r\n');
    await _open(tester, Stream.value(fakeCourse().copyWith(guide: guide)));
    _shows(['출석', _pray, _prep, _dawn], [_abs, '우리 반 안내']);
  });

  testWidgets('글을 비운 반은 모든 문장이 나와요', (tester) async {
    await _open(tester, Stream.value(fakeCourse().copyWith(guide: ' \n ')));
    _shows([_abs, _prep, _pray, _dawn], ['우리 반 안내']);
  });

  test('카드 문장과 기본 글의 줄이 맞아요', () {
    const facts = {
      GuideRule.attend: '결석 3회부터는 과락',
      GuideRule.prep: '5절 이상의 구절은 첫 구절, 마지막 구절',
      GuideRule.prayer: '하루 1시간',
      GuideRule.dawn: '주 3회 참석: 0, 2회 참석: −1',
    };
    expect(facts.keys, GuideRule.values);
    for (final rule in GuideRule.values) {
      final lines = defaultGuide.split('\n').where((l) => l.trim().startsWith(rule.prefix));
      expect(lines, hasLength(1), reason: rule.name);
      expect(rule.line, contains(facts[rule]), reason: rule.name);
    }
  });

  testWidgets('읽어 주는 글에는 줄바꿈용 글자가 없어요', (tester) async {
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: KeepAllText('저장·\u200B불러\u00A0오기')),
    );
    expect(tester.widget<Text>(find.byType(Text)).semanticsLabel, '저장·불러 오기');
  });

  testWidgets('따로 적은 글은 골라 복사할 수 있는 안내 상자로', (tester) async {
    await _openItems(tester, {'cell'}, guide: '필독서 나눔은 한 사람 3분씩');
    expect(_text('우리 반 안내'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '필독서 나눔은 한 사람 3분씩');
  });

  testWidgets('글이 비면 안내 상자가 없어요', (tester) async {
    await _openItems(tester, {'cell'}, guide: '');
    expect(_text('우리 반 안내'), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets('견본은 눌리지 않고, 카드는 낭독 항목 하나예요', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, Stream.value(fakeCourse()));
    final before = tester.widgetList<SelectPills<String>>(find.byType(SelectPills<String>)).map((w) => w.selected);
    expect(before, everyElement('o'));
    expect(find.text('지각').hitTestable(), findsNothing);
    expect(findKr('+5').hitTestable(), findsNothing);
    expect(find.text('수').hitTestable(), findsNothing);
    expect(find.bySemanticsLabel('지각'), findsNothing);
    final card = tester.getSemantics(find.bySemanticsLabel(RegExp('^출석')));
    expect(card.label, '출석. 출석, 지각, 결석 중에서 골라요. 결석 3회면 과락, 미리 반장에게');
    expect(card, matchesSemantics(label: card.label));
    handle.dispose();
  });
}
