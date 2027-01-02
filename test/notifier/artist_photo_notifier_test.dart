import 'dart:async';

import 'package:feple/injection.dart';
import 'package:feple/model/artist_photo.dart';
import 'package:feple/screen/main/tab/search/artist_page/image_collection/artist_photo_notifier.dart';
import 'package:feple/service/artist_photo_manageable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockArtistPhotoService extends Mock implements ArtistPhotoManageable {}

ArtistPhoto _photo({
  int id = 1,
  int likeCount = 0,
  bool isLiked = false,
}) =>
    ArtistPhoto(
      photoId: id,
      url: 'https://example.com/$id.jpg',
      uploaderUserId: 10,
      uploaderNickname: 'user',
      createdAt: DateTime(2025),
      title: 'title $id',
      description: 'desc $id',
      likeCount: likeCount,
      isLiked: isLiked,
      isAnonymous: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockArtistPhotoService mockService;
  late ArtistPhotoNotifier notifier;

  setUp(() {
    mockService = MockArtistPhotoService();
    if (sl.isRegistered<ArtistPhotoManageable>()) {
      sl.unregister<ArtistPhotoManageable>();
    }
    sl.registerSingleton<ArtistPhotoManageable>(mockService);
    notifier = ArtistPhotoNotifier(artistId: 1);
  });

  tearDown(() {
    sl.unregister<ArtistPhotoManageable>();
  });

  group('loadPhotos', () {
    test('성공 시 photos 목록 채우고 isLoading false', () async {
      final photos = [_photo(id: 1), _photo(id: 2)];
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => photos);

      await notifier.loadPhotos();

      expect(notifier.photos, photos);
      expect(notifier.isLoading, false);
    });

    test('서비스 예외 시 photos 비어있고 isLoading false', () async {
      when(() => mockService.fetchPhotos(1)).thenThrow(Exception('network'));

      await notifier.loadPhotos();

      expect(notifier.photos, isEmpty);
      expect(notifier.isLoading, false);
      expect(notifier.loadError, isNotNull);
      expect(notifier.errorKey, isNull, reason: '화면에 안내하므로 스낵바는 띄우지 않는다');
    });

    test('목록이 있을 때 재조회하면 로딩 표시 없이 유지하고, 실패하면 스낵바로만 알린다', () async {
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => [_photo()]);
      await notifier.loadPhotos();
      when(() => mockService.fetchPhotos(1)).thenThrow(Exception('network'));
      final loading = <bool>[];
      notifier.addListener(() => loading.add(notifier.isLoading));

      await notifier.loadPhotos();

      expect(loading, everyElement(isFalse));
      expect(notifier.photos, hasLength(1));
      expect(notifier.loadError, isNull);
      expect(notifier.errorKey, 'err_fetch_data');
    });

    test('먼저 출발한 조회가 늦게 와도 새 목록을 덮지 않는다', () async {
      final old = Completer<List<ArtistPhoto>>();
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) => old.future);
      final first = notifier.loadPhotos();
      when(() => mockService.fetchPhotos(1))
          .thenAnswer((_) async => [_photo(id: 1), _photo(id: 2)]);
      await notifier.loadPhotos();

      old.complete([_photo(id: 1)]);
      await first;

      expect(notifier.photos, hasLength(2));
    });
  });

  group('toggleLike', () {
    test('좋아요 없던 사진 토글 시 isLiked true, likeCount +1', () async {
      when(() => mockService.fetchPhotos(1))
          .thenAnswer((_) async => [_photo(id: 1, likeCount: 5, isLiked: false)]);
      when(() => mockService.toggleLike(1, 1)).thenAnswer((_) async {});
      await notifier.loadPhotos();

      await notifier.toggleLike(1);

      expect(notifier.photos.first.isLiked, true);
      expect(notifier.photos.first.likeCount, 6);
    });

    test('이미 좋아요한 사진 토글 시 isLiked false, likeCount -1', () async {
      when(() => mockService.fetchPhotos(1))
          .thenAnswer((_) async => [_photo(id: 1, likeCount: 3, isLiked: true)]);
      when(() => mockService.toggleLike(1, 1)).thenAnswer((_) async {});
      await notifier.loadPhotos();

      await notifier.toggleLike(1);

      expect(notifier.photos.first.isLiked, false);
      expect(notifier.photos.first.likeCount, 2);
    });

    test('likeCount 내림차순으로 재정렬', () async {
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => [
            _photo(id: 1, likeCount: 10, isLiked: false),
            _photo(id: 2, likeCount: 3, isLiked: false),
          ]);
      when(() => mockService.toggleLike(1, 2)).thenAnswer((_) async {});
      await notifier.loadPhotos();

      await notifier.toggleLike(2);

      expect(notifier.photos.first.photoId, 1);
      expect(notifier.photos.last.likeCount, 4);
    });

    test('서비스 예외 시 원본 항목 복원 (fetchPhotos 추가 호출 없음)', () async {
      final original = _photo(id: 1, likeCount: 5, isLiked: false);
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => [original]);
      when(() => mockService.toggleLike(1, 1)).thenThrow(Exception('err'));
      await notifier.loadPhotos();

      await notifier.toggleLike(1);

      expect(notifier.photos.first.isLiked, false);
      expect(notifier.photos.first.likeCount, 5);
      // 오류 시 전체 재로드 없이 원본 복원
      verify(() => mockService.fetchPhotos(1)).called(1);
    });

    test('likeCount=0인 좋아요 상태 사진 토글 시 likeCount -1 (낙관적 업데이트)', () async {
      when(() => mockService.fetchPhotos(1))
          .thenAnswer((_) async => [_photo(id: 1, likeCount: 0, isLiked: true)]);
      when(() => mockService.toggleLike(1, 1)).thenAnswer((_) async {});
      await notifier.loadPhotos();

      await notifier.toggleLike(1);

      expect(notifier.photos.first.isLiked, false);
      expect(notifier.photos.first.likeCount, -1);
    });

    test('존재하지 않는 photoId로 toggleLike 시 서비스 미호출 상태 변경 없음', () async {
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => []);
      await notifier.loadPhotos();

      await notifier.toggleLike(99);

      expect(notifier.photos, isEmpty);
      verifyNever(() => mockService.toggleLike(any(), any()));
    });
  });

  group('deletePhoto', () {
    test('삭제 성공 시 loadPhotos 호출', () async {
      when(() => mockService.deletePhoto(1, 1)).thenAnswer((_) async {});
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => []);

      await notifier.deletePhoto(1);

      verify(() => mockService.deletePhoto(1, 1)).called(1);
      verify(() => mockService.fetchPhotos(1)).called(1);
    });

    test('삭제에 성공하면 재조회가 실패해도 사진이 사라지고 오류를 알리지 않는다', () async {
      when(() => mockService.fetchPhotos(1))
          .thenAnswer((_) async => [_photo(id: 1), _photo(id: 2)]);
      await notifier.loadPhotos();
      when(() => mockService.deletePhoto(1, 1)).thenAnswer((_) async {});
      when(() => mockService.fetchPhotos(1)).thenThrow(Exception('network'));

      await notifier.deletePhoto(1);

      expect(notifier.photos.single.photoId, 2);
      expect(notifier.errorKey, isNull);
    });

    test('삭제 전에 출발한 조회가 늦게 와도 지운 사진이 되살아나지 않는다', () async {
      final both = [_photo(id: 1), _photo(id: 2)];
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => both);
      await notifier.loadPhotos();
      final old = Completer<List<ArtistPhoto>>();
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) => old.future);
      final refresh = notifier.loadPhotos();
      when(() => mockService.deletePhoto(1, 1)).thenAnswer((_) async {});
      when(() => mockService.fetchPhotos(1)).thenThrow(Exception('network'));

      await notifier.deletePhoto(1);
      old.complete(both);
      await refresh;

      expect(notifier.photos.single.photoId, 2);
    });

    test('삭제 실패 시 errorKey 설정', () async {
      when(() => mockService.deletePhoto(1, 1)).thenThrow(Exception('err'));

      await notifier.deletePhoto(1);

      expect(notifier.errorKey, 'photo_delete_failed');
    });
  });

  group('updatePhoto', () {
    test('수정 성공 시 loadPhotos 호출', () async {
      when(() => mockService.updatePhoto(1, 1, '새 제목', '새 설명'))
          .thenAnswer((_) async {});
      when(() => mockService.fetchPhotos(1)).thenAnswer((_) async => []);

      expect(await notifier.updatePhoto(1, '새 제목', '새 설명'), isNull);

      verify(() => mockService.fetchPhotos(1)).called(1);
      verify(() => mockService.updatePhoto(1, 1, '새 제목', '새 설명')).called(1);
    });

    test('수정 실패 시 오류 문구 키를 돌려준다', () async {
      when(() => mockService.updatePhoto(any(), any(), any(), any()))
          .thenThrow(Exception('err'));

      expect(await notifier.updatePhoto(1, '제목', '설명'), 'photo_update_failed');
      expect(notifier.errorKey, isNull);
    });
  });
}
