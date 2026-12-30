import 'package:just_audio/just_audio.dart';

/// The order a shuffled queue plays in. just_audio's own puts a song that is
/// added later anywhere, so it may land among those already played. Here it
/// plays before the song it was put in front of, or last.
class QueueShuffleOrder extends DefaultShuffleOrder {
  QueueShuffleOrder({super.random});

  /// The song in the queue the next one put right after it is to follow,
  /// wherever that is in this order.
  int? follow;

  /// Where in this order the next song put in the queue is to play, ahead of
  /// [follow].
  int? place;

  @override
  void insert(int index, int count) {
    for (final (at, other) in indices.indexed) {
      if (other >= index) indices[at] = other + count;
    }
    final after = follow != null && follow == index - 1;
    if (after) follow = null;
    final at =
        place ??
        (after
            ? indices.indexOf(index - 1) + 1
            : indices.indexOf(index + count));
    place = null;
    indices.insertAll(at < 0 || at > indices.length ? indices.length : at, [
      for (var i = 0; i < count; i++) index + i,
    ]);
  }
}
