import 'dart:async';
import 'dart:convert';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/common/util/silent_failure.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/withdrawal_reason.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/screen/notification/notification_count_notifier.dart';
import 'package:feple/service/auth_service.dart';
import 'package:feple/service/fcm_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter/material.dart';
import '../auth/token_store.dart';
import '../model/user_model.dart';
import 'package:dio/dio.dart';

class UserProvider with ChangeNotifier {
  final UserService _userService;

  AppUser? _user;
  bool _isLoggingOut = false;
  AppUser? get user => _user;
  int? get currentUserId => _user?.id;
  String? get currentProfileImageUrl => _user?.profileImageUrl;

  late final Future<void> _initialLoad;

  /// 인증 세대. 로그인·로그아웃·프로필 반영처럼 [user]가 바뀔 때마다 올린다.
  ///
  /// 프로필 조회([fetchUserFromToken], [fetchUser])는 느린 네트워크에서
  /// 수십 초가 걸릴 수 있는데, 그 사이 사용자가 직접 로그인/로그아웃하면
  /// 뒤늦게 도착한 결과가 그걸 덮어쓴다 — 특히 낡은 토큰의 401 정리가
  /// 방금 만든 세션을 끊어버린다. 응답 시점에 세대가 달라졌으면 버린다.
  int _authGeneration = 0;
  int get authGeneration => _authGeneration;

  UserProvider(this._userService) {
    _initialLoad = _loadFromSecureStorage();
  }

  /// 생성자의 캐시 로드 완료를 기다리는 훅 — 자동 로그인(네트워크) 경로가
  /// 캐시 로드보다 먼저 시작해 결과를 덮어쓰는 경합을 없애기 위해 사용.
  Future<void> get ready => _initialLoad;

  /// user 설정 + 리스너 통지 + 오프라인 캐시(userJson) 갱신을 한 곳에서 처리.
  /// fetchUser/fetchUserFromToken/setUser가 모두 이 경로를 쓰도록 해
  /// "네트워크로 갱신했는데 오프라인 캐시는 옛날 정보" 상태를 방지한다.
  Future<void> _applyUser(AppUser me) async {
    _user = me;
    // 여기까지 온 값이 현재 진실이다 — 이전에 출발해 아직 안 돌아온 조회는
    // 이 시점 기준으로 낡았다([_authGeneration]).
    _authGeneration++;
    notifyListeners();
    try {
      await TokenStore.saveUserJson(jsonEncode(me.toJson()));
    } catch (e) {
      debugPrint('[UserProvider] 유저 캐시 저장 실패: $e');
    }
    // 로그인 성립 시점에 레거시 전역 온보딩 플래그를 유저 단위로 1회 이관
    // (자체 가드로 이미 이관됐으면 즉시 반환)
    await Prefs.migrateLegacyOnboarding(me.id);
  }

  /// 내 프로필을 서버에서 다시 읽는다. 기다리는 사이 로그아웃하거나 다른 계정으로
  /// 로그인했으면 결과를 버린다 — 반영하면 이전 계정이 되살아난다.
  Future<void> fetchUser(int userId) async {
    final generation = _authGeneration;
    final me = await _userService.fetchMyProfile(userId);
    if (_isStale(generation)) return;
    await _applyUser(me);
  }

  /// 서버에 저장된 프로필 변경을 재조회 없이 반영한다. 저장 전에 출발한 조회가
  /// 늦게 와서 되돌리지도 못한다([_applyUser]가 세대를 올린다).
  Future<void> applyProfileEdit(
    int userId, {
    String? nickname,
    String? bio,
    String? profileImageUrl,
  }) async {
    final me = _user;
    if (me == null || me.id != userId || _isLoggingOut) return;
    await _applyUser(me.copyWith(
      nickname: nickname,
      bio: bio,
      profileImageUrl: profileImageUrl,
      nicknameChangedAt: nickname == null ? null : DateTime.now(),
    ));
  }

