import 'package:feple/common/common.dart';
import 'package:flutter/material.dart';

/// [action]이 끝날 때까지 앱 전체를 진행 표시로 덮는다.
///
/// 로그아웃·탈퇴처럼 도는 동안 다른 조작을 하면 안 되는 작업에 쓴다. 화면 안에서만
/// 막으면 하단 탭이나 뒤로가기로 빠져나갈 수 있어 최상위 Navigator에 띄운다.
/// 사용자가 닫을 수 없으므로 [action]은 반드시 끝나는(시간 제한이 있는) 작업이어야 한다.
Future<T> withBlockingProgress<T>(
  BuildContext context,
  Future<T> Function() action,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: Center(
        child: CircularProgressIndicator(color: context.appColors.activate),
      ),
    ),
  );
  unawaited(navigator.push(route));
  try {
    return await action();
  } finally {
    if (route.isActive) navigator.removeRoute(route);
  }
}
