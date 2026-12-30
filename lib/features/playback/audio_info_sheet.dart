// From Mornye (lib/widgets/audio_info_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the facts come from NocTune's own player and library, and the output
// paths NocTune doesn't have (USB direct, exclusive, casting) are left out.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/format.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/glass_sheet.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../audio_output/audio_output_controller.dart';
import '../audio_output/audio_output_settings.dart';
import '../equalizer/equalizer_controller.dart';
import '../equalizer/equalizer_settings.dart';
import '../extensions/extension_controller.dart';
import 'analysis/audio_analysis.dart';
import 'analysis/audio_analysis_card.dart';
import 'analysis/audio_route_info.dart';
import 'analysis/hires_check_card.dart';
import 'audio_capabilities.dart';
import 'playing_format.dart';

/// Shows what the audio of the playing track is and what happens to it on
/// its way out, and analyses it when asked. It follows the player on to the
/// next track.
Future<void> showAudioInfo(BuildContext context) => showMornyeGlassSheet<void>(
  context,
  builder: (context) => MornyeScrollableSheet(
    builder: (context, controller) => _AudioInfo(controller: controller),
  ),
);

class _AudioInfo extends ConsumerStatefulWidget {
  const _AudioInfo({required this.controller});

  final ScrollController controller;

  @override
  ConsumerState<_AudioInfo> createState() => _AudioInfoState();
}