  Future<void> _loadFromSecureStorage() async {
    final String? token;
    try {
      token = await TokenStore.readAccessToken();
    } catch (e) {
      // 재설치 후 Keystore 키 소실 등 복구 불가 오류 — 보안 스토리지 전체 초기화
      debugPrint('[UserProvider] 보안 스토리지 복구 불가 오류, 초기화');
      try {
        await TokenStore.clear();
        await TokenStore.deleteUserJson();
      } catch (_) {}
      return;
    }
    if (token == null) {
      // 여기서 던지면 _initialLoad(=ready)가 에러로 끝나고, 그걸 기다리는
      // 콜드스타트 경로가 통째로 터진다 — 캐시 정리 실패는 로그만 남긴다.
      try {
        await TokenStore.deleteUserJson();
      } catch (e) {
        debugPrint('[UserProvider] 유저 캐시 삭제 실패: $e');
      }
      return;
    }

    try {
      final jsonString = await TokenStore.readUserJson();
      if (jsonString == null) return;
      final data = jsonDecode(jsonString);
      final cached = AppUser.fromJson(data);
      // JWT sub와 캐시 userId 불일치 → 다른 계정의 캐시 데이터 폐기
      final jwtUserId = TokenStore.parseJwtSub(token);
      if (jwtUserId != null && jwtUserId != cached.id) {
        await TokenStore.deleteUserJson();
        return;
      }
      // 네트워크 자동 로그인이 먼저 끝나 최신 user를 넣었으면 캐시본으로
      // 덮어쓰지 않는다
      if (_user != null) return;
      _user = cached;
      notifyListeners();
    } catch (e) {
      // 캐시된 유저 JSON 스키마 불일치 등 파싱 실패 — 캐시만 버리고 유효한
      // 토큰은 보존한다(파싱 실패로 불필요한 강제 로그아웃이 발생하지 않도록)
      debugPrint('[UserProvider] 캐시된 유저 정보 파싱 실패, 캐시만 삭제: $e');
      try {
        await TokenStore.deleteUserJson();
      } catch (_) {}
    }
  }

