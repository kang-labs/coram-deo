import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/layout.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/theme.dart';
import '../../../app/widgets.dart';
import '../../../core/dates.dart';
import '../../../core/models/course.dart';
import '../../admin/logic/admin_providers.dart';
import '../../admin/ui/admin_screen.dart';
import '../../course/data/semester_state.dart';
import '../../course/logic/course_providers.dart';
import '../../export/data/share_excel.dart';
import '../../feedback/logic/feedback_providers.dart';
import '../../feedback/ui/feedback_screens.dart';
import '../../home/logic/home_providers.dart';
import '../../newcomer/ui/newcomer_sheet.dart';
import '../../not_applicable/logic/na_providers.dart';
import '../../not_applicable/ui/na_card.dart';
import '../../notice/ui/notice_screens.dart';
import '../../roster/ui/roster_tab.dart';
import '../../roster/ui/users_screen.dart';
import '../../score/ui/template_screens.dart';
import '../../week/logic/week_math.dart';
import '../../week/logic/week_providers.dart';
import '../logic/class_book.dart';
import '../logic/staff_providers.dart';
import 'staff_login_screen.dart';
import 'staff_members_screen.dart';

/// 양육국 탭 안의 보기
enum StaffView {
  classes('반 현황'),
  manage('관리');

  const StaffView(this.label);

  final String label;
}

/// 양육국 탭: 지금 학기 모든 반 현황과 관리 메뉴
class StaffTab extends ConsumerStatefulWidget {
  const StaffTab({super.key});

