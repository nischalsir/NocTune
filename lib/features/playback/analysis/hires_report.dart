// From Mornye (lib/services/hires_check_service.dart and
// lib/widgets/hires_report_content.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// English only, and only the fields NocTune shows.

import 'dart:math' as math;

/// What reading the whole file found, section by section. The status words
/// are the Rust checker's; see its `Report`.
class HiResReport {
  /// 'corrupt', 'lossy', 'upscaled', 'suspect', 'limited', 'clean' or
  /// 'inconclusive'.
  final String grade;

  /// 'verified', 'unverified', 'checksum_mismatch', 'length_mismatch' or
  /// 'decode_error'.
  final String integrityStatus;
  final String computedMd5;
  final int declaredFrames;
  final int decodedFrames;

  /// 'full', 'padded', 'coarse', 'near_16bit', 'float' or 'unmeasured'.
  final String bitDepthStatus;

  /// Resolution the spacing of the quiet samples shows; 0 when not measured.
  final double resolutionBits;

  /// Where the spectrum steps down and stays down; 0 when it does not.
  final double lowpassHz;
  final double lowpassDropDb;

  /// 'none', 'format', 'source_rate', 'high', 'medium' or 'low'.
  final String lowpassClass;

  /// 'found', 'suspected', 'not_found' or 'not_checked'.
  final String lossyStatus;

  /// 'aac', 'vorbis', 'mp3', or empty when no frame pattern showed.
  final String lossyFamily;
  final int lossyFrameSamples;
  final double lossyScore;

  /// The score from which a pattern of the kind measured counts as found.
  final double lossyFoundScore;

  /// That score for AAC and Vorbis (the Rust checker's `GRID_SCORE`), which
  /// a report without its own figure is read with.
  static const double _longTransformFoundScore = 12;

  /// The average spectrum in dB below its peak, [spectrumStepHz] apart.
  final double spectrumStepHz;
  final List<double> spectrumDb;

  const HiResReport({
    this.grade = '',
    this.integrityStatus = '',
    this.computedMd5 = '',
    this.declaredFrames = 0,
    this.decodedFrames = 0,
    this.bitDepthStatus = '',
    this.resolutionBits = 0,
    this.lowpassHz = 0,
    this.lowpassDropDb = 0,
    this.lowpassClass = 'none',
    this.lossyStatus = '',
    this.lossyFamily = '',
    this.lossyFrameSamples = 0,
    this.lossyScore = 0,
    this.lossyFoundScore = _longTransformFoundScore,
    this.spectrumStepHz = 0,
    this.spectrumDb = const [],
  });

  factory HiResReport.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> section(String key) =>
        (json[key] as Map?)?.cast<String, dynamic>() ?? const {};
    final integrity = section('integrity');
    final bitDepth = section('bit_depth');
    final bandwidth = section('bandwidth');
    final lossy = section('lossy');
    final spectrum = section('spectrum');
    return HiResReport(
      grade: json['grade'] as String? ?? '',
      integrityStatus: integrity['status'] as String? ?? '',
      computedMd5: integrity['computed_md5'] as String? ?? '',
      declaredFrames: (integrity['declared_frames'] as num?)?.toInt() ?? 0,
      decodedFrames: (integrity['decoded_frames'] as num?)?.toInt() ?? 0,
      bitDepthStatus: bitDepth['status'] as String? ?? '',
      resolutionBits: (bitDepth['resolution_bits'] as num?)?.toDouble() ?? 0,
      lowpassHz: (bandwidth['lowpass_hz'] as num?)?.toDouble() ?? 0,
      lowpassDropDb: (bandwidth['lowpass_drop_db'] as num?)?.toDouble() ?? 0,
      lowpassClass: bandwidth['lowpass_class'] as String? ?? 'none',
      lossyStatus: lossy['status'] as String? ?? '',
      lossyFamily: lossy['family'] as String? ?? '',
      lossyFrameSamples: (lossy['frame_samples'] as num?)?.toInt() ?? 0,
      lossyScore: (lossy['score'] as num?)?.toDouble() ?? 0,
      lossyFoundScore: switch ((lossy['found_score'] as num?)?.toDouble()) {
        final score? when score > 0 => score,
        _ => _longTransformFoundScore,
      },
      spectrumStepHz: (spectrum['step_hz'] as num?)?.toDouble() ?? 0,
      spectrumDb: [
        for (final value in spectrum['db'] as List? ?? const [])
          (value as num).toDouble(),
      ],
    );
  }
}

