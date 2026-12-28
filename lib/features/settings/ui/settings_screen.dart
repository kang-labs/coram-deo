import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/layout.dart';
import '../../../app/sheets.dart';
import '../../../app/text/keep_all.dart';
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

/// 설정 한 줄
class _SettingRow {
  const _SettingRow({
    required this.icon,
    required this.tone,
    required this.title,
    required this.onTap,
    this.value,
    this.profileSize,
    this.muted = false,
    this.end,
    this.label,
  });

  final IconData icon;
  final Tone tone;
  final String title;
  final VoidCallback onTap;

  /// 제목 오른쪽의 지금 값 (좁으면 제목 아래로)
  final Widget? value;

  /// 있으면 맨 위 내 정보 줄: 제목을 이 크기의 굵은 글씨로
  final double? profileSize;

  /// 아직 안 정해서 흐리게 보이는 제목
  final bool muted;

  /// 오른쪽 끝 아이콘 (없으면 >)
  final IconData? end;

  /// 있으면 화면 낭독기가 줄의 글 대신 읽는 말
  final String? label;
}

/// 설정 (오른쪽 위 톱니): 묶음별로 내 정보(이름, 반), 기록, 화면, 연락·양육국
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.web = kIsWeb});

  /// 웹이면 '홈 화면에 추가' 줄이 보여요 (시험에서 바꿔 끼워요)
  final bool web;

  /// 묶음 사이 간격
  static const _groupGap = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final course = ref.watch(currentCourseProvider).valueOrNull;
    final name = ref.watch(myNameProvider);
    final theme = ref.watch(themeIdProvider);
    final pastCount = ref.watch(pastBooksProvider.select((b) => b.length));
    final email = ref.watch(authStateProvider.select((u) => u.valueOrNull?.email));
    void push(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    final groups = <List<_SettingRow>>[
      [
        _SettingRow(
          icon: LucideIcons.user,
          tone: Tone.accent,
          title: name.isEmpty ? '이름' : name,
          profileSize: 18,
          muted: name.isEmpty,
          end: LucideIcons.pencil,
          label: '내 이름 바꾸기, ${name.isEmpty ? '아직 안 적었어요' : name}',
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
        _SettingRow(
          icon: LucideIcons.graduationCap,
          tone: Tone.primary,
          title: course?.name ?? '반',
          profileSize: 16,
          muted: course == null,
          end: LucideIcons.arrowLeftRight,
          label: '반 바꾸기, ${course?.name ?? '아직 안 골랐어요'}',
          onTap: () => showCoursePickerSheet(context, ref),
        ),
      ],
      [
        _SettingRow(
          icon: LucideIcons.fileText,
          tone: Tone.success,
          title: '기록요령',
          onTap: () => showGuideSheet(context, course),
        ),
        _SettingRow(
          icon: LucideIcons.history,
          tone: Tone.accent,
          title: '지난 출석부',
          value: pastCount == 0 ? null : _ValueText('$pastCount개'),
          onTap: () => push(const PastBooksScreen()),
        ),
        _SettingRow(
          icon: LucideIcons.save,
          tone: Tone.primary,
          // 좁으면 가운뎃점 뒤에서 줄이 바뀌게 (폭 없는 띄어쓰기)
          title: '기록 저장·\u200B불러오기',
          onTap: () => showBackupSheet(context),
        ),
      ],
      [
        _SettingRow(
          icon: LucideIcons.palette,
          tone: Tone.warm,
          title: '테마',
          value: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Swatch(palette: theme.palette, size: 20, ring: 4),
              const SizedBox(width: 8),
              Flexible(child: _ValueText(theme.label)),
            ],
          ),
          onTap: () => _showThemeSheet(context),
        ),
        if (web)
          _SettingRow(
            icon: LucideIcons.squarePlus,
            tone: Tone.warm,
            title: '홈 화면에 추가',
            onTap: () => showInstallGuideSheet(context),
          ),
      ],
      [
        _SettingRow(
          icon: LucideIcons.messageSquare,
          tone: Tone.accent,
          title: '피드백 보내기',
          onTap: () => push(const FeedbackWriteScreen()),
        ),
        _SettingRow(
          icon: LucideIcons.users,
          tone: Tone.neutral,
          title: '양육국 로그인',
          value: email == null || email.isEmpty ? null : _ValueText(_breakableEmail(email), spoken: email),
          onTap: () => push(const StaffLoginScreen()),
        ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView.separated(
        padding: AppLayout.listPadding(context),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(height: _groupGap),
        itemBuilder: (context, i) => _SettingGroup(groups[i]),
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

/// 줄 여러 개를 담은 카드 하나
class _SettingGroup extends StatelessWidget {
  const _SettingGroup(this.rows);

  final List<_SettingRow> rows;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            // 선은 아이콘 오른쪽 글자 자리부터
            if (i > 0) const Divider(height: 1, indent: _SettingTile.textInset, endIndent: _SettingTile.side),
            _SettingTile(row),
          ],
        ],
      ),
    );
  }
}

