import 'dart:async';

import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/screen/main/tab/search/search_suggestions_controller.dart';
import 'package:feple/service/search_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSearchService extends Mock implements SearchService {}

void main() {
  const suggestion = SearchSuggestion('아이유', SearchType.artist);
  late MockSearchService service;
  late SearchSuggestionsController controller;

  setUp(() {
    service = MockSearchService();
    controller = SearchSuggestionsController(service);
  });

  testWidgets('연달아 입력하면 마지막 검색어만 조회한다', (tester) async {
    when(() => service.suggestions(any())).thenAnswer((_) async => [suggestion]);

    controller.schedule('아');
    controller.schedule('아이');
    await tester.pump(AppDimens.debounceSearch);

    verify(() => service.suggestions('아이')).called(1);
    verifyNever(() => service.suggestions('아'));
    expect(controller.value, [suggestion]);
    controller.dispose();
  });

  testWidgets('비운 뒤 늦게 온 응답은 목록을 되살리지 않는다', (tester) async {
    final response = Completer<List<SearchSuggestion>>();
    when(() => service.suggestions(any())).thenAnswer((_) => response.future);

    controller.schedule('아이유');
    await tester.pump(AppDimens.debounceSearch);
    controller.clear();
    response.complete([suggestion]);
    await tester.pump();

    expect(controller.value, isEmpty);
    controller.dispose();
  });

  testWidgets('화면이 닫힌 뒤 온 응답은 무시한다', (tester) async {
    final response = Completer<List<SearchSuggestion>>();
    when(() => service.suggestions(any())).thenAnswer((_) => response.future);

    controller.schedule('아이유');
    await tester.pump(AppDimens.debounceSearch);
    controller.dispose();
    response.complete([suggestion]);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
