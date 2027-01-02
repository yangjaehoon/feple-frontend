import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:collection/collection.dart';
import 'package:feple/app.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/model/content_type.dart';
import 'package:feple/screen/notification/notification_destination.dart';
import 'package:flutter/widgets.dart';

/// 공유 딥링크(`feple://festival/123`, `feple://post/456`, `feple://artist/789`)를
/// 받아 해당 화면으로 이동시킨다.
///
/// 커스텀 URL 스킴이라 카카오톡 등 메신저에서 링크로 인식되지 않을 수 있고
/// 앱 미설치 시 아무 동작도 하지 않는다(웹 폴백 불가) — 도메인이 생기면
/// Universal/App Links로 교체해야 한다. 라우팅 규칙은 FCM 알림 탭 처리
/// (`FcmNavigationHandler`)와 `resolveContentDestination`을 공유한다.
class DeepLinkHandler {
  DeepLinkHandler({AppLinks? appLinks}) : _appLinks = appLinks ?? AppLinks();

  /// 이 시간이 지나도 화면이 준비되지 않으면 링크를 포기한다.
  static const _navigatorTimeout = Duration(seconds: 10);

  final AppLinks _appLinks;

  /// 가장 최근 링크의 순번. 여는 사이 다른 링크를 누르면 마지막 것만 연다.
  int _latestRequest = 0;
  StreamSubscription<Uri>? _subscription;

  /// 앱이 완전히 종료된 상태에서 링크로 처음 열린 경우와 실행 중에 링크를
  /// 탭한 경우 둘 다 처리한다. uriLinkStream이 첫 구독 시 콜드스타트 링크를
  /// 이미 한 번 재생해주므로(app_links 네이티브 구현) getInitialLink()를
  /// 따로 호출하면 같은 링크가 두 번 처리(화면 중복 push)된다 — 호출하지 않는다.
  ///
  /// 링크는 [ready]가 끝난 뒤에 연다. 저장된 로그인과 앱 설정을 읽기 전에 열면 로그인한
  /// 사람에게 게스트용 화면이 뜨거나, 점검·강제 업데이트 화면 위에 콘텐츠가 올라간다.
  /// 구독 자체는 일찍 해야 한다 — 플러그인은 구독 전에 온 링크를 첫 번째 것만 보관한다.
  ///
  /// [canNavigate]가 false면(점검·강제 업데이트 화면) 그 위에 화면을 올리지 않고 링크를 버린다.
  void init({
    required Future<void> ready,
    required bool Function() canNavigate,
  }) {
    _subscription = _appLinks.uriLinkStream.listen(
      (uri) => _handleUri(uri, ready, canNavigate),
      onError: (e) => debugPrint('[DeepLink] 링크 스트림 오류: $e'),
    );
  }

  void dispose() {
    _subscription?.cancel();
  }

  Future<void> _handleUri(
    Uri uri,
    Future<void> ready,
    bool Function() canNavigate,
  ) async {
    // 카카오·구글 로그인 결과 URL도 여기로 온다. 인증 코드가 들어 있어 로그에도 남기지 않는다.
    if (uri.scheme != ContentType.deepLinkScheme) return;
    final type = _parseContentType(uri.host);
    final id = uri.pathSegments.isEmpty ? null : int.tryParse(uri.pathSegments.first);
    if (type == null || id == null) {
      debugPrint('[DeepLink] 처리 불가한 링크: $uri');
      return;
    }

    final request = ++_latestRequest;
    try {
      await ready;
      if (request != _latestRequest) return;
      final screen = await resolveContentDestination(type, id);
      final nav = await _waitForNavigator();
      if (request != _latestRequest) return;
      if (nav == null || !canNavigate()) {
        debugPrint('[DeepLink] 지금은 이동할 수 없는 화면: $uri');
        return;
      }
      unawaited(nav.push(rootNavigatorRoute(screen)));
    } catch (e) {
      debugPrint('[DeepLink] 이동 실패: $e');
    }
  }

  /// 꺼진 앱이 링크로 열리면 링크가 Navigator보다 먼저 올 수 있다 — MaterialApp은 번역을
  /// 다 읽은 뒤에야 Navigator를 만든다. 그때까지 프레임마다 확인하며 기다린다.
  Future<NavigatorState?> _waitForNavigator() async {
    final waited = Stopwatch()..start();
    while (App.navigatorKey.currentState == null &&
        waited.elapsed < _navigatorTimeout) {
      await WidgetsBinding.instance.endOfFrame;
    }
    return App.navigatorKey.currentState;
  }

  ContentType? _parseContentType(String host) => ContentType.values
      .firstWhereOrNull((type) => type.pathSegment == host);
}
