import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

// easy_localization은 번역을 전역에 넣는 공개 API가 없어 내부 클래스를 직접 쓴다.
// 패키지를 올리다 경로·시그니처가 바뀌면 여기서 컴파일 오류로 바로 드러난다.
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';

/// 모든 테스트 파일보다 먼저 실행되는 Flutter 테스트 훅(test/ 아래 전체에 적용).
///
/// easy_localization은 MaterialApp의 `localizationsDelegates`를 통해서만 전역 `.tr()`에
/// 번역을 넣는데, 대부분의 테스트는 delegates 없이 MaterialApp을 띄운다. 그대로 두면
/// `.tr()`이 키 문자열을 그대로 돌려줘 화면에 `attending_count_short` 같은 키가 그려지고,
/// 실제 문구 길이·중복을 검증하지 못한다. delegates를 넘기는 방식은 번역 파일을 비동기로
/// 읽는 동안 화면이 비어 테스트에서 불안정하므로, 여기서 ko 번역을 디스크에서 동기로 읽어
/// 전역에 미리 넣는다(테스트는 모두 ko 로케일로 돈다).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  _loadTranslations(const Locale('ko'));
  await testMain();
}

const String _translationsDir = 'assets/translations';

void _loadTranslations(Locale locale) {
  final file = File('$_translationsDir/${locale.languageCode}.json');
  final translations = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  Localization.load(
    locale,
    translations: Translations(translations),
    fallbackTranslations: Translations(translations),
  );
}
