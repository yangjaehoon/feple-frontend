## Frontend (feple-frontend)

- **프레임워크**: Flutter 3.x
- **상태관리**: Provider
- **네트워크**: Dio
- **인증**: Firebase Auth, 카카오 SDK
- **지도**: Google Maps

### Flutter 버전
`.fvmrc`로 **3.44.6에 고정** (CI의 `flutter-version`과 일치). 로컬은 FVM 사용:
`brew install fvm` 후 아래 명령을 `fvm flutter ...`로 실행. (전역 flutter가
3.44.6이면 그냥 `flutter`도 무방)

### CI/CD
GitHub Actions 워크플로:
- `ci.yml` — push·PR → main 시 `flutter analyze` + `flutter test`(커버리지 하한선 포함) 게이트.
- `claude.yml` — 이슈·PR에서 `@claude` 멘션 시 응답.

`CLAUDE_CODE_OAUTH_TOKEN` 시크릿은 구독 계정에서 `claude setup-token`으로 발급한 토큰이어야 한다 — 비구독 계정 토큰이면 `@claude` 응답이 조용히 즉시 실패한다.
PR마다 돌던 자동 리뷰(`claude-code-review.yml`)는 커밋 전 로컬 `/code-review`와 겹쳐 2026-12에 제거했다.

### 자주 쓰는 명령어
```bash
fvm flutter pub get
fvm flutter analyze --no-pub   # 에러 확인 (--no-pub로 pub get 생략, 반복 실행 시 더 빠름)
fvm flutter run
fvm flutter build appbundle --release  # Play Store 제출용 AAB 빌드
```

