import '../../common/exception/login_canceled_exception.dart';

/// 소셜 로그인 SDK 호출 [request]를 실행하고, [isCanceled]인 예외는
/// [LoginCanceledException]으로 바꿔 던진다. 그 외 예외는 그대로 올린다.
Future<T> runCancelableLogin<T>(
  Future<T> Function() request, {
  required bool Function(Object error) isCanceled,
}) async {
  try {
    return await request();
  } catch (e) {
    if (isCanceled(e)) throw const LoginCanceledException();
    rethrow;
  }
}
