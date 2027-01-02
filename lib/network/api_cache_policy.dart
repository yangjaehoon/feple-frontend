/// API 응답 캐시의 엔드포인트별 규칙 — 얼마나 유지할지(TTL)와 어떤 변경 요청이 어떤
/// 캐시를 지우는지(무효화). 저장과 조회는 [ApiCacheStore](api_cache_store.dart)가 맡는다.
///
/// 새 API를 추가할 때:
/// - GET: 기본 TTL(7일)이 길면 [_ttlTable]에 행을 추가한다. 오프라인에서는 오래된
///   값이라도 보여주고 싶으면 대신 [_instantTable]에 추가한다.
/// - POST/PUT/PATCH/DELETE: 바뀌는 데이터를 보여주는 GET이 있으면
///   [_invalidationTable]에 행을 추가한다. 빠뜨리면 변경 후에도 옛 화면이 남는다.
abstract final class ApiCachePolicy {
  // 엔드포인트 특성별 TTL(ms) 테이블 — 위에서부터 첫 매치 우선.
  // 새 엔드포인트 TTL 추가 시 이 표에 행만 추가하면 됨 (분기 추가 불필요).
  static const _ttlTable = <(List<String> patterns, int ttlMs)>[
    (['/notifications'], 2 * 60 * 1000), // 실시간성 높은 상태값 — 2분
    // 신규 등록된 아티스트/페스티벌이 기본 TTL(7일)까지 검색에 안 잡히면
    // 안 되므로 짧게 유지 — 10분
    (['/search'], 10 * 60 * 1000),
    (['/liked', '/follow', '/attending', '/scraped'], 10 * 60 * 1000), // 10분
    (['/posts', '/comments'], 30 * 60 * 1000), // 게시글·댓글 — 30분
    (['/weather'], 3 * 60 * 60 * 1000), // 3시간
    // 페스티벌 당일 콘텐츠 (타임테이블, 세트리스트, 스케줄) — 12시간
    (['/timetable', '/setlist', '/schedule'], 12 * 60 * 60 * 1000),
    // 텍스트 데이터 — presigned URL 없음 — 30일
    (['/songs'], 30 * 24 * 60 * 60 * 1000),
    // presigned URL 포함 — 백엔드 TTL(7일)보다 짧게 유지 — 6시간
    (['/photos', '/diaries'], 6 * 60 * 60 * 1000),
    // 상태 변경 + presigned URL — 1시간
    (['/certifications'], 60 * 60 * 1000),
  ];

  // 기본값: 페스티벌 목록/상세, 아티스트, 유저 프로필 등 — 7일
  static const _defaultTtlMs = 7 * 24 * 60 * 60 * 1000;

  /// 엔드포인트 특성에 맞는 TTL 반환 (단위: ms)
  static int ttlMsFor(String url) {
    final path = _pathOf(url);
    for (final (patterns, ttlMs) in _ttlTable) {
      if (patterns.any(path.contains)) return ttlMs;
    }
    return _defaultTtlMs;
  }

  // 저장된 값을 서버 응답보다 먼저 보여줘도 되는 기간(ms). 새 항목이 계속 생기는
  // 목록은 짧게 잡아 최대 7일 전 목록이 먼저 보이지 않게 한다. 이 기간이 지나도
  // TTL 안이면 지우지 않고 오프라인이거나 서버 오류일 때 쓴다. 표에 없으면 TTL과 같다.
  static const _instantTable = <(List<String> patterns, int instantMs)>[
    (
      [
        '/artists$exactPathMark',
        '/festivals$exactPathMark',
        '/festivals/page$exactPathMark',
        '/notices$exactPathMark',
      ],
      10 * 60 * 1000,
    ),
  ];

  /// 저장한 지 이 시간(ms) 안이면 서버 응답을 기다리지 않고 바로 보여준다.
  static int instantMsFor(String url) => _instantLimitFor(url) ?? ttlMsFor(url);

  /// 저장된 값이 있어도 오래됐으면 서버에 먼저 묻는 URL인지. 서버가 오류를 내면
  /// 호출부는 미뤄 둔 저장값으로 대신해야 한다.
  static bool hasInstantLimit(String url) => _instantLimitFor(url) != null;

  static int? _instantLimitFor(String url) {
    for (final (patterns, instantMs) in _instantTable) {
      if (patterns.any((p) => matches(url, p))) return instantMs;
    }
    return null;
  }

  static const exactPathMark = r'$';

