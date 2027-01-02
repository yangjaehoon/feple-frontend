import 'package:feple/model/notification_filter.dart';
import 'package:feple/model/notification_page.dart';

export 'package:feple/model/notification_filter.dart';

abstract class NotificationFeedable {
  Future<NotificationPage> fetchPage(int page, {NotificationFilter filter = NotificationFilter.all});
  Future<void> markRead(int id);

  /// 탭한 푸시에 해당하는 내 알림을 읽음 처리한다. 푸시 한 번은 여러 사람에게 함께
  /// 가서 알림 id 대신 발송 단위 키([pushKey])가 실려 온다.
  Future<void> markReadByPush(String pushKey);
  Future<void> markAllRead();
  Future<void> delete(int id);
  Future<void> deleteAll();
}
