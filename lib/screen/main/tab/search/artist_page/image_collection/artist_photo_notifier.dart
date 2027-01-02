import 'dart:async';

import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/artist_photo.dart';
import 'package:feple/service/artist_photo_manageable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ArtistPhotoNotifier extends SafeChangeNotifier {
  final int artistId;
  final _photoService = sl<ArtistPhotoManageable>();

  // 불변 리스트를 그대로 들고 있다가 반환한다 — getter에서 매번
  // List.unmodifiable()로 감싸면 build마다 사진 수만큼 복사가 일어난다.
  List<ArtistPhoto> _photos = const [];
  List<ArtistPhoto> get photos => _photos;

  /// 첫 목록을 받기 전에만 true — 목록이 떠 있는 동안의 재조회는 화면을 비우지 않는다.
  bool isLoading = true;

  /// 보여줄 목록이 아직 없을 때의 조회 실패 원인. 화면에 재시도 안내로 표시한다.
  Object? loadError;

  /// 스낵바로 한 번 알리는 오류.
  String? errorKey;

  bool _hasLoaded = false;
  int _lastRequest = 0;
  int _appliedRequest = 0;

  // 연타로 인한 중복 요청 방지 (photoId 단위 — 서로 다른 사진끼리는 막지 않음)
  final Set<int> _pendingLikeToggles = {};
  final Set<int> _pendingDeletes = {};
  final Set<int> _pendingUpdates = {};

  void clearError() {
    errorKey = null;
  }

  ArtistPhotoNotifier({required this.artistId});

  List<ArtistPhoto> _replacedAt(int index, ArtistPhoto photo) {
    final next = List<ArtistPhoto>.from(_photos);
    next[index] = photo;
    return List.unmodifiable(next);
  }

  /// 삭제·수정을 목록에 직접 반영할 때, 그 전에 출발한 조회가 되돌리지 못하게 한다.
  void _discardEarlierLoads() => _appliedRequest = _lastRequest + 1;

  Future<void> loadPhotos() => _load(notifyFailure: true);

  Future<void> _load({required bool notifyFailure}) async {
    final request = ++_lastRequest;
    isLoading = !_hasLoaded;
    loadError = null;
    errorKey = null;
    safeNotify();
    try {
      final fetched = await _photoService.fetchPhotos(artistId);
      // 더 나중에 출발한 조회가 이미 반영됐으면 옛 목록으로 되돌리지 않는다
      if (request < _appliedRequest) return;
      _appliedRequest = request;
      _photos = List.unmodifiable(fetched);
      _hasLoaded = true;
      isLoading = false;
      loadError = null;
    } catch (e) {
      debugPrint('load photos error: $e');
      if (request != _lastRequest) return;
      isLoading = false;
      if (!_hasLoaded) {
        loadError = e;
      } else if (notifyFailure) {
        errorKey = networkAwareErrorKey(e, 'err_fetch_data');
      }
    }
    safeNotify();
  }

  Future<void> toggleLike(int photoId) async {
    if (!_pendingLikeToggles.add(photoId)) return;
    try {
      final index = _photos.indexWhere((p) => p.photoId == photoId);
      if (index == -1) return;
      unawaited(HapticFeedback.lightImpact());
      final original = _photos[index];
      _photos = _replacedAt(
        index,
        original.copyWith(
          likeCount: original.isLiked
              ? original.likeCount - 1
              : original.likeCount + 1,
          isLiked: !original.isLiked,
        ),
      );
      safeNotify();
      try {
        await _photoService.toggleLike(artistId, photoId);
      } catch (e) {
        // await 도중 loadPhotos()로 _photos가 통째로 교체됐을 수 있으므로
        // 캡처해둔 index가 아니라 photoId로 다시 찾아서 롤백
        final rollbackIndex = _photos.indexWhere((p) => p.photoId == photoId);
        if (rollbackIndex != -1) _photos = _replacedAt(rollbackIndex, original);
        errorKey = 'like_failed';
        safeNotify();
        debugPrint('toggle like error: $e');
      }
    } finally {
      _pendingLikeToggles.remove(photoId);
    }
  }

  Future<void> deletePhoto(int photoId) async {
    if (!_pendingDeletes.add(photoId)) return;
    try {
      await _photoService.deletePhoto(artistId, photoId);
      _discardEarlierLoads();
      _photos = List.unmodifiable(_photos.where((p) => p.photoId != photoId));
      safeNotify();
      await _load(notifyFailure: false); // 삭제는 성공했으므로 재조회 실패는 알리지 않는다
    } catch (e) {
      debugPrint('delete error: $e');
      errorKey = networkAwareErrorKey(e, 'photo_delete_failed');
      safeNotify();
    } finally {
      _pendingDeletes.remove(photoId);
    }
  }

  /// 실패하면 오류 문구 키를, 성공하면 null을 돌려준다 — 입력이 남아 있는 수정 시트가
  /// 직접 안내해야 해서 [errorKey]로 알리지 않는다.
  Future<String?> updatePhoto(
    int photoId,
    String title,
    String description,
  ) async {
    if (!_pendingUpdates.add(photoId)) return 'photo_update_failed';
    try {
      await _photoService.updatePhoto(artistId, photoId, title, description);
    } catch (e) {
      debugPrint('update error: $e');
      return networkAwareErrorKey(e, 'photo_update_failed');
    } finally {
      _pendingUpdates.remove(photoId);
    }
    _discardEarlierLoads();
    final index = _photos.indexWhere((p) => p.photoId == photoId);
    if (index != -1) {
      _photos = _replacedAt(
        index,
        _photos[index].copyWith(title: title, description: description),
      );
      safeNotify();
    }
    unawaited(_load(notifyFailure: false));
    return null;
  }
}
