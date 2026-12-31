class PostChangedEvent {
  /// 바뀌거나 삭제된 게시글. [authorId]와 함께 null이면 전체 갱신 신호
  final int? postId;

  /// true면 [postId] 글이 삭제됐다
  final bool isDeleted;

  /// 차단 상태가 바뀐 사용자 — 이 사용자의 글이 목록에서 빠지거나 다시 보여야 한다
  final int? authorId;

  /// true면 [authorId]를 차단했고, false면 차단을 풀었다
  final bool isBlocked;

  const PostChangedEvent._({
    this.postId,
    this.isDeleted = false,
    this.authorId,
    this.isBlocked = false,
  });

  PostChangedEvent.refreshAll() : this._();
  PostChangedEvent.specific(int id) : this._(postId: id);
  PostChangedEvent.deleted(int id) : this._(postId: id, isDeleted: true);
  PostChangedEvent.authorBlocked(int userId)
    : this._(authorId: userId, isBlocked: true);
  PostChangedEvent.authorUnblocked(int userId) : this._(authorId: userId);
}
