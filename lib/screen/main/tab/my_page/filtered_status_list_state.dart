import 'package:feple/common/common.dart';
import 'package:feple/common/widget/refreshable_list_state.dart';
import 'package:flutter/material.dart';

/// 상태 필터가 있는 "내 활동" 목록 화면(인증 내역, 신청곡 내역 등)용 —
/// [RefreshableListState]에 상태 필터를 더한다. 화면별 State는
/// fetchItems()/statusOf()만 구현하면 된다.
mixin FilteredStatusListState<T, S, W extends StatefulWidget>
    on RefreshableListState<T, W> {
  S? statusOf(T item);

  S? filter; // null = 전체

  List<T> get filteredItems =>
      filter == null ? items : items.where((i) => statusOf(i) == filter).toList();

  Widget buildFilteredBody({
    required AbstractThemeColors colors,
    required Widget skeleton,
    required Widget emptyState,
    required Widget Function(List<T> items) listBuilder,
  }) =>
      buildRefreshableBody(
        colors: colors,
        displayedItems: filteredItems,
        skeleton: skeleton,
        emptyState: emptyState,
        listBuilder: listBuilder,
      );
}
