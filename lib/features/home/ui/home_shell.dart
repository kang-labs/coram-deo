import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/snacks.dart';
import '../../../app/text/keep_all.dart';
import '../../../app/widgets.dart';
import '../../../core/firebase_providers.dart';
import '../../../core/web_env.dart';
import '../../../core/models/course.dart';
import '../../admin/logic/admin_providers.dart';
import '../../course/logic/course_providers.dart';
import '../../course/ui/course_picker_screen.dart';
import '../../feedback/ui/feedback_screens.dart';
import '../../install/ui/install_guide.dart';
import '../../newcomer/logic/roll_providers.dart';
import '../../newcomer/ui/letter_dialog.dart';
import '../../newcomer/ui/waiting_icon.dart';
import '../../notice/data/notice_repository.dart';
import '../../notice/data/push_service.dart';
import '../../notice/logic/notice_providers.dart';
import '../../notice/ui/notice_screens.dart';
import '../../record/logic/record_providers.dart';
import '../../roster/logic/roster_providers.dart';
import '../../settings/ui/settings_screen.dart';
import '../../staff/logic/class_book.dart';
import '../../staff/logic/staff_providers.dart';
import '../../staff/ui/staff_tab.dart';
import '../../vacation/ui/vacation_view.dart';
import '../../week/logic/week_providers.dart';
import '../../week/ui/this_week_tab.dart';
import '../logic/home_providers.dart';
import 'record_tab.dart';

/// 하단 탭 하나 (이름, 아이콘, 화면). 반이 없으면 [needsCourse] 탭은 안내를, 방학이면 방학 화면을 보여요.
typedef _TabSpec = ({String label, IconData icon, bool needsCourse, Widget Function(Course?) build});

final _tabs = <HomeTab, _TabSpec>{
  HomeTab.week: (
    label: '이번 주',
    icon: LucideIcons.squareCheck,
    needsCourse: true,
    build: (c) => ThisWeekTab(course: c!),
  ),
  HomeTab.record: (label: '내 기록', icon: LucideIcons.table2, needsCourse: true, build: (c) => RecordTab(course: c!)),
  HomeTab.notice: (label: '공지', icon: LucideIcons.bell, needsCourse: false, build: (c) => const NoticesTab()),
  HomeTab.staff: (label: '양육국', icon: LucideIcons.users, needsCourse: false, build: (c) => const StaffTab()),
};

