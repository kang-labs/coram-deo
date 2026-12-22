import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/sheets.dart';
import '../../../app/theme.dart';
import '../../../app/widgets.dart';
import '../../../core/models/course.dart';
import '../../admin/logic/admin_providers.dart';
import '../../archive/ui/past_books_screen.dart';
import '../../backup/ui/backup_sheet.dart';
import '../../profile/ui/name_screen.dart';
import '../../course/logic/course_providers.dart';
import '../../course/ui/course_picker_screen.dart';
import '../../feedback/ui/feedback_screens.dart';
import '../../install/ui/install_guide.dart';
import '../../record/logic/record_providers.dart';
import '../../staff/ui/staff_login_screen.dart';
import '../../theme/logic/theme_providers.dart';

/// 설정 한 줄 (아이콘, 제목, 설명, 누르면)
typedef _SettingRow = ({IconData icon, Tone tone, String title, String subtitle, VoidCallback onTap});

/// 설정 (오른쪽 위 톱니): 내 이름, 반 바꾸기, 지난 출석부, 기록요령, 테마, 기록 옮기기, 피드백, 양육국 로그인
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final course = ref.watch(currentCourseProvider).valueOrNull;
    final name = ref.watch(myNameProvider);
    final theme = ref.watch(themeIdProvider);
    final pastCount = ref.watch(pastBooksProvider.select((b) => b.length));
    final rows = <_SettingRow>[
      (
        icon: LucideIcons.user,
        tone: Tone.accent,
        title: '내 이름',
        subtitle: name.isEmpty ? '본명을 적어 주세요' : name,
        onTap: () async {
          final v = await showTextInputDialog(
            context,
            title: '내 이름',
            initialValue: name,
            label: '이름',
            hint: '예: 홍길동',
            helper: nameHelper,
          );
          if (v != null) await ref.read(myNameProvider.notifier).set(v);
        },
      ),
      (
        icon: LucideIcons.graduationCap,
        tone: Tone.primary,
        title: '반 바꾸기',
        subtitle: course == null ? '반을 골라 주세요' : '${course.name}, 기록은 반마다 따로 보관돼요',
        onTap: () => showCoursePickerSheet(context, ref),
      ),
      (
        icon: LucideIcons.history,
        tone: Tone.accent,
        title: '지난 출석부',
        subtitle: pastCount == 0 ? '전에 들은 반의 체크표를 모아 봐요' : '$pastCount개, 전에 들은 반의 체크표를 봐요',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PastBooksScreen())),
      ),
      (
        icon: LucideIcons.fileText,
        tone: Tone.success,
        title: '기록요령 보기',
        subtitle: '출석·성경·새벽기도 등 적는 방법',
        onTap: () => showGuideSheet(context, course),
      ),
      (
        icon: LucideIcons.palette,
        tone: Tone.warm,
        title: '테마',
        subtitle: theme.label,
        onTap: () => _showThemeSheet(context),
      ),
      (
        icon: LucideIcons.save,
        tone: Tone.primary,
        title: '기록 저장·불러오기',
        subtitle: '폰을 바꾸거나 앱을 다시 깔 때 기록을 옮겨요',
        onTap: () => showBackupSheet(context),
      ),
      if (kIsWeb)
        (
          icon: LucideIcons.squarePlus,
          tone: Tone.warm,
          title: '홈 화면에 추가하는 방법',
          subtitle: '앱처럼 아이콘으로 열고, 기록을 안전하게 지켜요',
          onTap: () => showInstallGuideSheet(context),
        ),
      (
        icon: LucideIcons.messageSquare,
        tone: Tone.accent,
        title: '피드백 보내기',
        subtitle: '불편한 점이나 바라는 점',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FeedbackWriteScreen())),
      ),
      (
        icon: LucideIcons.users,
        tone: Tone.neutral,
        title: '양육국 로그인',
        subtitle: ref.watch(authStateProvider).valueOrNull?.email ?? '양육국 사람만 써요',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StaffLoginScreen())),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView.separated(
        padding: AppLayout.listPadding(context),
        itemCount: rows.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final r = rows[i];
          return SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: r.onTap,
            child: Row(
              children: [
                IconBubble(icon: r.icon, tone: r.tone, size: 40),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      MutedText(r.subtitle, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
                Icon(LucideIcons.chevronRight, color: context.palette.hint),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showThemeSheet(BuildContext context) {
    showAppSheet<void>(
      context,
      builder: (sheet) => Consumer(
        builder: (context, ref, _) {
          final selected = ref.watch(themeIdProvider);
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 0, AppLayout.sidePadding, 16),
            children: [
              const SheetLabel('테마'),
              for (final id in AppThemeId.values)
                ListTile(
                  onTap: () {
                    ref.read(themeIdProvider.notifier).select(id);
                    Navigator.pop(sheet);
                  },
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: _Swatch(palette: id.palette),
                  title: Text(id.label),
                  subtitle: Text(id.description),
                  trailing: id == selected ? Icon(LucideIcons.check, color: context.palette.primary) : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// 테마 미리보기 동그라미 (그 테마 팔레트의 색)
class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette.background,
        border: Border.all(color: palette.primary, width: 8),
      ),
    );
  }
}

/// 기록요령 글 보기
void showGuideSheet(BuildContext context, Course? course) {
  final text = course?.guide.trim() ?? '';
  showAppSheet<void>(
    context,
    scrollable: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(AppLayout.sidePadding, 0, AppLayout.sidePadding, 24),
        children: [
          const CardHeader(icon: LucideIcons.fileText, title: '기록요령', tone: Tone.success),
          const SizedBox(height: 16),
          if (text.isEmpty)
            const MutedText('아직 기록요령이 없어요.')
          else
            SelectableText(text, style: const TextStyle(fontSize: 15, height: 1.6)),
        ],
      ),
    ),
  );
}
