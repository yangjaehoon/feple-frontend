import 'package:feple/common/safe_change_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// 부스 지도에 표시할 내 위치와 위치 권한 상태.
class UserLocationNotifier extends SafeChangeNotifier {
  Position? _position;
  Position? get position => _position;

  bool _permanentlyDenied = false;

  /// 시스템 권한 창으로는 더 물을 수 없어 설정 앱에서 켜야 하는 상태.
  bool get permanentlyDenied => _permanentlyDenied;

  /// 이미 허용된 경우에만 위치를 불러온다 — 사용자 동작 없이 불리므로 묻거나 알리지 않는다.
  Future<void> loadIfGranted() async {
    try {
      if (!_applyPermission(await Geolocator.checkPermission())) return;
      if (!await Geolocator.isLocationServiceEnabled()) return;
      await _loadPosition();
    } catch (e) {
      debugPrint('[UserLocation] 위치 정보 로드 실패: $e');
    }
  }

  /// 사용자가 내 위치를 요청했을 때 — 필요하면 [showRationale]로 안내한 뒤 권한을 묻는다.
  /// 권한 문제가 아닌 이유로 실패하면 사용자에게 보여줄 i18n 키를 돌려준다.
  Future<String?> request({
    required Future<bool> Function() showRationale,
  }) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        if (!await showRationale()) return null;
        permission = await Geolocator.requestPermission();
      }
      if (!_applyPermission(permission)) return null;
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'booth_map_location_service_off';
      }
      await _loadPosition();
      return null;
    } catch (e) {
      debugPrint('[UserLocation] 위치 정보 로드 실패: $e');
      return 'booth_map_location_unavailable';
    }
  }

  /// 권한 상태를 반영하고, 위치를 불러와도 되는지 돌려준다.
  bool _applyPermission(LocationPermission permission) {
    if (permission == LocationPermission.denied) return false;
    // 기기 위치 서비스가 꺼진 것은 권한과 별개라 여기서 다루지 않는다
    _permanentlyDenied = permission == LocationPermission.deniedForever;
    safeNotify();
    return !_permanentlyDenied;
  }

  Future<void> _loadPosition() async {
    _position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    safeNotify();
  }
}