### 주요 패턴
- 댓글 목록은 `PostDetailNotifier`에서 `List<CommentDetail>`(`lib/model/comment_detail.dart`)로 관리
- 에러 메시지에 `e.toString()` 절대 사용 금지 → `debugPrint(e)` 로깅, 사용자에게는 i18n 키만 표시
- `FutureBuilder` 에러 표시 금지: `Text('Error: ${snapshot.error}')`, `.tr(args: [snapshot.error.toString()])` 모두 해당 → `SizedBox.shrink()` 또는 고정 i18n 키
- `CommentSection`에 스레드(루트/대댓글), 좋아요, 신고, 답글 기능 포함
- `RefreshIndicator.onRefresh`: 예외가 올라오면 크래시 → `setState(() { _future = _fetch(); }); try { await _future; } catch (_) {}` 패턴 사용 (arrow function은 Future를 반환해 setState 에러 발생)
- 폼 입력: `AppTextField(errorText: msg)` → 빨간 테두리 + 하단 에러 텍스트. 필드 검증 오류에 사용; 서버 인증 오류는 별도 `Text` 위젯으로 테두리 없이 표시
- 카카오 로그인 취소: 카카오톡 앱/커스텀탭을 닫으면 `PlatformException(code: 'CANCELED')`, 웹 로그인 동의 화면의 [취소]는 `KakaoAuthException(error: AuthErrorCause.accessDenied)` → 둘 다 에러 메시지 표시 금지. SDK별 취소 예외는 각 login provider가 `LoginCanceledException`으로 바꾸고(`runCancelableLogin`), 로그인 화면은 이 타입만 안다
- 이메일 회원가입: 가입 후 즉시 로그인 아님 → 인증 이메일 발송. **Firebase 세션은 유지된다**(signOut 안 함 — `VerifyEmailScreen`이 그 세션으로 인증 완료를 폴링한다). 백엔드 User 행은 이메일 인증 후 `/auth/firebase` 토큰 교환 시점에 처음 생성된다. 미인증 계정으로 로그인하면 `login()`이 인증메일을 재발송하고 `EmailNotVerifiedException`을 던지며, 이때도 세션은 유지된다 → 같은 이메일로 가입 재시도 시 `email-already-in-use`가 나면 `AuthService.isUnverifiedSessionFor()`로 "내 미인증 계정"인지 판별해 인증 화면으로 보낸다. 이때 **`resumeUnverifiedSignup()`으로 인증메일을 먼저 재발송**해야 한다 — 이 경로는 계정 생성 단계에서 실패해 메일이 나가지 않았는데, 인증 화면은 "보냈습니다" + 60초 쿨다운을 띄운다. 이 경로에서는 `deleteOnCancel: false`(세션이 이번 가입에서 생긴 것인지 알 수 없음)이고 `finishAutofillContext()`도 호출하지 않는다(계정 비밀번호는 기존 것이 유지되므로 방금 입력한 값을 저장하면 어긋난다). 미인증 계정 로그인 시 **인증메일 재발송이 실패해도 그 예외를 올리지 않는다** — 올리면 로그인 화면이 에러만 띄우고 끝나 인증 완료 폴링·확인 버튼이 있는 인증 화면에 못 들어간다. `EmailNotVerifiedException.verificationEmailSent: false`로 전달해 인증 화면이 발송 실패와 재발송을 안내한다
- 닉네임 입력: `NicknameField(key: GlobalKey<NicknameFieldState>())` → `.currentState?.currentNickname`, `.available`, `.lastCheckedNickname`, `.showError(msg)` 접근
- 위젯에서 `DioClient` 직접 사용 금지 (LoD) — 모든 HTTP 호출은 service 경유; 서비스에 없으면 메서드 추가
- `UserService` — 사용자 프로필/팔로우/찜 조회. 게시글·댓글·통계는 `UserActivityService`(`lib/service/user_activity_service.dart`) 사용
- `PostDetailNotifier` — 포스트·댓글·스크랩을 하나의 Notifier에서 관리하는 것은 의도적 (단일 화면 facade, 분리 시 3 notifier 조율 복잡도 증가). SRP 위반 아님
- `FestivalArtistsNotifier` — Festival artists + followedIds를 함께 관리 (followedIds가 정렬에 필요해 불가분). SRP 위반 아님
- `FestivalPosterNotifier` — 좋아요·설명 펼침·인증 상태를 함께 관리 (포스터 카드 단일 UI facade). SRP 위반 아님
- enum/모델/예외 클래스 분리: 서비스 파일에 정의 금지 → `lib/model/`(데이터 타입), `lib/common/exception/`(예외 클래스)로 분리; 기존 callers 대응은 service에서 `export` 사용
- `context.read<UserProvider>().user?.id` 체인 금지 → `UserProvider.currentUserId` getter 사용
- `RadioListTile` (Flutter 3.32+): `groupValue`/`onChanged` deprecated → `RadioGroup<T>`로 감싸고 파라미터 제거
- `*.g.dart`, `*.freezed.dart`는 freezed/json_serializable 생성 코드 — 수동 수정 금지, `analysis_options.yaml`에 분석 제외 처리됨
- TDA 적용 패턴: follow 토글처럼 상태에 따라 다른 서비스 호출이 필요한 경우 → `Notifier.toggle()`이 내부에서 판단, 위젯은 `toggle()` 호출만 (예: `ArtistFollowNotifier`)
- Feature 전용 `ChangeNotifier`는 해당 위젯 폴더 내 `*_notifier.dart`로 배치 (예: `artist_page/artist_follow_notifier.dart`)
- 여러 위젯/화면이 동일 엔드포인트를 각자 호출하면 service 추출 신호 — `SearchService`, `ArtistScheduleService` 등 신규 서비스 추가 후 `injection.dart`에 등록
- 상태 문자열 리터럴(`'APPROVED'`/`'PENDING'`) 여러 파일 반복 시 → `enum CertStatus` + 모델 클래스 도입, 서비스 반환 타입도 함께 교체 (예: `CertificationModel`)
- 동일 계산 로직이 두 위젯에 중복되면 `lib/model/`에 자유 함수 + data class로 추출 (예: `computeTimetableRange()` + `TimetableRange`)
- `catch (_) { rethrow }` 는 dead code — finally 블록으로 대체 (`try { ... } finally { ... }`)
- 포맷팅 코드가 3개 이상 파일에 인라인 반복되면 데이터 소유 클래스에 getter로 이동 (`TimetableEntry.timeRange`, `DateTime.toYMD`, `NotificationModel.formattedDate` 등)
- Notifier 단위 테스트: `mocktail` 사용; `sl<>` 의존성은 setUp에서 `sl.registerSingleton<T>(mock)`, tearDown에서 `sl.unregister<T>()`; 생성자 주입 notifier는 mock 직접 전달
- `HapticFeedback` 등 플랫폼 채널 호출하는 notifier 테스트: `main()` 첫 줄에 `TestWidgetsFlutterBinding.ensureInitialized()` 필요
- 테스트의 `.tr()`은 실제 ko 번역을 돌려준다 — `test/flutter_test_config.dart`가 모든 테스트 전에 번역을 전역에 넣는다. 그래서 테스트 데이터·트리거 버튼 라벨이 번역 문구와 겹치면 `findsOneWidget`이 2개를 찾는다(예: 트리거 버튼 '신고하기' = `report_submit`). 키 문자열 자체로 찾지 말 것
- `try-finally` notifier는 예외가 caller로 propagate — 테스트에서 `await notifier.method()` 직접 호출 시 실패; `await expectLater(notifier.method(), throwsException)` 사용
- 위젯 파일에서 `AppColors.skyBlue` 직접 참조 금지 → `colors.activate` 사용; `AppColors.sunnyYellow` → `colors.accentColor` 사용 (그라디언트 배열·테마 정의 파일은 예외)
- submit 버튼: `ElevatedButton` 직접 사용 금지 → `LoadingButton(label, onPressed, isLoading, backgroundColor: colors.activate)` — `lib/common/widget/w_loading_button.dart`
- 바텀시트 드래그 핸들: `const BottomSheetHandle()` — `lib/common/widget/w_bottom_sheet_handle.dart`. `Container(width:40, height:4)` 직접 구현 금지
- 맨 위로 버튼: Stack 안에서 `PositionedScrollToTopButton(controller:, heroTag:)`(하단 탭에 가려지지 않게 위치를 잡음) — `lib/common/widget/w_scroll_to_top_button.dart`. 카드 사진 하단 이름 그라디언트: `BottomGradientOverlay(padding:, child:)` — `lib/common/widget/w_bottom_gradient_overlay.dart`. 인라인 구현 금지
- 에러+재시도 UI: `ErrorState(message: ..., onRetry: ...)` — `lib/common/widget/w_error_state.dart`. Icon+Text+FilledButton 인라인 구현 금지
- 파괴적 확인 다이얼로그: `showConfirmDialog(context, title:, content:, confirmLabel:)` — `lib/common/util/confirm_dialog.dart`. AlertDialog 인라인 구현 금지
- S3 압축+업로드: `ImageUploadHelper.compressAndUpload(presignEndpoint, imageData)` 사용 — `lib/common/util/image_upload_helper.dart`. 서비스에서 직접 flutter_image_compress + http.put 구현 금지
- Duration 매직 넘버 금지: `AppDimens.animFast(200ms)/animQuick(250ms)/animNormal(300ms)/animSlow(350ms)/animVerySlow(500ms)/animSuccessDelay(700ms)/animRefresh(400ms)/animXFast(150ms)` 사용
- `Tap(onTap: () {})` 이중 래핑: 내부 빈 Tap이 외부 Tap 이벤트 전파를 차단하는 의도적 패턴 (예: 드로어 내부 클릭 시 드로어 닫힘 방지). dead code 아님
- `AbstractThemeColors` 새 getter 추가 시 위젯에서 실제 참조 여부 먼저 확인 (`grep -r "colors.newGetter" lib/`). 미사용 getter는 YAGNI
- `build()` 50줄 초과 시 private 헬퍼 메서드로 분리 (`_buildXxx(colors)` 패턴) — `ListenableBuilder` 내부도 동일 적용. Stack children에 spread로 삽입되는 헬퍼는 `List<Widget> _buildXxx(colors) => [...]` 반환 타입 사용
- CQS: service 명령 메서드는 `Future<void>` 반환. Notifier에서 상태를 먼저 뒤집고 API 호출 → 실패 시 이전 값으로 복원 (낙관적 업데이트)
- enum 표시 extension: `labelKey`·`displayColor(colors)` 등 UI 표시 로직은 `lib/screen/`의 `*_style.dart`에 extension으로 분리 (model 레이어에 flutter 의존성 금지)
- 외부 앱 async gap (OAuth/ImagePicker): 외부 앱을 여는 `await` 전에 Provider를 캡처할 것 (`final p = context.read<P>();`) — 복귀 시 `mounted`가 false일 수 있어 `context.read<>()` 불가. ImagePicker 후 `setState`도 `if (mounted)` 필요
- `DioClient` 인터셉터: per-request `Authorization` 헤더가 이미 있으면 JWT로 덮어쓰지 않음 (예: `/auth/kakao`에 카카오 토큰 전달 시 보존됨)
- 빈 상태 재참여 CTA(`EmptyState(action: FilledButton(...))`) 추가 시, 완료 후 데이터 반영 방식은 화면의 데이터 구조에 따라 다르게 결정할 것 — 스타일(`FilledButton` + `colors.activate`)은 항상 통일하되 새로고침 전략은 강제 통일하지 말 것:
  - 화면이 `AppEvents` 리스너로 자체 새로고침됨(예: `HomeFragment`) → `onComplete`에서 그냥 `Navigator.pop(context)`만 하면 됨
  - 화면이 상위 화면에서 목록을 받아 보여줘, 새로 추가한 항목이 상위 화면의 재조회 뒤에야 내려옴(예: `LikedFestivalsScreen`) → pick 화면의 `onComplete(bool didX)`가 실제로 뭔가 성공했는지 알려주므로, `didX`일 때만 이 화면까지 함께 pop해 새로고침되는 상위 화면으로 보낼 것(`Navigator.canPop` 가드 필수, 아무것도 안 골랐으면 불필요한 이탈이므로 이 화면에 남길 것)
  - 화면에 이미 동기 콜백으로 로컬 상태를 patch하는 기존 진입점이 있음(예: `FavoriteBoardsSection._openAllBoards`의 `onSave`) → 새 CTA도 그 기존 진입점을 그대로 재사용
  - `ArtistPickScreen`/`FestivalPickScreen`의 `onComplete(bool didFollow/didLike)`는 항상 대칭 유지 — 한쪽만 bool을 받고 다른 쪽은 안 받는 상태로 두지 말 것