/// Evidence from the Rust Hi-Res checker: of a sample from the middle of
/// the file, or with a [report] of all of it.
class HiResCheckResult {
  final String verdict;
  final int declaredSampleRate;
  final double cutoffFrequencyHz;
  final double totalDurationSeconds;

  final HiResReport report;
  final double brickwallHz;
  final int declaredBitDepth;
  final int effectiveBitDepth;

  /// For a fake: 'certain' or 'likely'. Empty otherwise.
  final String confidence;

  /// 'sample_hold', 'linear_interpolation', 'imaging', or empty.
  final String upsamplingArtifact;

  /// Highest frequency whose level still moves with the music; 0 when not
  /// measured.
  final double musicCutoffHz;

  /// True when the content past [musicCutoffHz] is steady noise (a DSD or
  /// analog tape transfer), so [cutoffFrequencyHz] is where noise ends.
  final bool ultrasonicNoiseOnly;

  const HiResCheckResult({
    this.verdict = '',
    this.declaredSampleRate = 0,
    this.cutoffFrequencyHz = 0,
    this.totalDurationSeconds = 0,
    this.brickwallHz = 0,
    this.declaredBitDepth = 0,
    this.effectiveBitDepth = 0,
    this.confidence = '',
    this.upsamplingArtifact = '',
    this.musicCutoffHz = 0,
    this.ultrasonicNoiseOnly = false,
    this.report = const HiResReport(),
  });

  factory HiResCheckResult.fromJson(Map<String, dynamic> json) {
    final report = json['report'];
    return HiResCheckResult(
      report: report is Map
          ? HiResReport.fromJson(report.cast<String, dynamic>())
          : const HiResReport(),
      verdict: json['verdict'] as String? ?? '',
      declaredSampleRate: (json['declared_sample_rate'] as num?)?.toInt() ?? 0,
      cutoffFrequencyHz: (json['cutoff_frequency_hz'] as num?)?.toDouble() ?? 0,
      totalDurationSeconds: (json['total_duration_s'] as num?)?.toDouble() ?? 0,
      brickwallHz: (json['brickwall_hz'] as num?)?.toDouble() ?? 0,
      declaredBitDepth: (json['declared_bit_depth'] as num?)?.toInt() ?? 0,
      effectiveBitDepth: (json['effective_bit_depth'] as num?)?.toInt() ?? 0,
      confidence: json['confidence'] as String? ?? '',
      upsamplingArtifact: json['upsampling_artifact'] as String? ?? '',
      musicCutoffHz: (json['music_cutoff_hz'] as num?)?.toDouble() ?? 0,
      ultrasonicNoiseOnly: json['ultrasonic_noise_only'] == true,
    );
  }

  bool get isFake => verdict == 'fake_hires';

  bool get isCertain => isFake && confidence == 'certain';

  bool get hasLimitedBandwidth => verdict == 'band_limited';
}

/// How much a finding matters, which picks its icon and color.
enum HiResLevel { ok, info, warning, bad }

/// One test of a report: what it found, in sentences, and its measurements
/// as label and value.
class HiResReportSection {
  const HiResReportSection({
    required this.title,
    required this.level,
    required this.texts,
    this.rows = const [],
  });

  final String title;
  final HiResLevel level;
  final List<String> texts;
  final List<(String, String)> rows;
}

/// The words of a whole-file report: the outcome, then one section per
/// test. The card, the list of a several-song check and the shared text all
/// read them from here, so they cannot say different things.
class HiResReportContent {
  const HiResReportContent._({
    required this.level,
    required this.title,
    required this.body,
    required this.sections,
    required this.footer,
  });

  factory HiResReportContent.of(HiResCheckResult result) {
    final report = result.report;
    final (level, title, body) = _outcome(result, report);
    return HiResReportContent._(
      level: level,
      title: title,
      body: body,
      sections: [
        _integrity(result, report),
        _bitDepth(result, report),
        _frequency(result, report),
        _lossy(result, report),
      ],
      footer: result.totalDurationSeconds > 0
          ? 'Read all ${_time(result.totalDurationSeconds)} of the audio. No analysis can certify the original master.'
          : null,
    );
  }

  final HiResLevel level;
  final String title;
  final String? body;
  final List<HiResReportSection> sections;

  /// How much audio was read, and what no analysis can promise.
  final String? footer;

  /// The low-pass sits where a lossy encoder would put it, not a master.
  static bool lowpassIsSuspect(HiResReport report) =>
      report.lowpassDropDb >= 25 &&
      (report.lowpassClass == 'low' || report.lowpassClass == 'medium');