  Future<void> logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    // 진행 중인 자동 로그인 갱신이 뒤늦게 돌아와 로그아웃을 되돌리지 못하게.
    _authGeneration++;
    try {
      // 각 정리 단계가 실패해도 나머지 단계는 계속 진행 — 하나라도 예외가
      // 전파되면 _user가 초기화되지 않아 로그아웃이 로컬 화면에 반영되지 않음
      // 리프레시 토큰 취소/FCM 정리/signOut은 서로 의존관계 없는 네트워크 호출이라
      // 병렬로 실행 — 순차 실행 시 지연이 합산되어 로그아웃 버튼을 눌러도
      // 수 초간 반응 없는 것처럼 느껴짐. 단, 토큰 삭제는 리프레시 토큰 취소가
      // TokenStore를 읽어야 하므로 그 이후에 실행해야 함
      await Future.wait([
        runIgnoringErrors('[UserProvider] 리프레시 토큰 취소 실패', () async {
          final refreshToken = await TokenStore.readRefreshToken();
          if (refreshToken != null) {
            await sl<AuthService>().revokeRefreshToken(refreshToken);
          }
        }),
        runIgnoringErrors('[UserProvider] FCM 정리 실패', () => sl<FcmService>().stop()),
        runIgnoringErrors('[UserProvider] signOut 실패', () => sl<AuthService>().signOut()),
      ]);
      await Future.wait([
        runIgnoringErrors('[UserProvider] 토큰 삭제 실패', TokenStore.clear),
        runIgnoringErrors('[UserProvider] 유저 캐시 삭제 실패', TokenStore.deleteUserJson),
      ]);
      // 같은 기기에서 다른 계정으로 재로그인 시 이전 계정의 캐시된 API
      // 응답(인증 현황·좋아요·팔로우 등)이 새 계정에 노출되는 것을 방지.
      // 토큰을 먼저 지워야 한다 — 이전 토큰으로 나간 요청이 모두 이 삭제보다
      // 앞서 출발한 것이 되어, 늦게 도착해도 저장되지 않는다.
      await runIgnoringErrors(
          '[UserProvider] API 응답 캐시 삭제 실패', ApiCacheStore.clearAll);
      // onboarding 완료 플래그는 유저 단위(onboardingCompleted_{id})라
      // 로그아웃 시 리셋하지 않는다 — 재로그인 시 온보딩 반복 방지
      _user = null;
      // 로그아웃 정리를 기다리는 동안 출발한 조회(앱 복귀 새로고침 등)도 무효화한다.
      _authGeneration++;
      notifyListeners();
      // 로그아웃 후에도 이전 계정의 안 읽은 알림 배지가 아이콘에 남아있지
      // 않도록 초기화
      sl<NotificationCountNotifier>().clear();
    } finally {
      _isLoggingOut = false;
    }
  }

  Future<void> deleteAccount(WithdrawalReason reason, {String? detail}) async {
    final id = _user?.id;
    if (id == null) return;
    await _userService.deleteUser(id, reason, detail: detail);
    await logout();
  }

  /// 로그인 화면이 인증을 마친 뒤 호출한다. 이 시점부터 이전 토큰으로
  /// 진행 중이던 자동 로그인 갱신 결과는 무효다([_applyUser]가 세대를 올린다).
  Future<void> setUser(AppUser me) => _applyUser(me);

  /// 서버가 나이 확인 미완료(403 AGE_VERIFICATION_REQUIRED)를 응답했을 때 —
  /// 현재 유저에 플래그를 세워 루트 라우팅이 나이 확인 화면을 띄우게 한다.
  void markAgeVerificationRequired() {
    final me = _user;
    if (me != null && !me.ageVerificationRequired) {
      _user = me.copyWith(ageVerificationRequired: true);
      // 이전에 출발한 조회가 낡은 프로필(플래그 false)을 들고 뒤늦게 도착해
      // 방금 세운 게이트를 풀어버리지 않도록.
      _authGeneration++;
      notifyListeners();
    }
  }

  /// 나이 확인을 통과했을 때 — 서버 재조회가 실패해도 게이트를 벗어나도록
  /// 플래그를 먼저 내린다. 캐시(userJson)에도 반영해 다음 콜드스타트에 되돌아가지 않게 한다.
  Future<void> markAgeVerified() async {
    final me = _user;
    if (me == null || !me.ageVerificationRequired) return;
    _user = me.copyWith(ageVerificationRequired: false);
    // 스플래시가 걷힌 뒤에도 자동 로그인 갱신이 돌고 있을 수 있다. 그게
    // 제출 이전 스냅샷(플래그 true)을 들고 오면 방금 통과한 게이트로 즉시
    // 되돌아가므로, 여기서 세대를 올려 그 결과를 무효화한다.
    _authGeneration++;
    notifyListeners();
    try {
      await TokenStore.saveUserJson(jsonEncode(_user!.toJson()));
    } catch (e) {
      debugPrint('[UserProvider] 유저 캐시 저장 실패: $e');
    }
  }

  /// [clearDeadToken]이 false면 401/403/404를 받아도 세션을 건드리지 않는다.
  /// 사용자가 이미 앱을 쓰고 있는 동안(스플래시가 걷힌 뒤) 백그라운드 갱신이
  /// 돌아온 경우에 쓴다 — 죽은 토큰은 다음 요청에서 `DioClient`가 401로
  /// 처리하므로, 여기서 아무 안내 없이 로그아웃시킬 이유가 없다.
  Future<void> fetchUserFromToken(String token,
      {bool clearDeadToken = true}) async {
    final generation = _authGeneration;
    try {
      final me = await _userService.fetchUserFromToken(token);
      if (_isStale(generation)) return;
      await _applyUser(me);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // 401/403: 토큰 만료·무효, 404: 계정 삭제 → 죽은 토큰 정리.
      // 단 그 사이 사용자가 직접 로그인했다면 이 토큰은 이미 남의 것이다 —
      // 정리하면 방금 만든 세션을 끊는다.
      if (clearDeadToken &&
          !_isStale(generation) &&
          (status == 401 || status == 403 || status == 404)) {
        _user = null;
        _authGeneration++;
        await TokenStore.clear();
        // 이 기기로 이전 계정의 푸시가 계속 오지 않도록. 끝나기를 기다리면 앱 시작이 늦어진다
        unawaited(runIgnoringErrors('[UserProvider] FCM 정리 실패',
            () async => sl<FcmService>().stop()));
        // 다음에 로그인하는 계정에 이 계정의 캐시가 보이지 않도록 (logout과 같은 순서)
        await ApiCacheStore.clearAll();
        notifyListeners();
        // 앱이 꺼진 사이 푸시가 아이콘에 붙인 숫자를 지운다 — 게스트는 개수를 조회하지 않아
        // 여기서 지우지 않으면 다시 로그인할 때까지 남는다
        sl<NotificationCountNotifier>().clear();
      }
      // 그 외(5xx, 네트워크 오류 등)는 오프라인 모드로 기존 user 유지
      rethrow;
    }
  }

  bool _isStale(int generation) {
    if (generation == _authGeneration) return false;
    debugPrint('[UserProvider] 프로필 조회 결과 폐기 — 그 사이 인증 상태가 바뀜');
    return true;
  }
}
