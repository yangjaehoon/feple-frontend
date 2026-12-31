import 'package:feple/model/post_changed_event.dart';
import 'package:flutter/foundation.dart';

/// 상태 없는 이벤트 신호 전달용 ValueNotifier.
/// ChangeNotifier 기반 Provider 없이 앱 전역 이벤트를 경량으로 전달합니다.
class AppEvents {
  AppEvents._();

  /// 페스티벌 좋아요 상태 변경 시 신호
  static final festivalLikeChanged = ValueNotifier<int>(0);

  /// 아티스트 팔로우 상태 변경 시 신호
  static final artistFollowChanged = ValueNotifier<int>(0);

  /// 게시글 작성/수정/삭제, 댓글 수 변경, 작성자 차단 시 신호.
  /// 종류는 [PostChangedEvent]의 생성자 참고
  static final postChanged = ValueNotifier<PostChangedEvent?>(null);

  /// 앱이 포그라운드로 복귀할 때마다 값 증가 — 구독 측에서 refresh 트리거용.
  static final appResumed = ValueNotifier<int>(0);
}
