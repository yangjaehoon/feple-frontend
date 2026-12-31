import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/app_settings_navigator.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/permission_rationale.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_permission_off_banner.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/booth_model.dart';
import 'package:feple/service/festival_detail_service.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'booth_marker_factory.dart';

class FestivalBoothMap extends StatefulWidget {
  final int festivalId;
  final double? festivalLat;
  final double? festivalLng;

  const FestivalBoothMap({
    super.key,
    required this.festivalId,
    this.festivalLat,
    this.festivalLng,
  });

  @override
  State<FestivalBoothMap> createState() => FestivalBoothMapState();
}

class FestivalBoothMapState extends State<FestivalBoothMap>
    with RefreshableSection<FestivalBoothMap> {
  Future<void> refresh() => _fetchBooths();

  @override
  Future<void> refreshSection() => refresh();

  List<BoothModel> _booths = [];
  bool _isLoading = true;
  Object? _error;
  bool _hasLoaded = false;
  GoogleMapController? _mapController;
  Position? _userPosition;
  Set<Marker> _markers = {};
  bool _locationPermanentlyDenied = false;

  @override
  void initState() {
    super.initState();
    _fetchBooths();
    // 들어오자마자 권한을 묻지 않는다 — 이미 허용된 경우에만 조용히 내 위치를 표시하고,
    // 묻는 것은 사용자가 지도의 "내 위치" 버튼을 눌렀을 때뿐이다(페스티벌을 열 때마다
    // 안내 시트가 뜨던 문제).
    _getUserLocation(interactive: false);
    // 설정 앱에서 위치 권한을 켜고 돌아온 경우 지도에 바로 반영하기 위해 재시도
    AppEvents.appResumed.addListener(_onAppResumed);
  }

  // 설정 앱에서 돌아온 직후라 사용자 제스처 없이 실행됨 — 권한 안내
  // 바텀시트(showLocation)를 다시 띄우면 안 되므로 interactive: false로 조용히
  // 상태만 재확인한다.
  void _onAppResumed() {
    if (_locationPermanentlyDenied) _getUserLocation(interactive: false);
  }

  // GoogleMap의 initialCameraPosition은 지도가 최초 생성될 때만 반영되고 이후
  // widget 프로퍼티가 바뀌어도 자동으로 다시 이동하지 않는다 — festivalLat/Lng가
  // 뒤늦게(상위 화면의 상세 재조회로) 갱신되면 카메라를 직접 옮겨줘야 한다.
  @override
  void didUpdateWidget(FestivalBoothMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final latChanged = oldWidget.festivalLat != widget.festivalLat;
    final lngChanged = oldWidget.festivalLng != widget.festivalLng;
    if ((latChanged || lngChanged) &&
        widget.festivalLat != null &&
        widget.festivalLng != null) {
      _mapController?.animateCamera(
        CameraUpdate.newLatLng(LatLng(widget.festivalLat!, widget.festivalLng!)),
      );
    }
  }

  Future<void> _fetchBooths() async {
    // 이미 지도를 보여주고 있으면(당겨서 새로고침) 그대로 둔다 — 스켈레톤으로 바꾸면
    // 지도가 새로 만들어져 보던 위치와 확대 정도가 사라진다
    if (mounted && !_hasLoaded) setState(() { _isLoading = true; _error = null; });
    try {
      final list = await sl<FestivalDetailService>().fetchBooths(widget.festivalId);
      debugPrint('[BoothMap] 부스 ${list.length}개 로드됨 (festivalId=${widget.festivalId})');
      if (mounted) {
        setState(() {
          _booths = list;
          _isLoading = false;
          _hasLoaded = true;
          _error = null;
        });
        try {
          await _buildMarkers();
        } catch (e) {
          debugPrint('[BoothMap] 마커 생성 오류: $e');
        }
      }
    } catch (e) {
      debugPrint('[BoothMap] API 오류: $e');
      if (!mounted) return;
      if (_hasLoaded) {
        context.showErrorSnackbar(fetchFailureText(e));
      } else {
        setState(() { _isLoading = false; _error = e; });
      }
    }
  }

  // [interactive]가 true일 때만("내 위치" 버튼) 권한 안내 바텀시트를 띄우고
  // 시스템 권한 다이얼로그를 요청한다. false(화면 진입·앱 재개 시 자동 확인)면
  // 사용자 제스처 없이 현재 권한 상태만 조용히 확인한다.
  Future<void> _getUserLocation({bool interactive = true}) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _locationPermanentlyDenied = true);
        return;
      }

      if (permission == LocationPermission.denied) {
        if (!interactive) return;
        if (!mounted) return;
        final proceed = await PermissionRationale.showLocation(context);
        if (!proceed) return;
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.deniedForever) {
          if (mounted) setState(() => _locationPermanentlyDenied = true);
          return;
        }
        if (permission == LocationPermission.denied) {
          return;
        }
      }

      // 권한 자체는 정상이니 배너(권한 문제 안내)는 내린다 — 기기 위치
      // 서비스가 꺼져 있어도 그건 별개 상태라 이 배너로 안내할 대상이 아니다.
      if (mounted) setState(() => _locationPermanentlyDenied = false);

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (interactive) _notifyLocationProblem('booth_map_location_service_off');
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high));
      if (mounted) setState(() => _userPosition = pos);
    } catch (e) {
      debugPrint('[BoothMap] 위치 정보 로드 실패: $e');
      if (interactive) _notifyLocationProblem('booth_map_location_unavailable');
    }
  }

  void _notifyLocationProblem(String messageKey) {
    if (mounted) context.showErrorSnackbar(messageKey.tr());
  }

  // 권한을 아직 받지 않았을 때 지도 위에 두는 "내 위치" 버튼 — 허용 후에는 지도 자체의
  // 내 위치 버튼이 나타난다
  Future<void> _onMyLocationPressed() async {
    await _getUserLocation();
    // 안내 시트·시스템 권한 창을 기다리는 사이 화면을 떠났으면 지도 컨트롤러가 이미 해제됐다
    if (!mounted) return;
    final pos = _userPosition;
    if (pos == null) return;
    await _mapController?.animateCamera(
      CameraUpdate.newLatLng(LatLng(pos.latitude, pos.longitude)),
    );
  }

  Future<void> _buildMarkers() async {
    // await 도중 refresh()가 다시 호출되면 _booths 필드가 새 리스트로
    // 재할당될 수 있어 로컬로 스냅샷을 캡처 — 아래에서 계속 이 스냅샷만 사용
    final booths = _booths;
    // 부스마다 이미지 다운로드+마커 생성이 독립적이므로 병렬로 처리 —
    // 순차 await는 부스 수만큼 네트워크 왕복 시간이 그대로 누적됨
    final icons = await Future.wait(booths.map(BoothMarkerFactory.create));
    final markers = <Marker>{
      for (var i = 0; i < booths.length; i++)
        Marker(
          markerId: MarkerId('booth_${booths[i].id}'),
          position: LatLng(booths[i].latitude, booths[i].longitude),
          icon: icons[i],
          infoWindow: InfoWindow(
            title: booths[i].name,
            snippet: booths[i].boothTypeName +
                (booths[i].description != null ? ' · ${booths[i].description}' : ''),
          ),
        ),
    };
    // 마커 계산이 끝나기 전에 새로운 fetch가 _booths를 이미 교체했다면
    // 이 결과는 낡은 스냅샷 기준이므로 버린다 — 그 fetch의 _buildMarkers()가
    // 곧 올바른 마커로 다시 채운다.
    if (mounted && identical(_booths, booths)) setState(() => _markers = markers);
  }

  bool get _hasKnownLocation =>
      (widget.festivalLat != null && widget.festivalLng != null) || _booths.isNotEmpty;

  LatLng get _initialPosition {
    if (widget.festivalLat != null && widget.festivalLng != null) {
      return LatLng(widget.festivalLat!, widget.festivalLng!);
    }
    if (_booths.isNotEmpty) {
      return LatLng(_booths.first.latitude, _booths.first.longitude);
    }
    return const LatLng(37.5665, 126.9780);
  }

  @override
  void dispose() {
    AppEvents.appResumed.removeListener(_onAppResumed);
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return SurfaceCard(
      margin: const EdgeInsets.all(AppDimens.paddingHorizontal),
      shadowAlpha: 0.1,
      clipContent: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(colors),
          _buildBody(),
        ],
      ),
    );
  }

  Widget _buildHeader(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: [
          Icon(Icons.store_rounded, size: 15, color: colors.activate),
          const SizedBox(width: AppDimens.space8),
          Text('booth_map_title'.tr(),
              style: TextStyle(
                  fontSize: AppDimens.fontSizeLg,
                  fontWeight: FontWeight.w700,
                  color: colors.textTitle)),
          // 등록된 부스가 있을 때만 범례를 보여준다 — 빈 상태에서 색상 범례부터
          // 먼저 보여주면 아직 아무것도 없는데 뭔가 있는 것처럼 앞서가 보임
          if (_booths.isNotEmpty) ...[
            const SizedBox(width: AppDimens.space10),
            _LegendDot(color: AppColors.boothFood, label: 'booth_food'.tr()),
            const SizedBox(width: AppDimens.space8),
            _LegendDot(color: AppColors.boothAlcohol, label: 'booth_alcohol'.tr()),
            const SizedBox(width: AppDimens.space8),
            _LegendDot(color: AppColors.boothEvent, label: 'booth_event'.tr()),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return _buildSkeleton();
    }
    final error = _error;
    if (error != null) {
      // 고정 높이로 감싸면 다시 시도 버튼이 잘려 안 보인다 — 최소 높이만 둔다
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: ResponsiveSize(context).w(200)),
        child: ErrorState.network(
          error,
          operationErrorKey: 'load_error',
          onRetry: _fetchBooths,
        ),
      );
    }
    // 페스티벌 좌표도, 부스도 없어 지도를 그릴 근거가 전혀 없는 경우 —
    // 이럴 때 임의 좌표(서울시청)를 실제 위치처럼 보여주면 사용자를 오도한다.
    if (!_hasKnownLocation) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text('booth_map_location_unavailable'.tr(),
              style: TextStyle(color: context.appColors.textSecondary)),
        ),
      );
    }
    // 부스가 없어도 페스티벌 위치를 중심으로 지도는 보여준다 (마커만 없음)
    return Column(
      children: [
        if (_locationPermanentlyDenied) _buildLocationDeniedBanner(),
        _buildMap(),
      ],
    );
  }

  Widget _buildLocationDeniedBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: context.appColors.error.withValues(alpha: 0.08),
      child: PermissionOffBanner(
        icon: Icons.location_off_rounded,
        message: 'booth_map_location_denied'.tr(),
        onOpenSettings: AppSettingsNavigator.openLocationSettings,
        fontSize: 12,
      ),
    );
  }

  Widget _buildSkeleton() {
    final skeletonHeight = ResponsiveSize(context).w(300);
    return SizedBox(
      height: skeletonHeight,
      child: Stack(
        children: [
          SkeletonBox(height: skeletonHeight, borderRadius: BorderRadius.zero),
          const Positioned(
            top: 70, left: 60,
            child: SkeletonBox(width: 32, height: 32, borderRadius: BorderRadius.all(Radius.circular(16))),
          ),
          const Positioned(
            top: 140, left: 180,
            child: SkeletonBox(width: 32, height: 32, borderRadius: BorderRadius.all(Radius.circular(16))),
          ),
          const Positioned(
            top: 200, left: 110,
            child: SkeletonBox(width: 32, height: 32, borderRadius: BorderRadius.all(Radius.circular(16))),
          ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    return SizedBox(
      height: ResponsiveSize(context).w(340),
      child: Stack(
        children: [
          _buildGoogleMap(),
          if (_userPosition == null && !_locationPermanentlyDenied)
            Positioned(
              right: AppDimens.space12,
              bottom: AppDimens.space12,
              child: _buildMyLocationButton(),
            ),
        ],
      ),
    );
  }

  Widget _buildMyLocationButton() {
    final colors = context.appColors;
    return Material(
      color: colors.surface,
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        onPressed: _onMyLocationPressed,
        tooltip: 'perm_loc_title'.tr(),
        icon: Icon(Icons.my_location_rounded, color: colors.activate),
      ),
    );
  }

  Widget _buildGoogleMap() {
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: _initialPosition,
        zoom: 17,
      ),
      markers: _markers,
      myLocationEnabled: _userPosition != null,
      myLocationButtonEnabled: _userPosition != null,
      onMapCreated: (c) => _mapController = c,
      zoomControlsEnabled: false,
      // SingleChildScrollView 안에 있어 EagerGestureRecognizer 없이는
      // 지도 팬/줌 제스처가 부모 스크롤과 경쟁하다 묻힘 — 제거 금지
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(
          () => EagerGestureRecognizer(),
        ),
      },
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Text(label,
            style: TextStyle(
                fontSize: AppDimens.fontSizeXxs,
                color: context.appColors.textSecondary)),
      ],
    );
  }
}
