import 'package:feple/common/common.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:flutter/material.dart';

/// id로 상세 데이터를 조회해 화면으로 이동하는 공통 흐름: 로딩 표시 → fetch →
/// push → 실패 시 스낵바로 안내 → 로딩 해제.
/// [awaitNavigation]이 true(기본값)면 화면에서 돌아올 때까지 로딩 상태를
/// 유지하고, false면 push만 발생시키고 fetch 완료 직후 로딩을 해제한다.
Future<void> navigateAfterFetch<T>(
  BuildContext context, {
  required Future<T> Function() fetch,
  required Widget Function(T data) builder,
  required void Function(bool loading) setLoading,
  required String errorTag,
  bool awaitNavigation = true,
}) async {
  setLoading(true);
  try {
    final data = await fetch();
    // fetch가 null을 주면(예: 이동 대상 없는 알림 타입) 조용히 아무것도 안 함
    if (!context.mounted || data == null) return;
    final push = Navigator.push(
      context,
      SlideRoute(builder: (_) => builder(data)),
    );
    if (awaitNavigation) {
      await push;
    } else {
      unawaited(push);
    }
  } catch (e) {
    debugPrint('[$errorTag] 이동 실패: $e');
    if (!context.mounted) return;
    context.showErrorSnackbar(
      isNotFound(e) ? 'content_not_found'.tr() : fetchFailureText(e),
    );
  } finally {
    setLoading(false);
  }
}
