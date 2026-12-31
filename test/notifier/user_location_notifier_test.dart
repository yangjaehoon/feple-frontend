import 'package:feple/screen/main/tab/search/festival_information/user_location_notifier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakeGeolocator extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  _FakeGeolocator(this.permission, {this.afterRequest});

  LocationPermission permission;
  final LocationPermission? afterRequest;
  bool serviceEnabled = true;
  bool positionFails = false;
  int requestCount = 0;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return permission = afterRequest ?? permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    if (positionFails) throw Exception('timeout');
    return Position(
      latitude: 37.5,
      longitude: 127.0,
      timestamp: DateTime(2026),
      accuracy: 1,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

void main() {
  late GeolocatorPlatform original;
  setUp(() => original = GeolocatorPlatform.instance);
  tearDown(() => GeolocatorPlatform.instance = original);

  _FakeGeolocator use(_FakeGeolocator fake) {
    GeolocatorPlatform.instance = fake;
    return fake;
  }

  test('loadIfGranted — 권한이 없으면 묻지 않는다', () async {
    final geo = use(_FakeGeolocator(LocationPermission.denied));
    final notifier = UserLocationNotifier();

    await notifier.loadIfGranted();

    expect(geo.requestCount, 0);
    expect(notifier.position, isNull);
    expect(notifier.permanentlyDenied, false);
  });

  test('request — 안내에 동의하면 권한을 묻고 위치를 불러온다', () async {
    final geo = use(_FakeGeolocator(LocationPermission.denied,
        afterRequest: LocationPermission.whileInUse));
    final notifier = UserLocationNotifier();

    expect(await notifier.request(showRationale: () async => true), isNull);

    expect(geo.requestCount, 1);
    expect(notifier.position, isNotNull);
  });

  test('request — 안내를 거절하면 권한을 묻지 않는다', () async {
    final geo = use(_FakeGeolocator(LocationPermission.denied));
    final notifier = UserLocationNotifier();

    expect(await notifier.request(showRationale: () async => false), isNull);

    expect(geo.requestCount, 0);
  });

  test('영구 거부로 표시됐다가 설정에서 허용하면 풀린다', () async {
    final geo = use(_FakeGeolocator(LocationPermission.deniedForever));
    final notifier = UserLocationNotifier();

    await notifier.loadIfGranted();
    expect(notifier.permanentlyDenied, true);

    geo.permission = LocationPermission.whileInUse;
    await notifier.loadIfGranted();
    expect(notifier.permanentlyDenied, false);
    expect(notifier.position, isNotNull);
  });

  test('request — 권한 외의 이유로 실패하면 안내할 문구 키를 돌려준다', () async {
    final geo = use(_FakeGeolocator(LocationPermission.whileInUse))
      ..serviceEnabled = false;
    final notifier = UserLocationNotifier();
    Future<String?> request() =>
        notifier.request(showRationale: () async => true);

    expect(await request(), 'booth_map_location_service_off');

    geo
      ..serviceEnabled = true
      ..positionFails = true;
    expect(await request(), 'booth_map_location_unavailable');
  });
}
