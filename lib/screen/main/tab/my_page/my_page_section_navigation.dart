import 'dart:async';

import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:flutter/material.dart';

/// 마이페이지 섹션에서 하위 화면을 열고, 돌아오면 화면 전체를 새로고침한다.
///
/// 하위 화면에서 한 일은 다른 섹션에도 나타난다(인증을 신청하면 인증 섹션과 통계
/// 카드가 함께 바뀐다). 그래서 연 섹션만이 아니라 모든 섹션을 다시 읽는다.
mixin MyPageSectionNavigation<T extends StatefulWidget>
    on RefreshableSection<T>, NavigationGuard<T> {
  Future<void> openAndRefresh(Widget screen) => guardedNavigate(() async {
        await Navigator.push(context, SlideRoute(builder: (_) => screen));
        // 하위 화면에 머무는 동안 이 섹션이 사라졌을 수 있다(로그아웃 등)
        if (mounted) unawaited(refreshAllSections());
      });
}
