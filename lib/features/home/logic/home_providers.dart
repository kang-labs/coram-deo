import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 하단 탭 순서. 화면 목록은 [HomeShell]이 이 순서대로 만듭니다.
/// 양육국(staff)은 구글로 로그인한 양육국·관리자 폰에만 보여요. 설정은 오른쪽 위 톱니에 있어요.
enum HomeTab { week, record, notice, staff }

/// 지금 고른 하단 탭
final homeTabProvider = StateProvider<HomeTab>((ref) => HomeTab.week);
