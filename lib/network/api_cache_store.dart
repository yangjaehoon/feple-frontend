import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_cache_policy.dart';

/// 응답 캐시를 전혀 쓰지 않을 GET 요청에 붙이는 `RequestOptions.extra` 키 —
/// 읽기·저장·오프라인 폴백을 모두 건너뛴다. 옛 응답을 보여주느니 실패하는 편이
/// 나은 요청(닉네임 중복확인 등)에 쓴다. 최신화만 필요하고 오프라인일 땐
/// 캐시로 폴백해도 되면 `refresh` 플래그를 쓴다.
const skipCacheExtraKey = 'skipCache';

/// DioClient 인터셉터에 연결되는 범용 GET 응답 캐시 (URL 문자열 → raw JSON).
/// 모든 GET 요청에 자동 적용되며 호출부 수정이 필요 없다 (SWR 스타일).
/// - 1차: 앱 메모리 (동기 조회, 앱 재시작 시 초기화, LRU 상한 있음)
/// - 2차: SharedPreferences 인스턴스 (init() 후 동기 조회 가능 — 내부가 메모리 맵)
/// - 3차: SharedPreferences 비동기 (init() 전 fallback)
///
/// [FestivalCacheService](../service/festival_cache_service.dart)와는 다른
/// 캐시다 — 그쪽은 페스티벌 화면이 프리패치/오프라인 폴백을 위해 명시적으로
/// 호출하는 타입 있는 모델 캐시이고, 이 클래스는 인터셉터가 자동으로 관리하는
/// 범용 캐시다. 같은 데이터가 양쪽에 중복 저장될 수 있으며 의도된 것이다.
class ApiCacheStore {
  static const _prefix = 'api_cache_';

  // 메모리 캐시 LRU 상한 — 커서 페이지네이션(?cursor=...)마다 새 URL 키가
  // 생기므로 상한이 없으면 긴 세션에서 무한 증가한다.
  static const _maxMemEntries = 256;
  // 영속 캐시 엔트리 수 상한 — SharedPreferences는 앱 시작 시 전체를 메모리에
  // 로드하므로 엔트리가 계속 쌓이면 콜드스타트가 앱 수명에 비례해 느려진다.
  static const _maxPersistedEntries = 400;
  // 개별 응답이 이 크기를 넘으면 SharedPreferences에 쓰지 않고 메모리 캐시로만
  // 유지한다 (presigned URL 포함 대형 리스트 응답이 디스크에 쌓이는 것 방지).
  static const _maxPersistedEntryBytes = 256 * 1024;

  static final Map<String, _Entry> _mem = {};
  static SharedPreferences? _prefs;

  // 무효화가 일어날 때마다 오르는 번호와, 패턴별 마지막 무효화 번호.
  // 무효화보다 먼저 출발한 조회가 늦게 도착해 지운 캐시를 되살리는 것을 막는다.
  static int _revision = 0;
  static int _clearedAt = 0;
  static final Map<String, int> _invalidatedAt = {};

  /// 요청을 보내기 전에 읽어 두었다가 [put]의 `requestedAt`으로 넘긴다.
  static int get revision => _revision;

  static bool _isInvalidatedSince(int requestedAt, String url) =>
      _clearedAt > requestedAt ||
      _invalidatedAt.entries.any(
        (e) => e.value > requestedAt && ApiCachePolicy.matches(url, e.key),
      );

  static String _key(String url) => '$_prefix$url';

  static bool _expired(String url, int ts) =>
      DateTime.now().millisecondsSinceEpoch - ts > ApiCachePolicy.ttlMsFor(url);

