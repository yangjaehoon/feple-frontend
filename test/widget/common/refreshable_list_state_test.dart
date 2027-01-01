import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/widget/refreshable_list_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 조회마다 응답 시점을 테스트가 정한다.
class _Requests {
  final pending = <Completer<List<String>>>[];
  final forced = <bool>[];

  Future<List<String>> fetch() {
    forced.add(isForcedRefreshZone);
    pending.add(Completer<List<String>>());
    return pending.last.future;
  }
}

class _ListScreen extends StatefulWidget {
  final _Requests requests;

  const _ListScreen(this.requests);

  @override
  State<_ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<_ListScreen>
    with RefreshableListState<String, _ListScreen> {
  @override
  Future<List<String>> fetchItems() => widget.requests.fetch();

  @override
  void initState() {
    super.initState();
    loadItems();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: isLoadingItems
            ? const Text('LOADING')
            : Column(children: [for (final item in items) Text(item)]),
      );
}

void main() {
  late _Requests requests;

  // 첫 pump에서 응답이 상태에 반영되고, 그때 예약된 프레임은 다음 pump에서 그려진다
  Future<void> settleResponse(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  Future<_ListScreenState> pump(WidgetTester tester) async {
    requests = _Requests();
    await tester.pumpWidget(CustomThemeHolder(
      theme: CustomTheme.light,
      changeTheme: (_) {},
      child: MaterialApp(home: _ListScreen(requests)),
    ));
    requests.pending[0].complete(['A', 'B']);
    await settleResponse(tester);
    return tester.state<_ListScreenState>(find.byType(_ListScreen));
  }

  testWidgets('새로고침 중에 지운 항목이 늦은 응답으로 되살아나지 않는다', (tester) async {
    final state = await pump(tester);
    unawaited(state.refreshItems());

    state.updateItems((items) => items.where((i) => i != 'B').toList());
    requests.pending[1].complete(['A', 'B']); // 삭제 전에 읽은 목록
    await settleResponse(tester);
    expect(find.text('B'), findsNothing);

    requests.pending[2].complete(['A', 'C']);
    await settleResponse(tester);
    expect(find.text('C'), findsOneWidget);
  });

  testWidgets('진행 중인 조회가 없으면 바로 반영하고 다시 불러오지 않는다', (tester) async {
    final state = await pump(tester);

    state.updateItems((items) => ['A']);
    await tester.pump();

    expect(find.text('B'), findsNothing);
    expect(requests.pending, hasLength(1));
  });

  testWidgets('조용한 새로고침도 캐시가 아닌 서버에서 읽는다', (tester) async {
    final state = await pump(tester);

    unawaited(state.refreshItems(silent: true));

    expect(requests.forced, [false, true]);
    requests.pending[1].complete([]);
    await tester.pump();
  });

  testWidgets('조용한 새로고침이 겹쳐도 사용자가 요청한 새로고침의 실패는 알린다', (tester) async {
    final state = await pump(tester);
    unawaited(state.refreshItems());
    unawaited(state.refreshItems(silent: true));

    requests.pending[1].completeError(Exception('서버 오류'));
    await settleResponse(tester);

    expect(find.text('err_fetch_data'.tr()), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    requests.pending[2].complete(['A']);
    await tester.pump();
  });
}