/// 하단 탭 (이번 주 / 내 기록 / 공지, 양육국은 양육국 탭이 하나 더). 설정은 오른쪽 위 톱니.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  /// 사용자가 하단 탭을 한 번이라도 눌렀는지
  bool _picked = false;

  // 자정을 넘겨 앱을 다시 열면 오늘·이번 주를 새로 계산해요.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(todayProvider.notifier).refresh();
        _checkServer();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkServer());
    if (firebaseReady && PushService.available) {
      _subs.addAll([
        // 알림을 눌러 앱을 열었을 때
        FirebaseMessaging.onMessageOpenedApp.listen((m) => _openPush(m.data)),
        // 앱을 보고 있을 때는 폰이 알림을 안 띄워서 앱이 알려 줘요
        FirebaseMessaging.onMessage.listen((m) => _openPush(m.data, opened: false)),
      ]);
      // 앱이 꺼져 있다가 알림으로 열렸을 때
      FirebaseMessaging.instance.getInitialMessage().then((m) {
        if (m != null) _openPush(m.data);
      });
      // 웹은 알림을 누르면 주소에 내용이 붙어서 열려요 (web/firebase-messaging-sw.js)
      if (kIsWeb) {
        final data = Uri.base.queryParameters;
        clearUrlQuery();
        WidgetsBinding.instance.addPostFrameCallback((_) => _openPush(data));
      }
    }
  }

  final _subs = <StreamSubscription<RemoteMessage>>[];

  /// 폰 알림 열기: 공지는 가운데 팝업, 등록 알림은 그 주 '이번 주' 화면, 피드백은 받은 피드백.
  /// [opened]가 아니면(앱을 보고 있을 때 온 알림) 하던 화면을 바꾸지 않고 아래에 알려 주기만 해요. 공지 팝업은 바로 떠요.
  Future<void> _openPush(Map<String, dynamic> data, {bool opened = true}) async {
    if (!mounted) return;
    final tab = ref.read(homeTabProvider.notifier);
    void tell(String text, VoidCallback open) => ScaffoldMessenger.of(context).showLatest(
      SnackBar(
        content: Text(text),
        // 단추가 있어도 저절로 사라지게
        persist: false,
        duration: const Duration(seconds: 8),
        action: opened ? null : SnackBarAction(label: '열기', onPressed: open),
      ),
    );
    switch (data) {
      case {'type': 'notice', 'id': final String id}:
        try {
          final notice = await NoticeRepository(ref.read(firestoreProvider)).fetch(id);
          if (notice == null || !mounted) return;
          final courses = await ref.read(allCoursesProvider.future).catchError((_) => const <Course>[]);
          if (mounted) await showNoticeDialog(context, notice, courses);
        } catch (e) {
          debugPrint('알림 공지 열기 실패: $e');
          if (mounted) tab.state = HomeTab.notice;
        }
      case {'type': 'remind', 'course': final String course, 'week': final String week}:
        // 방학에는 적을 출석이 없어요: 눌러서 열었으면 방학 화면만 보여 주고, 앱을 보고 있었으면 알리지 않아요.
        // 앱이 막 켜졌으면 폰에 남은 값이 예전 것일 수 있어서 서버 답을 잠깐 기다려요
        final vacation = await confirmedVacation(ProviderScope.containerOf(context, listen: false));
        if (!mounted || course != ref.read(selectedCourseIdProvider) || (vacation && !opened)) return;
        void open() {
          // 위에 열린 화면을 닫고 보여 줘요. 저장 안 한 편집 화면은 그대로 둬요.
          Navigator.of(context).popUntil((r) => r.isFirst || r.popDisposition == RoutePopDisposition.doNotPop);
          if (!vacation) ref.read(pickedWeekProvider.notifier).state = (int.tryParse(week) ?? 1) - 1;
          tab.state = HomeTab.week;
        }
        if (opened) open();
        if (!vacation) tell('$week주차 출석을 등록해 주세요', open);
      case {'type': 'feedback'}:
        // 앱이 막 켜졌으면 로그인 확인이 끝날 때까지 기다려요
        await ref.read(authStateProvider.future);
        if (!mounted || !ref.read(isAdminProvider)) return;
        void open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FeedbackListScreen()));
        opened ? open() : tell('새 피드백이 왔어요', open);
    }
  }

  /// 마지막으로 서버에 관리자 조치(반 옮기기·지우기·예전 기록 돌려주기)를 물어본 때.
  /// 앱을 자주 오가도 15분에 한 번만 물어요(문서 몇 개 읽기라 사용량·배터리 부담이 작아요).
  DateTime? _serverCheckedAt;

  /// 마지막으로 반 현황(새로 들어온 사람 포함)을 새로 읽은 때
  DateTime? _classesReadAt;

  /// 앱을 열거나 돌아올 때: 관리자가 출석부에서 지웠으면 알리고 반 고르기부터,
  /// 예전 기록을 돌려줬으면 빈 칸에 채우고 알려요.
  Future<void> _checkServer() async {
    final now = DateTime.now();
    if (_classesReadAt == null) {
      _classesReadAt = now;
    } else if (now.difference(_classesReadAt!) > const Duration(hours: 3) && ref.read(isManagerProvider)) {
      // 오래 켜 둔 양육국 폰에도 새로 들어온 사람이 보이게
      _classesReadAt = now;
      ref.invalidate(classDataProvider);
    }
    if (_serverCheckedAt != null && now.difference(_serverCheckedAt!) < const Duration(minutes: 15)) return;
    _serverCheckedAt = now;
    if (ref.read(waitingProvider).valueOrNull ?? false) ref.invalidate(waitingProvider);
    // 옮기기를 먼저 봐요: 옮긴 뒤에는 옛 반 문서가 없어져 '지워졌다'로 잘못 알 수 있어서예요
    final (:moved, :pending) = await takeMove(ref);
    if (pending) return;
    if (moved != null && mounted) {
      await showInfoDialog(
        context,
        title: '반이 바뀌었어요',
        body:
            '관리자가 반을 옮겼어요.\n새 반: ${moved.fullTitle}\n'
            '같은 체크 항목은 기록도 같이 옮겼어요. 예전 반 기록은 설정 > 지난 출석부에 남아 있어요.',
      );
    }
    if (await checkRemovedByAdmin(ref)) {
      if (mounted) await _onRemoved();
      return;
    }
    if (await takeRestoredRecord(ref) && mounted) {
      await showInfoDialog(
        context,
        title: '예전 기록을 돌려받았어요',
        body: '관리자가 돌려준 예전 체크 기록으로 비어 있던 칸을 채웠어요.\n이미 체크한 칸은 그대로예요.',
      );
    }
  }

  /// 관리자가 출석부에서 지웠을 때: 알려 주고 반 고르기부터 다시 해요. 체크 기록은 폰에 그대로 남아요.
  Future<void> _onRemoved() async {
    final title = ref.read(currentCourseProvider).valueOrNull?.fullTitle;
    await showInfoDialog(
      context,
      title: '반을 다시 골라 주세요',
      body:
          '관리자가 ${title == null ? '이 반' : "'$title'"} 출석부에서 이름을 뺐어요.\n'
          '체크 기록은 이 폰에 그대로 있어요.',
    );
    if (mounted) await ref.read(selectedCourseIdProvider.notifier).clear();
  }

  /// 앱을 한 번 켠 동안 이름을 저절로 바꾸는 횟수의 끝. 서버 값이 꼬여도 이름이 끝없이 바뀌지 않게요.
  static const _maxNameChanges = 5;
  int _nameChanges = 0;

  Future<void> _takeName(String name) async {
    if (_nameChanges >= _maxNameChanges) return;
    _nameChanges++;
    await ref.read(myNameProvider.notifier).set(name);
    if (mounted) _tellName(name);
  }

  void _tellName(String name) =>
      ScaffoldMessenger.of(context).showLatest(SnackBar(content: KeepAllText('$name(으)로 바꿨어요.')));

  /// 이번에 앱을 켜고 이미 물었는지. 닫으면 다음에 앱을 켤 때 다시 물어요.
  bool _letterAsked = false;

  Future<void> _askLetter(LetterQuestion q) async {
    if (_letterAsked) return;
    _letterAsked = true;
    final name = await showLetterDialog(context, q);
    if (!mounted) return;
    // 확인됐다는 뜻이라 느낌표도 다시 봐요
    ref.invalidate(waitingProvider);
    if (name != null) _tellName(name);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _lifecycle.dispose();
    super.dispose();
  }

  Widget _tabStack(
    List<HomeTab> shown,
    HomeTab tab,
    Course? course,
    AsyncValue<Course?> courseAsync,
    AsyncValue<bool> vacation,
  ) {
    return IndexedStack(
      index: shown.indexOf(tab),
      children: [
        for (final t in shown)
          KeyedSubtree(
            key: ValueKey(t),
            child: !_tabs[t]!.needsCourse
                ? _tabs[t]!.build(course)
                : vacation.valueOrNull ?? false
                ? VacationView(course: courseAsync)
                // 방학인지 알기 전에 체크 화면이 먼저 번쩍이지 않게
                : course != null && vacation.hasValue
                ? _tabs[t]!.build(course)
                : courseAsync.isLoading || !vacation.hasValue
                ? const Center(child: CircularProgressIndicator())
                : EmptyState(
                    icon: LucideIcons.graduationCap,
                    title: courseAsync.hasError ? '반 정보를 못 불러왔어요' : '반을 찾을 수 없어요',
                    message: courseAsync.hasError ? '인터넷 연결을 확인해 주세요.' : '반이 없어졌거나 바뀌었어요. 반을 다시 골라 주세요.',
                    action: FilledButton(
                      onPressed: () => showCoursePickerSheet(context, ref),
                      child: const Text('반 고르기'),
                    ),
                  ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // 내 기록을 서버에 올려요(체크가 바뀌면 3초 뒤 한 번). 반장·총무·관리자가 봐요.
    ref.watch(memberSyncProvider);
    final manager = ref.watch(isManagerProvider);
    ref.watch(pushSyncProvider);
    // 같은 이름: 양육국이 정해 준 이름이나 내가 고른 글자를 받고, 물어볼 것이 있으면 물어요.
    // 다시 읽는 동안의 옛 값으로 두 번 알리지 않게, 다 읽은 뒤에만
    ref.listen(myNameTodoProvider, (_, todo) {
      if (todo.isLoading) return;
      if (todo.valueOrNull?.name case final name?) _takeName(name);
      if (todo.valueOrNull?.ask case final q?) _askLetter(q);
    });
    final badges = {HomeTab.notice: ref.watch(unreadNoticesProvider), HomeTab.staff: ref.watch(staffTodoProvider)};
    final shown = [
      for (final t in HomeTab.values)
        if (t != HomeTab.staff || manager) t,
    ];
    final picked = ref.watch(homeTabProvider);
    final hasCourse = ref.watch(selectedCourseIdProvider.select((id) => id != null));
    // 반을 안 듣는 양육국 사람은 양육국 탭부터
    final tab = !shown.contains(picked) || (!hasCourse && manager && !_picked)
        ? (manager && !hasCourse ? HomeTab.staff : HomeTab.week)
        : picked;
    final courseAsync = ref.watch(currentCourseProvider);
    final course = courseAsync.valueOrNull;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height;
    final name = ref.watch(myNameProvider);
    final group = course?.groupTitle ?? '';
    final (title, sub) = switch (tab) {
      HomeTab.staff => ('양육국', ref.watch(managerNameProvider)),
      HomeTab.notice => ('공지', ''),
      _ => (course?.name ?? '하나님앞에서', [if (group.isNotEmpty) group, if (name.isNotEmpty) name].join(', ')),
    };
    // 가로 화면은 한 줄만
    final subtitle = sub.isEmpty || wide
        ? null
        : TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.palette.inkSoft);
    return Scaffold(
      // 가로 화면은 제목줄을 낮춰 표가 더 많이 보이게 (이름 줄은 빼요)
      appBar: AppBar(
        toolbarHeight: toolbarHeightFor(context, subtitle: subtitle, base: wide ? 44 : 64),
        title: _HomeTitle(title: title, sub: sub, subStyle: subtitle),
        actions: [
          if (tab != HomeTab.staff) const WaitingIcon(),
          IconButton(
            tooltip: '설정',
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            icon: const Icon(LucideIcons.settings),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          const InstallBanner(),
          Expanded(child: _tabStack(shown, tab, course, courseAsync, ref.watch(vacationProvider))),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: shown.indexOf(tab),
        onDestinationSelected: (i) {
          setState(() => _picked = true);
          ref.read(homeTabProvider.notifier).state = shown[i];
        },
        destinations: [
          for (final t in shown)
            NavigationDestination(
              icon: Badge(
                isLabelVisible: (badges[t] ?? 0) > 0,
                label: Text('${badges[t]}'),
                child: Icon(_tabs[t]!.icon),
              ),
              label: _tabs[t]!.label,
              tooltip: (badges[t] ?? 0) > 0 ? '${_tabs[t]!.label}, 새 소식 ${badges[t]}개' : null,
            ),
        ],
      ),
    );
  }
}

/// 앱바 제목: 반 이름 + 기수와 과정, 내 이름. 공지·양육국 탭은 탭 이름.
class _HomeTitle extends StatelessWidget {
  const _HomeTitle({required this.title, required this.sub, required this.subStyle});

  final String title;
  final String sub;

  /// null이면 아랫줄을 빼요
  final TextStyle? subStyle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (subStyle != null) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: subStyle),
      ],
    );
  }
}
