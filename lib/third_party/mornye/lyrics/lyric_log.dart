import '../../../core/app_log.dart';

/// The app's log, under one name.
class LyricLog {
  const LyricLog(this.tag);

  final String tag;

  void w(Object message) => AppLog.instance.warning(tag, message);
  void d(Object message) => AppLog.instance.detail(tag, message);
}