  @override
  ConsumerState<StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends ConsumerState<StaffTab> {
  /// 고른 주차(1부터). null이면 반마다 오늘 주(반마다 시작한 날이 달라요).
  int? _week;

  StaffView _view = StaffView.classes;

  /// 탭을 처음 열기 전에는 서버를 읽지 않아요 (하단 탭은 모두 미리 만들어져요)
  bool _opened = false;

  Future<void> _refresh() {
    ref
      ..invalidate(templatesProvider)
      ..invalidate(classDataProvider);
    return ref.refresh(classBooksProvider.future);
  }

  final _scroll = ScrollController();
  final _naCard = GlobalKey();

  /// 이때까지 '해당 없는 항목' 카드가 아래 알림에 가리지 않게 목록을 밀어요 (저장한 값이 돌아오면 카드가 길어져서)
  DateTime? _revealUntil;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _naSaved(int? week) {
    setState(() => _week = week ?? _week);
    _revealUntil = DateTime.now().add(const Duration(seconds: 3));
    _revealNaCard();
  }

  /// 알림이 카드를 가리면 가린 만큼만 밀어요 (가로 모드)
  void _revealNaCard() {
    if (_revealUntil?.isBefore(DateTime.now()) ?? true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _naCard.currentContext?.findRenderObject() as RenderBox?;
      if (!mounted || card == null || !_scroll.hasClients) return;
      final list = _scroll.position.context.storageContext.findRenderObject()! as RenderBox;
      final top = card.localToGlobal(Offset.zero, ancestor: list).dy;
      // 아래 알림 한 줄과 그 둘레 여백
      final snack = MediaQuery.textScalerOf(context).scale(20) + 48;
      final hidden = top + card.size.height + snack - list.size.height;
      final move = hidden < top ? hidden : top;
      if (move <= 0) return;
      _scroll.animateTo(
        (_scroll.offset + move).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  /// 방학이면 훈련을 끝낸 날, 아니면 null. 끝낸 때를 아직 모르면(방금 끝냄) 오늘.
  DateTime? _endDay(SemesterState? semester, DateTime today) {
    if (semester == null || !semester.onVacation) return null;
    final at = semester.endedAt;
    if (at == null) return today;
    final day = koreanDate(at);
    return day.isAfter(today) ? today : day;
  }

  /// [c]에서 볼 수 있는 마지막 주(1부터). 방학([end])이면 끝낸 날까지 훈련한 마지막 주라, 하지 않은 주는 안 보여요.
  static int _lastWeek(Course c, DateTime? end) =>
      end == null || c.weeks.isEmpty ? c.weeks.length : lastHeldWeekIndex(c.weeks, end)! + 1;

  /// 반마다 보여 줄 주차. 고른 주가 없으면 훈련 중에는 오늘 주, 방학에는 마지막 주.
  /// 반마다 길이가 달라서, 짧은 반은 자기 마지막 주에 머물러요.
  int _weekOf(Course c, DateTime today, DateTime? end) {
    final last = _lastWeek(c, end);
    if (last == 0) return 0;
    final shown = _week ?? (end == null ? (currentWeekIndex(c.classDates, today) ?? 0) + 1 : last);
    return shown.clamp(1, last);
  }

  @override
  Widget build(BuildContext context) {
    _opened = _opened || ref.watch(homeTabProvider) == HomeTab.staff;
    if (!_opened) return const SizedBox.shrink();
    final async = ref.watch(classBooksProvider);
    ref.listen(naBoardProvider, (_, _) => _revealNaCard());
    final today = ref.watch(todayProvider);
    final books = async.valueOrNull;
    final end = _endDay(ref.watch(staffSemesterProvider), today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 8, AppLayout.sidePadding, 4),
          child: SelectPills<StaffView>(
            options: SelectPills.simple({for (final v in StaffView.values) v: v.label}),
            selected: _view,
            onSelected: (v) => setState(() => _view = v ?? _view),
          ),
        ),
        Expanded(child: _view == StaffView.classes ? _classes(async, books, today, end) : _manage(books)),
      ],
    );
  }

  Widget _manage(List<ClassBook>? books) {
    final email = ref.watch(authStateProvider).valueOrNull?.email ?? '';
    return ListView(
      padding: AppLayout.listPadding(context),
      children: [
        _menu(
          LucideIcons.userCog,
          '사용자 관리',
          '반 옮기기, 새 폰 이어 주기',
          () => _open(const UsersScreen()),
          books?.fold<int>(0, (n, b) => n + b.sameNames) ?? 0,
        ),
        _menu(LucideIcons.calendarCog, '반과 학기', '새 학기, 날짜, 반 추가', () => _open(const AdminScreen())),
        _menu(LucideIcons.layers, '과정 틀', '항목과 배점', () => _open(const TemplatesScreen())),
        if (ref.watch(isDirectorProvider))
          _menu(
            LucideIcons.userPlus,
            '양육국 등록',
            '국장에게만 보여요',
            () => _open(const StaffMembersScreen()),
            ref.watch(staffRequestsProvider).valueOrNull?.length ?? 0,
          ),
        if (ref.watch(isAdminProvider))
          _menu(
            LucideIcons.messageSquare,
            '받은 피드백',
            '나에게만 보여요',
            () => _open(const FeedbackListScreen()),
            ref.watch(newFeedbackProvider),
          ),
        _menu(LucideIcons.logIn, '로그인한 구글 계정', email, () => _open(const StaffLoginScreen())),
      ],
    );
  }

  Widget _classes(AsyncValue<List<ClassBook>> async, List<ClassBook>? books, DateTime today, DateTime? end) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        controller: _scroll,
        padding: AppLayout.listPadding(context),
        children: [
          const NewcomerCard(),
          if (end != null) _vacationCard(),
          if (books != null && books.isNotEmpty) ...[
            _weekHeader(books, today, end),
            const SizedBox(height: 8),
            // 방학에는 정할 것이 없어요
            if (end == null)
              KeyedSubtree(
                key: _naCard,
                child: NaCard(week: _week, fallback: [for (final b in books) b.course], onSaved: _naSaved),
              ),
            for (final b in books)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ClassCard(
                  book: b,
                  week: _weekOf(b.course, today, end),
                  today: today,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AdminRosterScreen(course: b.course, week: _weekOf(b.course, today, end)),
                      ),
                    );
                    // 고치고 돌아오면 그 반 현황만 새로
                    if (mounted) ref.invalidate(classDataProvider(b.course.id));
                  },
                ),
              ),
          ] else if (async.isLoading) ...[
            if (end == null) const NaCardLoading(),
            const _LoadingCards(),
          ] else if (async.hasError)
            EmptyState(
              icon: LucideIcons.cloudOff,
              title: '반 현황을 못 불러왔어요',
              message: '인터넷 연결을 확인하고 다시 불러와 주세요.',
              keepWords: true,
              action: OutlinedButton(onPressed: _refresh, child: const Text('다시 불러오기')),
            )
          else
            const EmptyState(
              icon: LucideIcons.users,
              title: '지금 학기 반이 없어요',
              message: '관리 > 반과 학기에서 반을 추가해 주세요.',
              keepWords: true,
            ),
          if (async.hasError && books != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: MutedText('새로 불러오지 못해서 전에 받은 현황을 보여 주고 있어요.', keepWords: true, style: TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 8),
          FitPair.equal(
            first: FilledButton.icon(
              onPressed: () => _open(const NoticeWriteScreen()),
              icon: const Icon(LucideIcons.megaphone),
              label: const KeepAllText('공지 보내기'),
            ),
            second: OutlinedButton.icon(
              onPressed: books == null || books.isEmpty ? null : () => shareAllExcel(context, books, today),
              icon: const Icon(LucideIcons.share2),
              label: const KeepAllText('전체 엑셀'),
            ),
          ),
        ],
      ),
    );
  }

  /// 방학 알림 한 줄. 누르면 다시 열거나 새 학기를 시작하는 '반과 학기'로.
  Widget _vacationCard() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => _open(const AdminScreen()),
      child: Row(
        children: [
          const IconBubble(icon: LucideIcons.calendarCheck, tone: Tone.warm, size: 36),
          const SizedBox(width: 12),
          const Expanded(
            child: KeepAllText('지금은 방학이에요', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          Icon(LucideIcons.chevronRight, color: context.palette.hint),
        ],
      ),
    ),
  );

  Widget _weekHeader(List<ClassBook> books, DateTime today, DateTime? end) {
    final last = books.map((b) => _lastWeek(b.course, end)).reduce((a, b) => a > b ? a : b);
    // 지금 보고 있는 가장 늦은 주에서 앞뒤로 움직여요
    final now = books.map((b) => _weekOf(b.course, today, end)).reduce((a, b) => a > b ? a : b);
    final title = KeepAllText(
      _week == null && end == null ? '이번 주 훈련 현황' : '$now주차 훈련 현황',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    );
    return Row(
      children: [
        IconButton(
          tooltip: '지난 주',
          onPressed: now > 1 ? () => setState(() => _week = now - 1) : null,
          icon: const Icon(LucideIcons.chevronLeft, size: 32),
        ),
        Expanded(
          // 방학에는 돌아갈 '이번 주'가 없어요
          child: _week != null && end == null
              // 좁으면 '이번 주로'를 제목 아래에
              ? FitPair.trailing(
                  stackedAlignment: Alignment.center,
                  trailing: TextButton(
                    onPressed: () => setState(() => _week = null),
                    child: const KeepAllText('이번 주로'),
                  ),
                  child: title,
                )
              : title,
        ),
        IconButton(
          tooltip: '다음 주',
          onPressed: now < last ? () => setState(() => _week = now + 1) : null,
          icon: const Icon(LucideIcons.chevronRight, size: 32),
        ),
      ],
    );
  }

  Widget _menu(IconData icon, String title, String subtitle, VoidCallback onTap, [int badge = 0]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          IconBubble(icon: icon, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeepAllText(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                MutedText(subtitle, keepWords: true, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          if (badge > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Badge(label: Text('$badge'), largeSize: 20),
            ),
          Icon(LucideIcons.chevronRight, color: context.palette.hint),
        ],
      ),
    ),
  );
}

