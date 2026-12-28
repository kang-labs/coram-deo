/// 폰 코드 5자리: 같은 이름이 둘일 때 누구 폰인지 서로 불러 보며 가려요.
/// 익명 uid를 섞어 만들어서 저장하지 않아도 늘 같고, 코드로 uid를 알 수는 없어요.
/// 확인을 돕는 값일 뿐 증거나 비밀번호가 아니에요.
/// 웹(JS 숫자)에서도 안드로이드와 똑같이 나오게 곱한 값이 2^53을 넘지 않아요.
String phoneCode(String uid) {
  var h = 7;
  for (final c in uid.codeUnits) {
    h = (h * 131 + c) % 99991;
  }
  return '$h'.padLeft(5, '0');
}
