import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/features/playback/noc_audio_handler.dart';

class _Handler extends Fake implements NocAudioHandler {
  @override
  final mediaItem = BaseAudioHandler().mediaItem;
}

void main() {
  test('a new title or cover of the playing song is noticed', () async {
    final handler = _Handler();
    final container = ProviderContainer(
      overrides: [audioHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(container.dispose);
    final titles = <String?>[];
    container.listen(
      currentMediaItemProvider.select((item) => item.value?.title),
      (_, title) => titles.add(title),
    );
    const item = MediaItem(id: 'a', title: 'Before');
    handler.mediaItem.add(item);
    await pumpEventQueue();
    handler.mediaItem.add(item.copyWith(title: 'After'));
    await pumpEventQueue();
    expect(titles, ['Before', 'After']);
  });
}
