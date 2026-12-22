/// 관리자 이메일 목록. firestore.rules의 isAdmin()에도 같은 목록이 있어요 — 바꾸면 함께 고칩니다.
/// 구글로 로그인하면 양육국 등록 없이 모든 관리와 받은 피드백을 볼 수 있어요.
const adminEmails = ['bible4217@gmail.com', 'kanglabscontact@gmail.com'];

bool isAdminEmail(String? email, {required bool verified}) =>
    verified && email != null && adminEmails.contains(email.toLowerCase());