  // 뮤테이션 URL(path) → 무효화할 캐시 URL 패턴 테이블 — 위에서부터 첫 매치 우선.
  // 유저 차단(/users/(\d+)/block)처럼 캐시된 게시글·댓글 목록도 함께
  // 무효화해야 하는 경우(차단 전 캐시가 TTL 동안 남아 차단한 유저의
  // 콘텐츠가 계속 보이는 것을 방지) 여러 패턴을 함께 반환한다.
  // 게시글 좋아요/스크랩은 상세(/posts/{id})뿐 아니라 모든 목록 응답의
  // likeCount·scrapCount도 바뀌므로 게시글 캐시를 모두 무효화한다.
  // 새 뮤테이션 엔드포인트 추가 시 이 표에 행만 추가하면 됨.
  static final _invalidationTable =
      <(RegExp pattern, List<String> Function(RegExpMatch) invalidations)>[
    (RegExp(r'/festivals/(\d+)/like'),
        (m) => ['/festivals/${m.group(1)}/liked', '/liked-festivals']),
    (RegExp(r'/festivals/(\d+)/attending'),
        // 참석 인원은 상세 응답에 담긴다 — 타임테이블 등 하위 경로는 그대로 둔다
        (m) => ['/festivals/${m.group(1)}/attending', '/festivals/${m.group(1)}$exactPathMark']),
    (RegExp(r'/festivals/(\d+)/artists/'),
        (m) => ['/festivals/${m.group(1)}/setlist']),
    (RegExp(r'/festivals$'), (_) => ['/festivals']),
    (RegExp(r'/artists/(\d+)/follow'),
        (m) => ['/artists/${m.group(1)}/follow', '/following']),
    (RegExp(r'/artists/(\d+)/photos'),
        (m) => ['/artists/${m.group(1)}/photos']),
    (RegExp(r'/song-requests'), (_) => ['/song-requests']),
    (RegExp(r'/posts/(\d+)/like'), (_) => ['/posts', '/liked-posts']),
    (RegExp(r'/posts/(\d+)/scrap'), (_) => ['/posts', '/scrapped']),
    (RegExp(r'/view'), (_) => const <String>[]), // 조회수 — 무효화 불필요
    (RegExp(r'/posts'), (_) => ['/posts']),
    // 좋아요 여부가 담기는 목록(/comments/post/{postId})의 게시글 id를 요청 URL로는
    // 알 수 없어 댓글 캐시를 모두 지운다
    (RegExp(r'/comments/(\d+)/(like|report)'), (_) => ['/comments']),
    // 댓글 수는 게시글 목록·상세 응답에 담긴다
    (RegExp(r'/comments'), (_) => ['/comments', '/posts', '/liked-posts']),
    (RegExp(r'/notifications'), (_) => ['/notifications']),
    (RegExp(r'/certifications'), (_) => ['/certifications']),
    // 업로드 URL 발급일 뿐 일기는 그대로 — 이어지는 업로드가 실패해도 목록은 남아야 한다
    (RegExp(r'/diaries/presign'), (_) => const <String>[]),
    // 내 목록·상세뿐 아니라 프로필의 공개 일기 목록에도 함께 노출된다
    (RegExp(r'/diaries'), (_) => ['/diaries']),
    // 나이 확인 여부는 유저 응답에 담기는데 이 URL에는 유저 id가 없다
    (RegExp(r'/auth/age-verification'), (_) => ['/users']),
    (RegExp(r'/users/(\d+)/block'), (m) =>
        ['/users/${m.group(1)}', '/users/blocked', '/posts', '/comments']),
    // 내 프로필은 /users/me로도 캐시된다
    (RegExp(r'/users/(me|\d+)'),
        (m) => ['/users/${m.group(1)}', '/users/me']),
  ];

  /// 변경 요청 [url]이 성공했을 때 무효화할 캐시 URL 패턴. 없으면 빈 목록.
  static List<String> invalidationPatternsFor(String url) {
    final path = _pathOf(url);
    for (final (pattern, invalidations) in _invalidationTable) {
      final m = pattern.firstMatch(path);
      if (m != null) return invalidations(m);
    }
    return [];
  }

  static final _endsWithId = RegExp(r'/\d+$');

  /// 무효화 패턴이 URL의 세그먼트 경계에서 매칭되는지 검사한다.
  /// `/posts/3`은 `/posts/3`·`/posts/3/liked`·`/posts/3?x`에는 매치되지만
  /// `/posts/30`에는 매치되지 않도록 — 단순 contains의 인접 숫자 오매치를 막는다.
  /// [exactPathMark]로 끝나는 패턴은 그 경로에만 매치된다 — 하위 경로도, 다른 자원에
  /// 딸린 경로(`/artists$`에 대한 `/festivals/3/artists`)도 제외한다.
  static bool matches(String url, String pattern) {
    if (pattern.endsWith(exactPathMark)) {
      final path = _pathOf(url);
      final target =
          pattern.substring(0, pattern.length - exactPathMark.length);
      if (!path.endsWith(target)) return false;
      final parent = path.substring(0, path.length - target.length);
      return !_endsWithId.hasMatch(parent);
    }
    final idx = url.indexOf(pattern);
    if (idx < 0) return false;
    final end = idx + pattern.length;
    if (end == url.length) return true;
    final next = url[end];
    return next == '/' || next == '?' || next == '&' || next == '#';
  }

  /// TTL/무효화 매칭은 쿼리스트링을 제외한 path 기준으로 수행한다 —
  /// `?keyword=/search` 처럼 쿼리에 들어간 문자열이 엔드포인트 패턴에
  /// 잘못 매치되는 것을 막는다.
  static String _pathOf(String url) {
    final path = Uri.tryParse(url)?.path;
    return (path == null || path.isEmpty) ? url : path;
  }
}