### i18n
다국어 문자열: `assets/translations/ko.json`, `assets/translations/en.json`
(`kr.json`은 빈 파일, 사용하지 않음 — 앱 locale: `ko`, `en`)
사용자 노출 에러는 반드시 i18n 키로 표시, raw exception/IP/포트 절대 노출 금지.

### 의존성 주입 (DI)
`lib/injection.dart`의 `sl` (GetIt 인스턴스)로 서비스 등록 및 조회.
- 사용: `sl<FestivalService>()`, `sl<ArtistService>()` 등
- 싱글톤 서비스(AuthService, FcmService)는 `.instance`와 `sl` 병행 사용
- `ServiceName()` 직접 생성자 절대 금지 — 싱글톤 보장이 깨지고 테스트 교체 불가

### 네트워크/인증 구조
`DioClient.dio` — JWT 자동 첨부 + 401 시 토큰 갱신 인터셉터 내장. 갱신 중복 방지·429 대기·세션 정리는 `TokenRefresher`(`lib/network/token_refresher.dart`)가 맡는다.
세션 만료 시 `DioClient.onSessionExpired` 콜백 호출 → 로그인 화면 이동.
토큰은 `TokenStore` (flutter_secure_storage)에 저장.
GET 응답은 자동으로 캐시된다(기본 7일). 새 API를 추가하면 `lib/network/api_cache_policy.dart`에 유지 시간과 무효화 규칙이 필요한지 확인할 것(새 항목이 계속 생기는 목록은 `_instantTable`에 추가하면 옛 목록이 먼저 보이지 않고 오프라인 폴백은 유지된다) — 변경 요청의 무효화 규칙을 빠뜨리면 성공해도 옛 화면이 남는다.
