import 'dart:async';

import 'package:feple/common/app_events.dart';
import 'package:feple/common/exception/banned_word_exception.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/comment_detail.dart';
import 'package:feple/model/post_changed_event.dart';
import 'package:feple/service/comment_service.dart';
import 'package:feple/service/post_service.dart';
import 'package:feple/service/scrap_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PostDetailNotifier extends SafeChangeNotifier {
  final int postId;
  final _postService = sl<PostService>();
  final _commentService = sl<CommentService>();
  final _scrapService = sl<ScrapService>();

  // 댓글 내용이 바뀔 때만 증가 — UI에서 CommentSection만 구독할 수 있도록
  final ValueNotifier<int> commentsVersion = ValueNotifier(0);

  // 댓글 입력창(isSubmitting/commentError)만 구독할 수 있도록 분리 — 좋아요·
  // 스크랩 토글(전체 notifier로 알림)이 댓글 입력창까지 리빌드시키지 않게 함
  final ValueNotifier<({bool isSubmitting, String? commentError})>
  inputBarState = ValueNotifier((isSubmitting: false, commentError: null));

  void _notifyInputBar() {
    if (isDisposed) return;
    inputBarState.value = (
      isSubmitting: isSubmitting,
      commentError: commentError,
    );
  }

  List<CommentDetail> comments = [];
  // 댓글을 한 번이라도 불러왔는지 — 아직이거나 실패한 상태를 "댓글 없음"과 구분한다
  bool commentsLoaded = false;
  Object? commentsError;
  int _commentsFetchId = 0;
  late Future<bool> _latestCommentsFetch;
  bool liked = false;
  bool scraped = false;
  late int likeCount;
  int scrapCount = 0;
  int viewCount = 0;
  bool isSubmitting = false;
  String? commentError;
  bool isToggling = false;
  bool isScrapping = false;
  final Set<int> _togglingCommentIds = {};

  // comments 레퍼런스가 바뀔 때만 재계산되는 캐시
  List<CommentDetail>? _cachedComments;
  List<CommentDetail> _cachedRoots = const [];
  Map<int, List<CommentDetail>> _cachedRepliesMap = const {};

  List<CommentDetail> get rootComments {
    _recomputeIfNeeded();
    return _cachedRoots;
  }

  Map<int, List<CommentDetail>> get repliesMap {
    _recomputeIfNeeded();
    return _cachedRepliesMap;
  }

  void _recomputeIfNeeded() {
    if (identical(_cachedComments, comments)) return;
    _cachedRoots = comments.where((c) => c.parentId == null).toList();
    _cachedRepliesMap = {};
    for (final c in comments) {
      if (c.parentId != null) {
        _cachedRepliesMap.putIfAbsent(c.parentId!, () => []).add(c);
      }
    }
    _cachedComments = comments;
  }

  void _replaceCommentAt(int index, CommentDetail updated) {
    final newList = List<CommentDetail>.from(comments);
    newList[index] = updated;
    comments = newList;
  }

  final void Function(String)? onSuccess;
  final void Function()? onCommentPosted;
  final void Function(String)? onError;
  final void Function()? onPostDeleted;

  // 비로그인 게스트 여부. 좋아요·스크랩 여부 조회와 조회수 증가(POST, 인증
  // 필수)는 계정이 있어야 의미가 있으므로 게스트면 생략한다. 글 본문·댓글·
  // 좋아요/스크랩 "개수"는 비계정 정보라 그대로 로드한다.
  final bool isGuest;

  // 게스트로 불러온 데이터에는 내 좋아요·스크랩 여부가 없다. 화면을 연 뒤 로그인해
  // 토글하면 그 전에 한 번 다시 불러온다([_ensurePostSynced]·[_ensureCommentsSynced]).
  late bool _postNeedsSync = isGuest;
  late bool _commentsNeedSync = isGuest;
  Future<bool>? _postSync;
  Future<bool>? _commentsSync;

  PostDetailNotifier({
    required this.postId,
    required int initialLikeCount,
    required int initialViewCount,
    this.isGuest = false,
    this.onSuccess,
    this.onCommentPosted,
    this.onError,
    this.onPostDeleted,
  }) {
    likeCount = initialLikeCount;
    viewCount = initialViewCount;
  }

  @override
  void dispose() {
    commentsVersion.dispose();
    inputBarState.dispose();
    super.dispose();
  }

  Future<void> init() async {
    await Future.wait<void>([
      loadPostState().then((_) {}),
      fetchComments().then((_) {}),
      _incrementView(),
    ]);
  }

  /// pull-to-refresh 전용 — init()과 달리 조회수를 다시 올리지 않는다. 개별 fetch가
  /// 실패해도(loadPostState/fetchComments가 각자 크래시 방지용으로 예외를 삼킴)
  /// 조용히 넘어가지 않도록, 실패 여부를 모아 기존 onError 콜백으로 알린다.
  Future<void> refresh() async {
    final results = await Future.wait([loadPostState(), fetchComments()]);
    if (results.any((succeeded) => !succeeded)) {
      onError?.call('err_fetch_data');
    }
  }

  Future<void> _incrementView() async {
    // 조회수 증가는 인증 필수 엔드포인트 — 게스트는 호출도, 낙관적 증가도 하지 않는다.
    if (isGuest) return;
    viewCount++;
    safeNotify();
    try {
      await _postService.incrementPostView(postId);
    } catch (e) {
      debugPrint('incrementView error: $e');
    }
  }

  Future<bool> loadPostState({bool asMember = false}) async {
    try {
      // 개수는 공개 정보라 항상 조회. 좋아요·스크랩 "여부"는 게스트에겐 의미가
      // 없어 건너뛰고 false로 둔다 (병렬 구조는 유지해 로그인 사용자 지연 없음).
      final countsF = _postService.fetchCounts(postId);
      final skipMine = _postNeedsSync && !asMember;
      final likedF =
          skipMine ? Future<bool>.value(false) : _postService.isLiked(postId);
      final scrapedF =
          skipMine ? Future<bool>.value(false) : _scrapService.isScraped(postId);
      final (counts, isLiked, isScraped) = await (countsF, likedF, scrapedF).wait;
      // 이 조회가 게스트 상태로 출발한 뒤 로그인 동기화가 먼저 끝났으면, 늦게 온
      // false로 내 좋아요·스크랩 여부를 덮어쓰지 않는다
      if (skipMine && !_postNeedsSync) return true;
      liked = isLiked;
      scraped = isScraped;
      likeCount = counts.likeCount;
      scrapCount = counts.scrapCount;
      safeNotify();
      return true;
    } catch (e) {
      debugPrint('loadPostState error: $e');
      return false;
    }
  }

  /// 겹쳐 불리면 가장 나중에 출발한 조회만 반영하고, 앞선 호출은 그 결과를 따른다.
  Future<bool> fetchComments() =>
      _latestCommentsFetch = _fetchComments(++_commentsFetchId);

  Future<bool> _fetchComments(int fetchId) async {
    try {
      final fetched = await _commentService.fetchPostComments(postId);
      if (fetchId != _commentsFetchId) return _latestCommentsFetch;
      if (isDisposed) return false; // 반영하지 않았으므로 성공으로 알리지 않는다
      comments = fetched;
      commentsLoaded = true;
      commentsError = null;
      commentsVersion.value++;
      safeNotify();
      return true;
    } catch (e) {
      debugPrint('fetchComments error: $e');
      if (fetchId != _commentsFetchId) return _latestCommentsFetch;
      if (isDisposed) return false;
      commentsError = e;
      commentsVersion.value++;
      return false;
    }
  }

  /// 토글 전에 호출한다. 다시 불러올 필요가 없으면 바로 true, 불러오지 못했으면 false
  /// (다음 토글에서 재시도). 동시에 여러 번 불려도 한 번의 조회를 함께 기다린다.
  Future<bool> _ensurePostSynced() async {
    if (!_postNeedsSync) return true;
    final synced = await (_postSync ??= loadPostState(asMember: true)
        .whenComplete(() {
      _postSync = null;
    }));
    if (synced) _postNeedsSync = false;
    return synced;
  }

  Future<bool> _ensureCommentsSynced() async {
    if (!_commentsNeedSync) return true;
    final synced = await (_commentsSync ??= fetchComments().whenComplete(() {
      _commentsSync = null;
    }));
    if (synced) _commentsNeedSync = false;
    return synced;
  }

  Future<void> submitComment(String content, {int? parentId, bool anonymous = false}) async {
    if (isSubmitting) return;
    if (content.isEmpty) {
      commentError = 'enter_comment_please';
      safeNotify();
      _notifyInputBar();
      return;
    }
    commentError = null;
    isSubmitting = true;
    safeNotify();
    _notifyInputBar();

    try {
      await _commentService.submitComment(
        content: content,
        postId: postId,
        parentId: parentId,
        anonymous: anonymous,
      );
      await fetchComments();
      AppEvents.postChanged.value = PostChangedEvent.specific(postId);
      onCommentPosted?.call();
      onSuccess?.call('comment_posted');
    } on BannedWordException {
      commentError = 'comment_banned_word';
      safeNotify();
      _notifyInputBar();
    } catch (e) {
      debugPrint('submitComment error: $e');
      onError?.call(networkAwareErrorKey(e, 'comment_failed'));
    } finally {
      isSubmitting = false;
      safeNotify();
      _notifyInputBar();
    }
  }

  /// 글을 수정하고 서버가 저장한 이미지 주소를 돌려준다. 수정 실패는 예외로 알리고
  /// (작성 화면이 처리한다), 수정은 됐지만 다시 조회하지 못했으면 null을 돌려준다.
  Future<List<String>?> updatePost(PostDraft draft) async {
    await _postService.updatePost(
      postId: postId,
      title: draft.title,
      content: draft.content,
      imageObjectKeys: draft.imageObjectKeys,
    );
    AppEvents.postChanged.value = PostChangedEvent.specific(postId);
    // 수정 응답에는 본문이 없고, 새로 올린 이미지는 주소가 아닌 S3 key만 알고 있어
    // 그대로 화면에 쓰면 깨져 보인다 — 다시 조회해 서버가 준 값을 쓴다
    try {
      return (await _postService.fetchPost(postId)).imageUrls;
    } catch (e) {
      debugPrint('post refetch after update error: $e');
      return null;
    }
  }

  Future<void> deletePost() async {
    try {
      await _postService.deletePost(postId);
      onPostDeleted?.call();
    } catch (e) {
      debugPrint('deletePost error: $e');
      onError?.call('post_delete_failed');
    }
  }

  Future<void> updateComment(int commentId, String newContent) async {
    final index = comments.indexWhere((c) => c.id == commentId);
    if (index == -1) {
      // 수정 다이얼로그가 열려있는 동안 댓글이 이미 삭제된 경우 —
      // 조용히 무시하면 사용자는 "완료"를 눌러도 반응이 없다고 오해함
      onError?.call('comment_update_failed');
      return;
    }
    final originalComment = comments[index];
    _replaceCommentAt(
      index,
      originalComment.copyWith(
        content: newContent,
        updatedAt: DateTime.now(),
        edited: true,
      ),
    );
    commentsVersion.value++;
    safeNotify();
    try {
      await _commentService.updateComment(commentId, newContent);
    } on BannedWordException {
      _rollbackComment(commentId, originalComment);
      // commentError는 하단 "새 댓글 작성" 입력창 전용 — 댓글 수정은 별도
      // 다이얼로그(이미 닫힌 상태)에서 일어나므로 스낵바로 알림
      onError?.call('comment_banned_word');
    } catch (e) {
      _rollbackComment(commentId, originalComment);
      debugPrint('updateComment error: $e');
      onError?.call('comment_update_failed');
    }
  }

  /// 낙관적 수정이 실패했을 때 원래 댓글로 되돌리고 CommentSection을 다시 그린다.
  /// await 도중 comments가 통째로 교체됐을 수 있으므로 캡처해둔 index가 아니라
  /// id로 다시 찾는다. dispose 이후엔 아무것도 하지 않는다.
  void _rollbackComment(int commentId, CommentDetail original) {
    if (isDisposed) return;
    final i = comments.indexWhere((c) => c.id == commentId);
    if (i != -1) _replaceCommentAt(i, original);
    commentsVersion.value++;
    safeNotify();
  }

  Future<void> deleteComment(int commentId) async {
    // 서버는 지운 댓글의 답글을 남기므로 답글은 그대로 둔다 — CommentSection이 부모
    // 자리에 안내 문구를 대신 보여준다.
    final index = comments.indexWhere((c) => c.id == commentId);
    if (index == -1) return;
    final removed = comments[index];
    comments = [...comments]..removeAt(index);
    commentsVersion.value++;
    safeNotify();
    try {
      await _commentService.deleteComment(commentId);
      AppEvents.postChanged.value = PostChangedEvent.specific(postId);
    } catch (e) {
      if (!isDisposed) {
        // 삭제 시도 전체를 스냅샷으로 되돌리면 대기 중 fetchComments()로 반영된
        // 다른 변경사항(예: 새 댓글)을 덮어쓸 수 있으므로, 삭제하려던 항목만
        // 현재 목록의 원래 자리에 다시 넣는다
        if (!comments.any((c) => c.id == commentId)) {
          comments = [...comments]
            ..insert(index.clamp(0, comments.length), removed);
        }
        commentsVersion.value++;
        safeNotify();
      }
      debugPrint('deleteComment error: $e');
      onError?.call('comment_delete_failed');
    }
  }

  // 댓글 하나의 좋아요만 바뀌므로 commentsVersion을 올리지 않는다 — 올리면
  // CommentSection 전체(모든 댓글 타일)가 다시 빌드된다. 대신 _LikeButton이
  // 로컬 optimistic 상태로 즉시 표시하고, 이 메서드는 성공 여부만 반환해
  // 실패 시 버튼 스스로 되돌리게 한다. comments 리스트 자체는 항상 갱신되므로
  // (다른 이유로) 전체가 재빌드될 때도 최신 상태가 반영된다.
  Future<bool> toggleCommentLike(int commentId, int? userId) async {
    if (userId == null) return false;
    final tapped = comments.indexWhere((c) => c.id == commentId);
    if (tapped == -1) return false;
    // 동기화로 값이 바뀔 수 있으므로, 누른 순간 사용자가 원한 상태를 기억해 둔다
    final wantLiked = !comments[tapped].liked;
    if (!_togglingCommentIds.add(commentId)) return false;
    try {
      final neededSync = _commentsNeedSync;
      if (!await _ensureCommentsSynced()) return false;
      final index = comments.indexWhere((c) => c.id == commentId);
      if (index == -1) return false;
      if (comments[index].liked == wantLiked) return true;
      return await _toggleCommentLikeAt(index, notifySection: neededSync);
    } finally {
      _togglingCommentIds.remove(commentId);
    }
  }

  /// [notifySection]은 방금 댓글을 새로 불러온 경우에만 true — 새 데이터가 버튼의
  /// 로컬 낙관적 상태를 덮어쓰므로 바뀐 값을 다시 내려줘야 한다.
  Future<bool> _toggleCommentLikeAt(int index, {required bool notifySection}) async {
    final originalComment = comments[index];
    final commentId = originalComment.id;
    _replaceCommentAt(index, originalComment.copyWith(
      liked: !originalComment.liked,
      likeCount: originalComment.likeCount + (!originalComment.liked ? 1 : -1),
    ));
    if (notifySection && !isDisposed) commentsVersion.value++;
    try {
      await _commentService.toggleCommentLike(commentId);
      return true;
    } catch (e) {
      if (!isDisposed) {
        final commentIndex = comments.indexWhere((c) => c.id == commentId);
        if (commentIndex != -1) {
          _replaceCommentAt(commentIndex, originalComment);
        }
      }
      debugPrint('toggleCommentLike error: $e');
      return false;
    }
  }

  Future<void> toggleLike(int? userId) async {
    if (isToggling || userId == null) return;
    isToggling = true;
    unawaited(HapticFeedback.lightImpact());
    try {
      final wanted = !liked; // 동기화로 liked가 바뀌기 전, 사용자가 원한 상태
      if (!await _ensurePostSynced()) {
        onError?.call('like_failed');
        return;
      }
      if (liked == wanted) return;
      await optimisticToggle(
        liked,
        apply: (v) { liked = v; likeCount += v ? 1 : -1; },
        action: () => _postService.toggleLike(postId),
        onError: () => onError?.call('like_failed'),
      );
    } finally {
      isToggling = false;
      safeNotify();
    }
  }

  Future<void> toggleScrap(int? userId) async {
    if (isScrapping || userId == null) return;
    isScrapping = true;
    unawaited(HapticFeedback.lightImpact());
    try {
      final wanted = !scraped; // 동기화로 scraped가 바뀌기 전, 사용자가 원한 상태
      if (!await _ensurePostSynced()) {
        onError?.call('scrap_failed');
        return;
      }
      if (scraped == wanted) return;
      await optimisticToggle(
        scraped,
        apply: (v) { scraped = v; scrapCount += v ? 1 : -1; },
        action: () => _scrapService.toggleScrap(postId),
        onSuccess: (v) => onSuccess?.call(v ? 'scrap_done' : 'scrap_cancel'),
        onError: () => onError?.call('scrap_failed'),
      );
    } finally {
      isScrapping = false;
      safeNotify();
    }
  }
}
