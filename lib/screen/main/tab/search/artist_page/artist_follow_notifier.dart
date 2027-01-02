import 'dart:async';
import 'dart:math';

import 'package:feple/common/app_events.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/app_review_service.dart';
import 'package:feple/service/artist_follow_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ArtistFollowNotifier extends SafeChangeNotifier {
  final int artistId;
  final _followService = sl<ArtistFollowService>();

  bool isFollowed = false;
  int followCount = 0;
  bool isLoading = false;

  // 서버의 실제 팔로우 여부를 확인했는지. 확인 전에는 isFollowed가 기본값일 뿐이라
  // 그 값만 보고 요청하면 이미 팔로우한 아티스트를 또 팔로우해 숫자가 틀어진다.
  bool _statusLoaded = false;
  Future<void>? _pendingLoad;
  int _loadId = 0;
  bool _isSending = false;

  int? _userId;
  bool _userIdSet = false;

  String get followStatusKey => isFollowed ? 'follow_done' : 'follow_cancel';

  ArtistFollowNotifier({required this.artistId, required int initialFollowerCount}) {
    followCount = initialFollowerCount;
  }

  Future<void> init() async {
    final load = _pendingLoad = _loadStatus(++_loadId);
    await load;
    if (identical(_pendingLoad, load)) _pendingLoad = null;
  }

  /// 계정이 바뀌면 이전 계정의 팔로우 여부를 버리고 다시 확인한다.
  /// didChangeDependencies에서 불러 곧바로 다시 그려지므로 여기서는 알리지 않는다
  /// (빌드 중에 알리면 예외가 난다).
  void updateUser(int? userId) {
    final changed = _userIdSet && _userId != userId;
    _userId = userId;
    _userIdSet = true;
    if (!changed) return;
    _statusLoaded = false;
    isFollowed = false;
    unawaited(init());
  }

  Future<void> _loadStatus(int loadId) async {
    try {
      final status = await _followService.getFollowStatus(artistId);
      // 요청을 보내는 중이거나 그 뒤에 도착한 옛 조회는 방금 누른 결과를 되돌리므로 버린다
      if (loadId != _loadId || _isSending) return;
      isFollowed = status.followed;
      followCount = status.followerCount;
      _statusLoaded = true;
      safeNotify();
    } catch (e) {
      debugPrint('[FollowNotifier] status load failed: $e');
    }
  }

  /// 진행 중인 조회가 있으면 기다리고, 없으면 새로 조회한다.
  Future<bool> _ensureStatusLoaded() async {
    Future<void>? pending = _statusLoaded ? null : (_pendingLoad ?? init());
    while (pending != null) {
      await pending;
      // 기다리는 사이 새로고침이 새 조회를 시작했으면 그 결과까지 기다린다
      pending = _statusLoaded ? null : _pendingLoad;
    }
    return _statusLoaded;
  }

  Future<void> toggle() => setFollowed(!isFollowed);

  /// [wanted]는 사용자가 누른 순간 화면에 보이던 값의 반대. 실제 값을 확인해 보니 이미
  /// [wanted]와 같으면 아무 요청도 보내지 않는다.
  Future<void> setFollowed(bool wanted) async {
    if (isLoading) return;
    isLoading = true;
    safeNotify();
    unawaited(HapticFeedback.mediumImpact());
    try {
      if (!await _ensureStatusLoaded()) {
        throw StateError('follow status unavailable');
      }
      if (isFollowed != wanted) await _sendFollow(wanted);
    } finally {
      isLoading = false;
      safeNotify();
    }
  }

  Future<void> _sendFollow(bool wanted) async {
    _isSending = true;
    final prevCount = followCount;
    isFollowed = wanted;
    followCount = max(0, followCount + (wanted ? 1 : -1));
    safeNotify();
    try {
      if (wanted) {
        await _followService.follow(artistId);
        unawaited(AppReviewService.recordArtistFollowed());
      } else {
        await _followService.unfollow(artistId);
      }
      // 화면을 이미 나갔어도 홈 목록에는 반영돼야 하므로 위젯이 아니라 여기서 알린다
      AppEvents.artistFollowChanged.value++;
    } catch (e) {
      // 보내는 사이 계정이 바뀌었으면 되돌릴 값도 이전 계정 것이다
      if (_statusLoaded) {
        isFollowed = !wanted;
        followCount = prevCount;
      }
      debugPrint('[FollowNotifier] toggle error: $e');
      rethrow;
    } finally {
      _isSending = false;
      _loadId++; // 반영되기 전 값을 읽었을 수 있는 조회를 버린다
      _pendingLoad = null;
      // 보내는 사이 계정이 바뀌었으면 그때 시작한 조회도 버려졌으므로 다시 확인한다
      if (!_statusLoaded) unawaited(init());
    }
  }
}