/// 누를 수 있는 한 줄: 아이콘 뱃지, 제목(과 값), 끝 아이콘
class _SettingTile extends StatelessWidget {
  const _SettingTile(this.row);

  final _SettingRow row;

  static const side = 15.0;
  static const _bubble = 40.0;
  static const _gap = 14.0;
  static const textInset = side + _bubble + _gap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final profile = row.profileSize;
    final title = KeepAllText(
      row.title,
      style: TextStyle(
        fontSize: profile ?? 16,
        fontWeight: profile == null ? FontWeight.w700 : FontWeight.w800,
        height: profile == null ? null : 1.35,
        color: row.muted ? p.inkSoft : null,
      ),
    );
    final value = row.value;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: profile == null ? 60 : 68),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: side, vertical: 10),
        child: Row(
          children: [
            IconBubble(icon: row.icon, tone: row.tone, size: _bubble),
            const SizedBox(width: _gap),
            Expanded(
              child: value == null
                  ? title
                  : FitPair.trailing(
                      stackedAlignment: Alignment.centerLeft,
                      trailing: value,
                      child: _WholeLine(spacing: 10, child: title),
                    ),
            ),
            const SizedBox(width: _gap),
            SizedBox(
              width: 24,
              child: Icon(
                row.end ?? LucideIcons.chevronRight,
                size: row.end == null ? 24 : 20,
                color: row.end == null ? p.hint : p.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: row.label,
        child: InkWell(
          onTap: row.onTap,
          child: row.label == null ? content : ExcludeSemantics(child: content),
        ),
      ),
    );
  }
}

/// 줄 오른쪽의 지금 값
class _ValueText extends StatelessWidget {
  const _ValueText(this.text, {this.spoken});

  final String text;

  /// 줄바꿈용 글자를 뺀, 읽어 주는 글
  final String? spoken;

  @override
  Widget build(BuildContext context) => Semantics(
    label: spoken ?? text,
    excludeSemantics: true,
    child: MutedText(text, style: const TextStyle(fontSize: 14)),
  );
}

/// 좁을 때 '@' 앞과 점 뒤에서 줄이 바뀌게 (폭 없는 띄어쓰기)
String _breakableEmail(String email) {
  final at = email.indexOf('@');
  if (at < 0) return email;
  return '${email.substring(0, at).replaceAll('.', '.\u200B')}\u200B${email.substring(at)}';
}

/// [FitPair]에서 제목이 통째로 한 줄에 [spacing]만큼 여유 있게 들어갈 때만 값을 옆에 두게,
/// 가장 좁을 수 있는 폭을 '한 줄 폭 + 여유'라고 알려 줘요.
class _WholeLine extends SingleChildRenderObjectWidget {
  const _WholeLine({required this.spacing, required Widget super.child});

  final double spacing;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWholeLine(spacing);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderWholeLine).spacing = spacing;
}

class _RenderWholeLine extends RenderProxyBox {
  _RenderWholeLine(this._spacing);

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => super.computeMaxIntrinsicWidth(height) + _spacing;
}

/// 테마 미리보기 동그라미 (그 테마 팔레트의 색)
class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette, this.size = 40, this.ring = 8});

  final AppPalette palette;
  final double size;
  final double ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette.background,
        border: Border.all(color: palette.primary, width: ring),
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