/// 반 하나의 그 주 현황: 반 이름, 사람 수, 출석 수, 검토 상태
class ClassCard extends StatelessWidget {
  const ClassCard({super.key, required this.book, required this.week, required this.today, required this.onTap});

  final ClassBook book;

  /// 주차(1부터). 일정표가 없는 반은 0.
  final int week;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (:course, :members, :scores) = book;
    final a = week == 0 ? null : attendance(course, members, week);
    final review = week == 0 || members.isEmpty ? null : ReviewState.of(scores.reviews[week], book.totals(week, today));
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 글자를 크게 키워 반 이름이 안 들어가면 배지·인원이 아랫줄로
          FitPair.trailing(
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (review != null)
                  TinyBadge(
                    review.label,
                    tone: switch (review) {
                      ReviewState.none => Tone.neutral,
                      ReviewState.done => Tone.success,
                      ReviewState.changed => Tone.warm,
                    },
                  ),
                const SizedBox(width: 6),
                MutedText('${members.length}명'),
                Icon(LucideIcons.chevronRight, color: context.palette.hint),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeepAllText(course.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                if (course.groupTitle.isNotEmpty)
                  MutedText(course.groupTitle, keepWords: true, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (members.isEmpty)
            const MutedText('아직 이 반을 고른 사람이 없어요', keepWords: true, style: TextStyle(fontSize: 13))
          else if (a == null)
            const MutedText('출석 칸이 없는 반이에요', keepWords: true, style: TextStyle(fontSize: 13))
          else if (attendanceIsNa(course, week))
            const NaLabel()
          else
            CountRow([('출석', a.o), ('지각', a.late), ('결석', a.x), ('미입력', a.blank)]),
          if (book.sameNames > 0) ...[
            const SizedBox(height: 8),
            MutedText(
              '같은 이름이 둘 이상이에요 (${book.sameNames}명). 관리 > 사용자 관리에서 확인해 주세요.',
              keepWords: true,
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

/// 불러오는 동안 반 카드 자리
class _LoadingCards extends StatelessWidget {
  const _LoadingCards();

  @override
  Widget build(BuildContext context) => Semantics(
    label: '반 현황을 불러오는 중',
    child: Column(
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            height: 118,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: context.palette.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius),
            ),
          ),
      ],
    ),
  );
}