  /// main()에서 AppPreferences.init() 직후 호출.
  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    // 만료분 정리·상한 초과분 제거는 순수 하우스키핑 — getSync/get이 조회
    // 시점마다 만료를 다시 검사하므로 콜드스타트를 막을 이유가 없다.
    // 캐시가 커진 기기(업데이트 직후)에서 이 루프가 시작을 지연시키지 않도록 백그라운드로.
    unawaited(_pruneAndCapPersisted());
  }

  /// 테스트 전용 — 메모리 캐시와 _prefs 초기화
  @visibleForTesting
  static void clearForTesting() {
    _mem.clear();
    _prefs = null;
    _clearedAt = 0;
    _invalidatedAt.clear();
  }

  /// 로그아웃하거나 설정에서 캐시를 지울 때 호출. 이 캐시는 URL만으로 키를 잡아 유저 구분이 없으므로,
  /// 같은 기기에서 다른 계정으로 재로그인하면(회원탈퇴 후 재가입 포함)
  /// 이전 계정의 인증·좋아요·팔로우 등 응답이 새 계정에 그대로 노출될 수
  /// 있다 — 로그아웃 시점에 전부 비워 계정 간 데이터 유출을 막는다.
  static Future<void> clearAll() async {
    _clearedAt = ++_revision;
    _invalidatedAt.clear(); // 전체 삭제 번호가 이전 패턴별 번호를 모두 덮는다
    _mem.clear();
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
      await _removeAll(prefs, keys);
    } catch (_) {}
  }

  /// 하나씩 기다리지 않고 한꺼번에 지운다 — remove는 호출 즉시 조회 결과에 반영되므로,
  /// 지우는 도중의 [getSync]가 아직 안 지워진 값을 메모리로 되살릴 틈이 없다.
  static Future<void> _removeAll(SharedPreferences prefs, List<String> keys) =>
      Future.wait(keys.map(prefs.remove));

  /// [requestedAt]은 요청을 보낼 때의 [revision]. 그 뒤로 이 URL이 무효화됐다면
  /// 변경 전(또는 이전 계정)의 응답일 수 있으므로 저장하지 않는다.
  static Future<void> put(String url, dynamic data, {int? requestedAt}) async {
    if (requestedAt != null && _isInvalidatedSince(requestedAt, url)) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    _memPut(url, _Entry(data, ts));
    try {
      final encoded = jsonEncode({'data': data, 'ts': ts});
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      if (encoded.length > _maxPersistedEntryBytes) {
        // 대형 응답 — 메모리 캐시로만 유지하고 기존 영속본은 제거
        await prefs.remove(_key(url));
        return;
      }
      await prefs.setString(_key(url), encoded);
    } catch (_) {}
  }

  /// 동기 조회 — _mem → _prefs 순서.
  static dynamic getSync(String url) => _lookup(url)?.data;

  /// 서버 응답을 기다리지 않고 바로 보여줘도 될 만큼 최근에 저장된 값. 더 오래됐으면
  /// null을 돌려주되 지우지 않는다 — 오프라인 폴백([get])에는 쓸 수 있다.
  static dynamic getInstantSync(String url) {
    final entry = _lookup(url);
    if (entry == null) return null;
    final age = DateTime.now().millisecondsSinceEpoch - entry.ts;
    return age > ApiCachePolicy.instantMsFor(url) ? null : entry.data;
  }

  static _Entry? _lookup(String url) {
    // 1차: 메모리
    final e = _mem[url];
    if (e != null) {
      if (_expired(url, e.ts)) {
        _mem.remove(url);
      } else {
        _memPut(url, e); // LRU: 최근 사용으로 이동
        return e;
      }
    }

    // 2차: SharedPreferences 인스턴스 (init() 후 사실상 동기)
    final prefs = _prefs;
    if (prefs == null) return null;
    final raw = prefs.getString(_key(url));
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final ts = (map['ts'] as num).toInt();
      if (_expired(url, ts)) {
        prefs.remove(_key(url));
        return null;
      }
      final entry = _Entry(map['data'], ts);
      _memPut(url, entry);
      return entry;
    } catch (_) {
      return null;
    }
  }

  /// 뮤테이션(POST/PUT/PATCH/DELETE) 성공 시 관련 캐시 무효화.
  /// DioClient의 onResponse에서 GET이 아닌 성공 응답에 호출됨.
  static Future<void> invalidateFor(String requestUrl) async {
    final patterns = ApiCachePolicy.invalidationPatternsFor(requestUrl);
    if (patterns.isEmpty) return;
    _revision++;
    for (final p in patterns) {
      _invalidatedAt[p] = _revision;
    }
    for (final p in patterns) {
      _mem.removeWhere((url, _) => ApiCachePolicy.matches(url, p));
      try {
        final prefs = _prefs ?? await SharedPreferences.getInstance();
        final keys = prefs
            .getKeys()
            .where((k) => k.startsWith(_prefix) && ApiCachePolicy.matches(k, p))
            .toList();
        await _removeAll(prefs, keys);
      } catch (_) {}
    }
  }

  /// 비동기 조회 — getSync() 실패 시 SharedPreferences를 직접 읽는 fallback
  static Future<dynamic> get(String url) async {
    final sync = getSync(url);
    if (sync != null) return sync;

    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(url));
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final ts = (map['ts'] as num).toInt();
      if (_expired(url, ts)) {
        await prefs.remove(_key(url));
        return null;
      }
      _memPut(url, _Entry(map['data'], ts));
      return map['data'];
    } catch (_) {
      return null;
    }
  }

  /// LRU 삽입 — 이미 있으면 제거 후 재삽입해 '최근 사용' 위치(맨 뒤)로 옮기고,
  /// 상한 초과 시 가장 오래 안 쓰인 항목(맨 앞)을 버린다.
  static void _memPut(String url, _Entry entry) {
    _mem.remove(url);
    _mem[url] = entry;
    if (_mem.length > _maxMemEntries) {
      _mem.remove(_mem.keys.first);
    }
  }

  /// 앱 시작 시 1회 — 만료된 영속 캐시를 정리하고, 그래도 상한을 넘으면
  /// 오래된 순으로 잘라낸다.
  static Future<void> _pruneAndCapPersisted() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final keys =
          prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
      final survivors = <({String key, int ts})>[];
      for (final k in keys) {
        final raw = prefs.getString(k);
        int? ts;
        if (raw != null) {
          try {
            ts = ((jsonDecode(raw) as Map<String, dynamic>)['ts'] as num)
                .toInt();
          } catch (_) {
            ts = null;
          }
        }
        final url = k.substring(_prefix.length);
        if (ts == null || _expired(url, ts)) {
          await prefs.remove(k);
        } else {
          survivors.add((key: k, ts: ts));
        }
      }
      if (survivors.length > _maxPersistedEntries) {
        survivors.sort((a, b) => a.ts.compareTo(b.ts)); // 오래된 것 먼저
        final removeCount = survivors.length - _maxPersistedEntries;
        for (var i = 0; i < removeCount; i++) {
          await prefs.remove(survivors[i].key);
        }
      }
    } catch (_) {}
  }
}

class _Entry {
  final dynamic data;
  final int ts;
  const _Entry(this.data, this.ts);
}