  /// The report as plain text, under the [name] of the song it is about.
  String text({String? name}) => [
    if (name != null && name.isNotEmpty) name,
    title,
    ?body,
    for (final section in sections) ...[
      '',
      section.title,
      ...section.texts,
      for (final (label, value) in section.rows) '$label: $value',
    ],
    if (footer != null) ...['', footer!],
  ].join('\n');

  static String _codec(HiResReport report) => switch (report.lossyFamily) {
    'aac' => 'AAC',
    'vorbis' => 'Vorbis',
    'mp3' => 'MP3',
    _ => '',
  };

  static (HiResLevel, String, String?) _outcome(
    HiResCheckResult result,
    HiResReport report,
  ) {
    return switch (report.grade) {
      'corrupt' => (
        HiResLevel.bad,
        'Damaged file',
        'The audio in this file is not what was written when it was made. Get a fresh copy.',
      ),
      'lossy' => (
        HiResLevel.bad,
        'Made from a lossy file',
        'The audio carries the frame pattern of ${_codec(report)} compression. It was lossy before it was saved as lossless, and that detail does not come back.',
      ),
      'upscaled' => (
        result.isCertain ? HiResLevel.bad : HiResLevel.warning,
        result.isCertain ? 'Fake Hi-Res' : 'Likely fake Hi-Res',
        'The file claims more resolution than its audio has.',
      ),
      'suspect' => (
        HiResLevel.warning,
        'Signs of a lower-quality source',
        'Some of the evidence points to a lossy or lower-resolution source. It is not enough to be sure.',
      ),
      'limited' => (
        HiResLevel.info,
        'Limited bandwidth',
        'A lower cutoff can come from mastering. It does not, by itself, prove upsampling.',
      ),
      'clean' => (
        HiResLevel.ok,
        'No problems found',
        'Nothing in the audio points to damage, upscaling or lossy compression.',
      ),
      _ => (
        HiResLevel.info,
        'Inconclusive: the analyzed segment is too quiet or short',
        null,
      ),
    };
  }

  static HiResReportSection _integrity(
    HiResCheckResult result,
    HiResReport report,
  ) {
    final rate = math.max(result.declaredSampleRate, 1);
    final decoded = _time(report.decodedFrames / rate);
    final (level, text) = switch (report.integrityStatus) {
      'verified' => (
        HiResLevel.ok,
        'The audio matches the checksum stored in the file.',
      ),
      'checksum_mismatch' => (
        HiResLevel.bad,
        'The decoded audio does not match the checksum stored in the file.',
      ),
      'length_mismatch' => (
        HiResLevel.bad,
        'The file holds $decoded of the ${_time(report.declaredFrames / rate)} it declares.',
      ),
      'decode_error' => (
        HiResLevel.bad,
        'Decoding stopped at $decoded. The file is cut short or damaged.',
      ),
      _ => (
        HiResLevel.info,
        'The file stores no checksum to compare. All of it decoded without errors.',
      ),
    };
    return HiResReportSection(
      title: 'Integrity',
      level: level,
      texts: [text],
      rows: [
        if (report.computedMd5.isNotEmpty)
          ('Checksum (MD5)', report.computedMd5),
      ],
    );
  }

  static HiResReportSection _bitDepth(
    HiResCheckResult result,
    HiResReport report,
  ) {
    final declared = result.declaredBitDepth;
    final used = result.effectiveBitDepth;
    final resolution = report.resolutionBits;
    final (level, text) = switch (report.bitDepthStatus) {
      'full' => (HiResLevel.ok, 'All $declared bits carry audio.'),
      'padded' => (
        declared > 16 && used <= 16 ? HiResLevel.bad : HiResLevel.info,
        'Declares $declared-bit but only $used bits carry data',
      ),
      'coarse' => (
        resolution <= 17 ? HiResLevel.warning : HiResLevel.info,
        'Every bit is in use, but quiet samples are spaced like ${_number(resolution)}-bit audio. The file was probably scaled up from a lower resolution.',
      ),
      'near_16bit' => (
        HiResLevel.warning,
        'The samples sit on a 16-bit grid with low-level noise on top: a 16-bit source stored as $declared-bit.',
      ),
      'float' => (
        HiResLevel.info,
        'Floating-point audio has no fixed bit depth to check.',
      ),
      _ => (
        HiResLevel.info,
        'Too few quiet samples to measure the real resolution.',
      ),
    };
    return HiResReportSection(
      title: 'Bit depth',
      level: level,
      texts: [text],
      rows: [
        if (declared > 0)
          ('Active / stored bits', '${used > 0 ? used : '?'} / $declared'),
        if (declared >= 24 && used == declared && resolution > 0)
          ('Measured resolution', '${_number(resolution)} bits'),
      ],
    );
  }

