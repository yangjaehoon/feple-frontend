/// 사용자가 소셜 로그인 창을 닫거나 동의를 취소한 경우. SDK마다 다른 취소 예외를
/// 하나로 통일한다 — 실패가 아니므로 UI는 오류 문구를 띄우지 않는다.
class LoginCanceledException implements Exception {
  const LoginCanceledException();

  @override
  String toString() => 'LoginCanceledException';
}