class _AudioInfoState extends ConsumerState<_AudioInfo>
    with WidgetsBindingObserver {
  AudioRouteInfo? _route;
  AudioRouteStream? _stream;
  Map<String, Object?>? _gainTags;

  /// The song [_stream] and [_gainTags] belong to.
  String? _loaded;
  Timer? _refresh;

  /// Runs while the button says the report was copied: a snack bar would be
  /// behind this sheet.
  Timer? _copied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _copied?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _scheduleRefresh();
    if (state == AppLifecycleState.resumed) unawaited(_refreshRoute());
  }

  /// Headphones, the volume and the like can change while the sheet is open.
  void _scheduleRefresh() {
    _refresh?.cancel();
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _refresh = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refreshRoute()),
    );
  }

  Future<void> _refreshRoute() async {
    final route = await readAudioRouteInfo();
    if (mounted && route != null) setState(() => _route = route);
  }

  void _load(Track track) {
    if (track.uri == _loaded) return;
    _loaded = track.uri;
    _stream = null;
    _gainTags = null;
    final local = AudioAnalysisService.supports(track);
    unawaited(
      readAudioRouteInfo(path: local ? track.uri : null).then((route) {
        if (!mounted || _loaded != track.uri) return;
        setState(() {
          _route = route;
          _stream = route?.stream;
        });
      }),
    );
    if (!local) {
      _gainTags = const {};
      return;
    }
    unawaited(
      ref.read(audioAnalysisServiceProvider).gainTags(track).then((tags) {
        if (!mounted || _loaded != track.uri) return;
        setState(() => _gainTags = tags);
      }),
    );
  }

  /// Where the audio comes from. The folder of an online track names its
  /// source, as `source|track`.
  String _location(Track track) {
    if (track.id != 0) {
      return track.uri.startsWith('content://')
          ? tr('Shared folder')
          : tr('Device storage');
    }
    final source = track.folder.split('|').first;
    for (final extension in ref.watch(extensionControllerProvider).extensions) {
      if (extension.id == source) return extension.displayName;
    }
    return tr('The internet');
  }

  Future<void> _copy(Track track, List<_Section> sections) async {
    final report = StringBuffer('${track.title} – ${track.displayArtist}');
    for (final section in sections) {
      report.write('\n\n${section.title}');
      for (final fact in section.facts) {
        report.write('\n${fact.label}: ${fact.value}');
        if (fact.detail case final detail?) report.write('\n$detail');
      }
    }
    await Clipboard.setData(ClipboardData(text: '$report'));
    if (!mounted) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final track = watchPlayingQuality(ref);
    if (track == null) {
      return MornyeSheetFrame(
        title: tr('Audio info'),
        child: Center(child: Text(tr('Nothing is playing'))),
      );
    }
    _load(track);
    final theme = Theme.of(context);
    final atmos = formatBadges(
      track.codec,
      deviceDecodesAtmos: ref.watch(deviceDecodesAtmosProvider).value ?? false,
    ).atmos;
    final sections = _AudioFacts(
      track: track,
      atmos: atmos,
      location: _location(track),
      route: _route,
      stream: _stream,
      gainTags: _gainTags,
      output: ref.watch(audioOutputProvider),
      equalizer: ref.watch(equalizerProvider),
      bands: ref.watch(equalizerBandsProvider).value?.centers.length,
      speed: ref.watch(
        playbackStateProvider.select((state) => state.value?.speed ?? 1),
      ),
    ).sections();
    return MornyeSheetFrame(
      title: tr('Audio info'),
      subtitle: [
        if (track.codec != null) qualityLabel(track),
        track.title,
      ].join('\n'),
      child: SingleChildScrollView(
        controller: widget.controller,
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final section in sections) ...[
              _SectionHeader(section.title),
              _FactGroup(
                children: [
                  for (final (index, fact) in section.facts.indexed)
                    _FactRow(
                      fact: fact,
                      last: index == section.facts.length - 1,
                    ),
                ],
              ),
            ],
            if (AudioAnalysisService.supports(track)) ...[
              _SectionHeader(tr('Spectrum and level analysis')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AudioAnalysisCard(track: track),
                    if (HiResCheckCard.supports(track)) ...[
                      const SizedBox(height: 16),
                      HiResCheckCard(track: track),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            _FactGroup(
              children: [
                CupertinoButton(
                  minimumSize: const Size.square(48),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  onPressed: () => _copy(track, sections),
                  child: Text(
                    _copied == null
                        ? tr('Copy report')
                        : tr('Audio info copied'),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A section's header, on the row text of the group under it.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 24, 40, 8),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _FactGroup extends StatelessWidget {
  const _FactGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
    child: Material(
      color: MornyeTheme.controlFill(context),
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.fact, required this.last});

  final _Fact fact;
  final bool last;

  static final _digits = RegExp(r'\d+');

  /// [value] with only its digits at one width. On the whole value some
  /// fonts widen the hyphen too, which pulls "Hi-Res" and "16-bit" apart.
  static TextSpan _withTabularDigits(String value) {
    final spans = <TextSpan>[];
    var end = 0;
    for (final match in _digits.allMatches(value)) {
      if (match.start > end) {
        spans.add(TextSpan(text: value.substring(end, match.start)));
      }
      spans.add(
        TextSpan(
          text: match[0],
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      );
      end = match.end;
    }
    if (end < value.length) spans.add(TextSpan(text: value.substring(end)));
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    // The value keeps its natural width up to just over half
                    // the row, so short values never squeeze long labels
                    // onto two lines.
                    builder: (context, constraints) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            fact.label,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.55,
                          ),
                          child: Text.rich(
                            _withTabularDigits(fact.value),
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: fact.emphasis
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: fact.emphasis
                                  ? FontWeight.w600
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (fact.detail case final detail?) ...[
                    const SizedBox(height: 8),
                    Text(detail, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          if (!last)
            Divider(
              height: 1,
              indent: 16,
              color: MornyeTheme.metadataDividerColor(context),
            ),
        ],
      ),
    );
  }
}

class _Section {
  const _Section(this.title, this.facts);

  final String title;
  final List<_Fact> facts;
}

class _Fact {
  const _Fact(this.label, this.value, {this.emphasis = false, this.detail});

  final String label;
  final String value;
  final bool emphasis;
  final String? detail;
}

/// Derives the displayed facts; kept separate from widgets so the copied
/// report matches the sheet exactly. A fact that isn't known is left out.
class _AudioFacts {
  _AudioFacts({
    required this.track,
    required this.atmos,
    required this.location,
    required this.route,
    required this.stream,
    required this.gainTags,
    required this.output,
    required this.equalizer,
    required this.bands,
    required this.speed,
  });

  static String get _notReported => tr('Not reported by Android');

  final Track track;
  final bool atmos;
  final String location;
  final AudioRouteInfo? route;
  final AudioRouteStream? stream;

  /// Null while they are being read.
  final Map<String, Object?>? gainTags;
  final AudioOutputSettings output;
  final EqualizerSettings equalizer;

  /// How many bands the equaliser has, once the phone has said.
  final int? bands;
  final double speed;

  late final bool _lossless = isLossless(track.codec);
  late final int? _sampleRate = track.sampleRate ?? stream?.sampleRate;
  late final int? _bitDepth = track.bitDepth ?? stream?.pcmBits;
  late final int? _channels = stream?.channels;
  late final int? _bitrate = track.bitrate ?? stream?.bitrate;

  List<_Section> sections() => [
    _Section(tr('Source file'), _source()),
    if (_signal() case final facts when facts.isNotEmpty)
      _Section(tr('Signal'), facts),
    _Section(tr('Loudness'), _loudness()),
    _Section(tr('Processing'), _processing()),
    if (route != null) _Section(tr('Output'), _output()),
  ];

  List<_Fact> _source() => [
    if (track.codec case final codec?) ...[
      _Fact(
        tr('Quality'),
        atmos
            ? tr('Dolby Atmos')
            : isHiRes(track)
            ? tr('Hi-Res Lossless')
            : _lossless
            ? tr('Lossless')
            : tr('Lossy'),
        emphasis: true,
      ),
      _Fact(tr('Format'), codecLabel(codec)),
    ] else
      _Fact(tr('Format'), tr('Not known')),
    // Raw is what the reader of a FLAC file hands on, not what is in it.
    if (stream?.mime case final mime? when mime != 'audio/raw')
      _Fact(tr('Codec'), mime),
    if (_sampleRate case final rate?)
      _Fact(tr('Sample rate'), sampleRateLabel(rate)),
    if (_bitDepth case final depth?) _Fact(tr('Bit depth'), '$depth-bit'),
    if (_channels case final count?)
      _Fact(tr('Channels'), _channelCount(count)),
    if (_bitrate case final rate?) _Fact(tr('Bitrate'), bitrateLabel(rate)),
    if (track.duration > Duration.zero)
      _Fact(tr('Duration'), formatDuration(track.duration)),
    if (track.sizeBytes > 0)
      _Fact(
        tr('File size'),
        tr('{sizeBytes} MB', {
          'sizeBytes': (track.sizeBytes / (1024 * 1024)).toStringAsFixed(1),
        }),
      ),
    if ((_pcmRate, _bitrate) case (final pcm?, final rate?))
      _Fact(
        tr('Compression'),
        tr(
          '{rate}% of '
          'uncompressed size',
          {'rate': (rate / pcm * 100).toStringAsFixed(_lossless ? 0 : 1)},
        ),
      ),
    _Fact(tr('Location'), location),
  ];

  /// Bits per second of the audio before it was compressed.
  int? get _pcmRate =>
      switch ((_sampleRate, _lossless ? _bitDepth : 16, _channels)) {
        (final rate?, final bits?, final channels?) => rate * bits * channels,
        _ => null,
      };

  List<_Fact> _signal() => [
    if (_pcmRate case final pcm? when _lossless)
      _Fact(tr('Uncompressed data rate'), bitrateLabel(pcm)),
    if (_sampleRate case final rate?)
      _Fact(
        tr('Frequency range'),
        tr('Up to {sampleRateLabel} (Nyquist)', {
          'sampleRateLabel': sampleRateLabel(rate ~/ 2),
        }),
      ),
    if (_bitDepth case final bits? when _lossless)
      _Fact(tr('Theoretical dynamic range'), '${(6.02 * bits).round()} dB'),
  ];

  List<_Fact> _loudness() {
    final facts = [
      for (final (label, tag, peak) in [
        (tr('Track gain'), 'replaygain_track_gain', false),
        (tr('Track peak'), 'replaygain_track_peak', true),
        (tr('Album gain'), 'replaygain_album_gain', false),
        (tr('Album peak'), 'replaygain_album_peak', true),
      ])
        if (_number(gainTags?[tag]) case final value?)
          _Fact(label, peak ? _peak(value) : _db(value)),
    ];
    return [
      if (facts.isEmpty)
        _Fact(
          tr('Track gain'),
          gainTags == null ? tr('Reading tags...') : tr('No ReplayGain tags'),
        ),
      ...facts,
      // NocTune plays every song at the level it was made.
      _Fact(tr('Volume normalization'), tr('Off')),
    ];
  }

  List<_Fact> _processing() {
    final rate = output.outputRateHz;
    return [
      _Fact(tr('Player'), tr('NocTune built-in player')),
      _Fact(tr('Signal path'), tr('System mixer')),
      if (output.decoder == AudioDecoder.ffmpeg)
        _Fact(tr('Decoder'), tr('FFmpeg · Software'))
      else if (stream?.decoder case final decoder?)
        _Fact(
          tr('Decoder'),
          [
            decoder,
            if (stream?.hardwareDecoder case final hardware?)
              hardware ? tr('Hardware') : tr('Software'),
          ].join(' · '),
        )
      else
        _Fact(tr('Decoder'), tr('Android')),
      _Fact(
        tr('Equalizer'),
        !equalizer.enabled
            ? tr('Off')
            : [
                tr('On'),
                if (bands case final count?)
                  tr('{count} bands', {'count': count}),
                if (equalizer.preampDb != 0)
                  tr('Preamp {db}', {'db': _db(equalizer.preampDb)}),
              ].join(' · '),
      ),
      if ((speed - 1).abs() > 0.001)
        _Fact(tr('Tempo'), '${speed.toStringAsFixed(2)}×'),
      _Fact(tr('Resampling'), switch (_sampleRate) {
        _ when rate == 0 => _notReported,
        final source when source == rate => tr('None, rates match'),
        final source? =>
          '${sampleRateLabel(source)} → ${sampleRateLabel(rate)}',
        null => tr('To {sampleRateLabel}', {
          'sampleRateLabel': sampleRateLabel(rate),
        }),
      }),
      _Fact(tr('Bit-perfect'), tr('No, mixed by the system')),
    ];
  }

  List<_Fact> _output() {
    final route = this.route!;
    final device = route.device;
    final bluetooth = route.bluetoothFormatUnreported;
    final volume = route.volume;
    return [
      _Fact(
        tr('Device'),
        device == null
            ? tr('Unavailable')
            : [
                if (device.type != 'other' || device.name.isEmpty)
                  _deviceType(device.type),
                if (device.name.isNotEmpty) device.name,
              ].join(' · '),
      ),
      if (bluetooth)
        _Fact(
          tr('Bluetooth codec format'),
          tr('Unavailable to this app'),
          detail: tr(
            'Android may show the active codec in Bluetooth settings '
            'without making it available to NocTune. This is separate from '
            "the song's file format.",
          ),
        )
      else
        _Fact(tr('Output sample rate'), _notReported),
      if (route.mixerSampleRate case final rate?)
        _Fact(tr('System default sample rate'), sampleRateLabel(rate)),
      if (device != null) ...[
        _Fact(
          bluetooth
              ? tr('Android PCM sample rates')
              : tr('Device sample rates'),
          device.sampleRates.isEmpty
              ? tr('Any')
              : device.sampleRates.map(sampleRateLabel).join(', '),
        ),
        if (device.bitDepths.isNotEmpty || device.floatOutput)
          _Fact(
            bluetooth ? tr('Android PCM formats') : tr('Device formats'),
            [
              for (final bits in device.bitDepths)
                if (bits != 32 || !device.floatOutput) '$bits-bit',
              if (device.floatOutput) tr('32-bit float'),
            ].join(', '),
          ),
      ],
      if (route.outputChannels case final count?)
        _Fact(tr('Channels'), _channelCount(count)),
      if (route.bufferMs case final buffer?)
        _Fact(
          bluetooth ? tr('System default buffer') : tr('Mixer buffer'),
          [
            '${buffer.toStringAsFixed(1)} ms',
            if (route.framesPerBuffer case final frames?)
              tr('{frames} frames', {'frames': frames}),
          ].join(' · '),
        ),
      if (route.outputLatencyMs case final latency?)
        _Fact(tr('Output latency'), '${latency.toStringAsFixed(1)} ms'),
      if (route.lowLatency case final supported?)
        _Fact(tr('Low-latency audio'), _supported(supported)),
      if (route.proAudio case final supported?)
        _Fact(tr('Pro audio'), _supported(supported)),
      if (route.spatialAvailable != null || route.spatialEnabled != null)
        _Fact(
          tr('Spatial audio'),
          route.spatialAvailable == false
              ? tr('Unavailable')
              : route.spatialEnabled == true
              ? tr('On')
              : tr('Off'),
        ),
      if (route.headTracking == true)
        _Fact(tr('Head tracking'), tr('Supported')),
      if (route.fixedVolume == true)
        _Fact(tr('Volume'), tr('Controlled by the device'))
      else if (volume != null)
        _Fact(
          tr('Volume'),
          route.maxVolume != null
              ? '${volume.round()} / ${route.maxVolume}'
              : '${(volume * 100).round()}%',
        ),
    ];
  }

  static String _supported(bool value) =>
      value ? tr('Supported') : tr('Not supported');

  static String _channelCount(int count) => switch (count) {
    1 => tr('Mono'),
    2 => tr('Stereo'),
    _ => tr('{count} channels', {'count': count}),
  };

  static String _deviceType(String type) => switch (type) {
    'speaker' => tr('Phone speaker'),
    'earpiece' => tr('Earpiece'),
    'wired_headphones' => tr('Wired headphones'),
    'wired_headset' => tr('Wired headset'),
    'line' => tr('Line out'),
    'bluetooth' => tr('Bluetooth'),
    'bluetooth_le' => tr('Bluetooth LE Audio'),
    'usb' => tr('USB audio'),
    'usb_headset' => tr('USB headset'),
    'hdmi' => tr('HDMI'),
    'dock' => tr('Dock'),
    'cast' => tr('Cast'),
    'hearing_aid' => tr('Hearing aid'),
    'airplay' => tr('AirPlay'),
    'car' => tr('Car audio'),
    _ => tr('Other'),
  };
}

/// Signed decibels with a true minus sign.
String _db(double value) {
  final text = value.abs().toStringAsFixed(2);
  if (value.abs() < 0.005) return tr('0.00 dB');
  return '${value < 0 ? '−' : '+'}$text dB';
}

/// A linear sample peak with its level in dBFS.
String _peak(double value) {
  if (value <= 0) return value.toStringAsFixed(6);
  final dbfs = 20 * math.log(value) / math.ln10;
  return tr('{value} · {db}FS', {
    'value': value.toStringAsFixed(6),
    'db': _db(dbfs),
  });
}

final _numberPattern = RegExp(r'[-+]?\d+(?:\.\d+)?');

/// Reads tag values such as "-6.52 dB" or "0.988831".
double? _number(Object? raw) {
  final match = _numberPattern.firstMatch(raw?.toString() ?? '');
  return match == null ? null : double.tryParse(match[0]!);
}
