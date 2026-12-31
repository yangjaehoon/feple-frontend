import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/booth_model.dart';
import 'package:feple/screen/main/tab/search/festival_information/w_festival_booth_map.dart';
import 'package:feple/service/festival_detail_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockFestivalDetailService extends Mock implements FestivalDetailService {}

/// 위치 권한 상태를 정해 두고 요청 횟수를 세는 가짜 플랫폼
class _FakeGeolocator extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  _FakeGeolocator(this.permission);

  LocationPermission permission;
  int requestCount = 0;
  int positionCount = 0;
  bool serviceEnabled = true;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    positionCount++;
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

BoothModel _booth({
  int id = 1,
  String name = '부스',
  String boothType = 'FOOD',
  String boothTypeName = '푸드',
}) =>
    BoothModel(
      id: id,
      name: name,
      boothType: boothType,
      boothTypeName: boothTypeName,
      latitude: 37.5665,
      longitude: 126.9780,
      // imageUrl을 지정하면 BoothMarkerFactory가 실제 네트워크 요청을 시도하므로
      // 테스트에서는 항상 null로 두어 기본 마커(defaultMarkerWithHue)를 쓰게 한다
      imageUrl: null,
    );

void main() {
  late MockFestivalDetailService mockService;

  setUp(() {
    mockService = MockFestivalDetailService();
    if (sl.isRegistered<FestivalDetailService>()) {
      sl.unregister<FestivalDetailService>();
    }
    sl.registerSingleton<FestivalDetailService>(mockService);
  });

  tearDown(() {
    if (sl.isRegistered<FestivalDetailService>()) {
      sl.unregister<FestivalDetailService>();
    }
  });

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('ko'), Locale('en')],
        startLocale: const Locale('ko'),
        fallbackLocale: const Locale('ko'),
        path: 'assets/translations',
        useOnlyLangCode: true,
        child: CustomThemeHolder(
          theme: CustomTheme.light,
          changeTheme: (_) {},
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FestivalBoothMap(festivalId: 1, festivalLat: 37.5, festivalLng: 127.0),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('FestivalBoothMap 로딩', () {
    testWidgets('로딩 중에는 스켈레톤을 보여준다', (tester) async {
      when(() => mockService.fetchBooths(1)).thenAnswer(
        (_) => Future.delayed(const Duration(milliseconds: 50), () => []),
      );

      await pump(tester);

      expect(find.byType(GoogleMap), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('FestivalBoothMap 에러', () {
    testWidgets('로드 실패 시 에러 상태를 보여주고 재시도하면 다시 불러온다', (tester) async {
      var callCount = 0;
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async {
        callCount++;
        if (callCount == 1) throw Exception('네트워크 오류');
        return [];
      });

      await pump(tester);
      await tester.pump();

      expect(find.text('load_error'.tr()), findsOneWidget);

      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await tester.pump();

      expect(find.byType(GoogleMap), findsOneWidget);
    });
  });

  group('FestivalBoothMap 빈 목록', () {
    testWidgets('부스가 없어도 페스티벌 위치를 중심으로 지도를 보여준다', (tester) async {
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pump();
      await tester.pump();

      expect(find.byType(GoogleMap), findsOneWidget);
    });
  });

  group('FestivalBoothMap 내 위치', () {
    late GeolocatorPlatform original;
    setUp(() => original = GeolocatorPlatform.instance);
    tearDown(() => GeolocatorPlatform.instance = original);

    // 회귀: 페스티벌 상세에 들어갈 때마다 위치 안내 시트가 떠, "나중에"를 눌러도
    // 다른 페스티벌을 열면 다시 닫아야 했다
    testWidgets('들어올 때는 권한을 묻지 않고 내 위치 버튼만 둔다', (tester) async {
      final geo = _FakeGeolocator(LocationPermission.denied);
      GeolocatorPlatform.instance = geo;
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(geo.requestCount, 0);
      expect(find.byIcon(Icons.my_location_rounded), findsOneWidget);
    });

    testWidgets('내 위치 버튼을 누르면 그때 안내 시트를 띄운다', (tester) async {
      GeolocatorPlatform.instance = _FakeGeolocator(LocationPermission.denied);
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.my_location_rounded));
      await tester.pumpAndSettle();

      expect(find.text('perm_loc_allow'.tr()), findsOneWidget);
    });

    testWidgets('기기 위치 서비스가 꺼져 있으면 버튼을 눌렀을 때만 알린다', (tester) async {
      GeolocatorPlatform.instance = _FakeGeolocator(LocationPermission.whileInUse)
        ..serviceEnabled = false;
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('booth_map_location_service_off'.tr()), findsNothing);

      await tester.tap(find.byIcon(Icons.my_location_rounded));
      await tester.pump();
      await tester.pump();

      expect(find.text('booth_map_location_service_off'.tr()), findsOneWidget);
    });

    testWidgets('이미 허용돼 있으면 묻지 않고 내 위치를 표시한다', (tester) async {
      final geo = _FakeGeolocator(LocationPermission.whileInUse);
      GeolocatorPlatform.instance = geo;
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pumpAndSettle();

      expect(geo.positionCount, 1);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byIcon(Icons.my_location_rounded), findsNothing);
      expect(tester.widget<GoogleMap>(find.byType(GoogleMap)).myLocationEnabled, isTrue);
    });
  });

  group('FestivalBoothMap 위치 정보 없음', () {
    testWidgets('페스티벌 좌표도 부스도 없으면 지도 대신 안내 문구를 보여준다', (tester) async {
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('ko'), Locale('en')],
          startLocale: const Locale('ko'),
          fallbackLocale: const Locale('ko'),
          path: 'assets/translations',
          useOnlyLangCode: true,
          child: CustomThemeHolder(
            theme: CustomTheme.light,
            changeTheme: (_) {},
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: FestivalBoothMap(festivalId: 1),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(GoogleMap), findsNothing);
      expect(find.text('booth_map_location_unavailable'.tr()), findsOneWidget);
    });
  });

  group('FestivalBoothMap 지도', () {
    testWidgets('부스가 있으면 지도와 범례를 보여준다', (tester) async {
      when(() => mockService.fetchBooths(1))
          .thenAnswer((_) async => [_booth(name: '떡볶이 부스')]);

      await pump(tester);
      await tester.pump();
      await tester.pump();

      expect(find.byType(GoogleMap), findsOneWidget);
      expect(find.text('booth_food'.tr()), findsOneWidget);
      expect(find.text('booth_alcohol'.tr()), findsOneWidget);
      expect(find.text('booth_event'.tr()), findsOneWidget);
    });
  });

  group('FestivalBoothMap 위치 갱신', () {
    // GoogleMap의 initialCameraPosition은 최초 생성 시에만 반영되므로,
    // festivalLat/Lng가 뒤늦게 바뀌었을 때 didUpdateWidget이 예외 없이
    // 처리되는지 확인한다(실제 카메라 이동은 네이티브 플랫폼 뷰 동작이라
    // 위젯 테스트에서 직접 검증하기 어렵다).
    testWidgets('festivalLat/Lng가 바뀌어도 예외 없이 갱신된다', (tester) async {
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async => []);

      await pump(tester);
      await tester.pump();
      await tester.pump();

      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('ko'), Locale('en')],
          startLocale: const Locale('ko'),
          fallbackLocale: const Locale('ko'),
          path: 'assets/translations',
          useOnlyLangCode: true,
          child: CustomThemeHolder(
            theme: CustomTheme.light,
            changeTheme: (_) {},
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: FestivalBoothMap(festivalId: 1, festivalLat: 35.1, festivalLng: 129.0),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(GoogleMap), findsOneWidget);
    });
  });

  group('FestivalBoothMap 새로고침', () {
    testWidgets('refresh() 호출 시 다시 불러온다', (tester) async {
      var callCount = 0;
      when(() => mockService.fetchBooths(1)).thenAnswer((_) async {
        callCount++;
        return [];
      });

      final key = GlobalKey<FestivalBoothMapState>();
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('ko'), Locale('en')],
          startLocale: const Locale('ko'),
          fallbackLocale: const Locale('ko'),
          path: 'assets/translations',
          useOnlyLangCode: true,
          child: CustomThemeHolder(
            theme: CustomTheme.light,
            changeTheme: (_) {},
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: FestivalBoothMap(
                      key: key, festivalId: 1, festivalLat: 37.5, festivalLng: 127.0),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);

      final mapElement = tester.element(find.byType(GoogleMap));
      final refreshing = key.currentState!.refresh();
      await tester.pump();
      await refreshing;
      await tester.pump();

      expect(callCount, 2);
      // 지도를 새로 만들지 않아야 보던 위치와 확대 정도가 유지된다
      expect(tester.element(find.byType(GoogleMap)), same(mapElement));

      when(() => mockService.fetchBooths(1)).thenThrow(Exception('네트워크 오류'));
      await key.currentState!.refreshSection();
      await tester.pump();

      expect(tester.element(find.byType(GoogleMap)), same(mapElement));
      expect(find.text('err_fetch_data'.tr()), findsOneWidget);
    });
  });
}