  static HiResReportSection _frequency(
    HiResCheckResult result,
    HiResReport report,
  ) {
    final lowpass = _kHz(report.lowpassHz);
    final upsampling = <String>[
      if (result.upsamplingArtifact == 'sample_hold')
        'Every sample is repeated: upsampled by duplication',
      if (result.upsamplingArtifact == 'linear_interpolation')
        'In-between samples are linearly interpolated',
      if (result.upsamplingArtifact == 'imaging')
        'The spectrum contains mirrored bands consistent with upsampling.',
      if (result.isFake &&
          result.confidence == 'likely' &&
          result.upsamplingArtifact.isEmpty &&
          result.brickwallHz > 0)
        'A sharp roll-off near ${_kHz(result.brickwallHz)} and the measured noise floor suggest a lower-rate source.',
    ];
    final level = upsampling.isNotEmpty
        ? (result.isCertain ? HiResLevel.bad : HiResLevel.warning)
        : lowpassIsSuspect(report)
        ? HiResLevel.warning
        : report.lowpassClass == 'source_rate' || result.hasLimitedBandwidth
        ? HiResLevel.info
        : HiResLevel.ok;
    return HiResReportSection(
      title: 'Frequency range',
      level: level,
      texts: [
        ...upsampling,
        switch (report.lowpassClass) {
          'format' =>
            "Cut at $lowpass, just below the limit of this sample rate: the format's own filter.",
          'source_rate' =>
            'Cut at $lowpass, where a 44.1 or 48 kHz recording ends. The higher sample rate holds no music above it.',
          'high' =>
            'Cut at $lowpass. A mastering filter does this, and so do MP3 at 320 kbps and Opus.',
          'medium' =>
            'Cut at $lowpass, where lossy encoders near 192 kbps cut. A full-quality master rarely stops this low.',
          'low' => 'Cut at $lowpass, where lossy encoders near 128 kbps cut.',
          _ => 'No sharp cut stands out in the spectrum.',
        },
        if (result.ultrasonicNoiseOnly)
          'Energy above ${_kHz(result.musicCutoffHz)} is mostly steady in the analyzed segment and may be noise.',
        if (result.hasLimitedBandwidth && report.grade != 'limited') 'A lower cutoff can come from mastering. It does not, by itself, prove upsampling.',
      ],
      rows: [
        ('Sample Rate', _kHz(result.declaredSampleRate.toDouble())),
        ('Nyquist', _kHz(result.declaredSampleRate / 2)),
        ('Estimated cutoff', '~${_kHz(result.cutoffFrequencyHz)}'),
        if (report.lowpassHz > 0)
          (
            'Low-pass',
            '$lowpass, ${report.lowpassDropDb.toStringAsFixed(0)} dB drop',
          ),
      ],
    );
  }

  static HiResReportSection _lossy(
    HiResCheckResult result,
    HiResReport report,
  ) {
    final (level, text) = switch (report.lossyStatus) {
      'found' => (
        HiResLevel.bad,
        'Found the frame pattern of ${_codec(report)}: one block every ${report.lossyFrameSamples} samples, in step through the whole file. Audio that was never compressed does not have it.',
      ),
      'suspected' when report.lossyFamily.isNotEmpty => (
        HiResLevel.warning,
        'A faint MP3 frame pattern showed, too weak to be sure.',
      ),
      'suspected' => (
        HiResLevel.warning,
        'No frame pattern was found, but the low-pass above is where a lossy encoder would cut.',
      ),
      'not_found' => (
        HiResLevel.ok,
        'No frame pattern of AAC, Vorbis or MP3 was found. Opus leaves none, and resampling after decoding erases the others, so this does not rule out a lossy source.',
      ),
      _ when result.declaredSampleRate > 48000 => (
        HiResLevel.info,
        'Not checked. Above 48 kHz a lossy source would have been resampled, which hides its frame pattern.',
      ),
      _ => (HiResLevel.info, 'Not checked: too little audio to measure.'),
    };
    return HiResReportSection(
      title: 'Lossy compression',
      level: level,
      texts: [text],
      rows: [
        if (report.lossyScore > 0)
          (
            'Pattern strength',
            '${_number(report.lossyScore)} (found from ${report.lossyFoundScore.round()})',
          ),
      ],
    );
  }

  static String _kHz(double hz) => '${(hz / 1000).toStringAsFixed(1)} kHz';

  /// One decimal, dropped when it is zero.
  static String _number(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);

  static String _time(double seconds) {
    final whole = seconds.floor();
    return '${whole ~/ 60}:${(whole % 60).toString().padLeft(2, '0')}';
  }
}
