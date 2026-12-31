import 'package:flutter_test/flutter_test.dart';

/// 기다릴 Future가 없는 백그라운드 작업이 끝날 때까지 [condition]을 확인한다.
Future<void> waitUntil(bool Function() condition) async {
  final elapsed = Stopwatch()..start();
  while (!condition()) {
    if (elapsed.elapsed > const Duration(seconds: 5)) {
      fail('5초 안에 조건을 만족하지 못함');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
