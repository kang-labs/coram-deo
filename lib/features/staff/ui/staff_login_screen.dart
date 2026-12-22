import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/dialogs.dart';
import '../../../app/widgets.dart';
import '../../admin/logic/admin_providers.dart';
import '../logic/staff_providers.dart';

/// 양육국 구글 로그인: 로그인 전 → 등록을 기다리는 중 → 로그인한 계정 보기와 로그아웃.
/// 훈련생은 로그인하지 않아요. 로그아웃해도 본인 체크 기록은 그대로예요.
class StaffLoginScreen extends ConsumerStatefulWidget {
  const StaffLoginScreen({super.key});

  @override
  ConsumerState<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends ConsumerState<StaffLoginScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } catch (e) {
      debugPrint('구글 로그인 실패: $e');
      if (mounted) {
        final offline = e is FirebaseAuthException && e.code == 'network-request-failed';
        await showInfoDialog(
          context,
          title: '로그인하지 못했어요',
          body: offline
              ? '인터넷 연결을 확인하고 다시 해 주세요.'
              : '잠시 뒤 다시 해 주세요.${e is FirebaseAuthException ? ' (${e.code})' : ''}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => _run(ref.read(authRepositoryProvider).signInWithGoogle);

  Future<void> _signOut() => _run(ref.read(authRepositoryProvider).signOut);

  Widget _body(User? user) {
    if (user == null) {
      return EmptyState(
        icon: LucideIcons.users,
        title: '양육국 사람만 로그인해요',
        message: '훈련생은 로그인하지 않아도 돼요.',
        action: FilledButton.icon(
          onPressed: _busy ? null : _signIn,
          icon: const Icon(LucideIcons.logIn),
          label: Text(_busy ? '로그인하는 중' : '구글 계정으로 로그인'),
        ),
      );
    }
    final email = user.email ?? '';
    if (ref.watch(isManagerProvider)) {
      final role = ref.watch(isAdminProvider) ? '관리자예요' : '${ref.watch(myStaffRoleProvider).valueOrNull!.label}이에요';
      return EmptyState(
        icon: LucideIcons.shieldCheck,
        title: role,
        message: '로그인한 구글 계정\n$email',
        action: OutlinedButton(onPressed: _busy ? null : _signOut, child: const Text('로그아웃')),
      );
    }
    final role = ref.watch(myStaffRoleProvider);
    if (role.isLoading) return const Center(child: CircularProgressIndicator());
    final request = ref.watch(staffRequestProvider);
    if (role.hasError || request.hasError) {
      return EmptyState(
        icon: LucideIcons.cloudOff,
        title: '등록을 확인하지 못했어요',
        message: '인터넷 연결을 확인하고 다시 해 주세요.',
        action: OutlinedButton(
          onPressed: () {
            ref.invalidate(myStaffRoleProvider);
            ref.invalidate(staffRequestProvider);
          },
          child: const Text('다시 확인하기'),
        ),
      );
    }
    if (request.isLoading) return const Center(child: CircularProgressIndicator());
    return EmptyState(
      icon: LucideIcons.clock3,
      title: '양육국장의 등록을 기다려요',
      message: '$email\n양육국장에게 로그인했다고 알려 주세요. 등록하면 맨 아래에 양육국 탭이 생겨요.',
      action: OutlinedButton(onPressed: _busy ? null : _signOut, child: const Text('다른 계정으로 로그인')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('양육국 로그인')),
      body: auth.isLoading ? const Center(child: CircularProgressIndicator()) : _body(auth.valueOrNull),
    );
  }
}
