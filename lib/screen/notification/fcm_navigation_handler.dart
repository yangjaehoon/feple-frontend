import 'dart:async';

import 'package:feple/app.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/notification_type.dart';
import 'package:feple/screen/notification/notification_count_notifier.dart';
import 'package:feple/screen/notification/notification_destination.dart';
import 'package:feple/screen/notification/s_notification.dart';
import 'package:feple/service/notification_feedable.dart';
import 'package:flutter/widgets.dart';

class FcmNavigationHandler {
  /// 알림 목록으로 갈 때 읽음 처리를 기다리는 한도 — 통신이 느려도 화면은 연다.
  static const _markReadWait = Duration(seconds: 2);

  Future<void> navigate(Map<String, dynamic> data) async {
    final nav = App.navigatorKey.currentState;
    if (nav == null) return;

    final type = NotificationType.fromValue(data['type'] as String?);
    // 백엔드가 linkId 키에 타입에 따라 festivalId 뿐 아니라 postId/artistId도
    // 함께 실어 보냄 (FcmPushService.buildMulticastMessage) — 범용 참조 ID로 취급.
    // festivalId는 linkId 도입 전 구버전 클라이언트와의 호환을 위한 폴백.
    final linkIdStr = (data['linkId'] as String?) ?? (data['festivalId'] as String?);
    final linkId = (linkIdStr?.isNotEmpty == true) ? int.tryParse(linkIdStr!) : null;

    final markedRead = _markTappedRead(data['pushKey'] as String?);

    try {
      final screen = await resolveNotificationDestination(type, linkId);
      if (screen != null) {
        unawaited(nav.push(rootNavigatorRoute(screen)));
        return;
      }
    } catch (e) {
      debugPrint('[FCM Nav] 알림 이동 실패: $e');
    }
    // 먼저 열면 목록이 읽음 처리 전 상태로 조회돼 방금 누른 알림이 안 읽음으로 보인다
    await markedRead.timeout(_markReadWait, onTimeout: () {});
    unawaited(nav.push(rootNavigatorRoute(const NotificationScreen())));
  }

  /// 누른 푸시의 알림을 읽음 처리하고 벨 숫자를 다시 읽는다. 실패해도 화면 이동은
  /// 막지 않는다. 키를 보내지 않는 이전 서버의 푸시면 아무것도 하지 않는다.
  Future<void> _markTappedRead(String? pushKey) async {
    if (pushKey == null || pushKey.isEmpty) return;
    try {
      await sl<NotificationFeedable>().markReadByPush(pushKey);
      unawaited(sl<NotificationCountNotifier>().load(force: true));
    } catch (e) {
      debugPrint('[FCM Nav] 읽음 처리 실패: $e');
    }
  }
}
