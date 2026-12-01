import 'dart:io';

/// A single parsed sample from a BLE stream file: `packetnumber,heartrate,temperature`.
class BleSample {
  const BleSample({
    required this.packetNumber,
    required this.heartRate,
    required this.temperature,
  });

  final int packetNumber;
  final double heartRate; // beats per minute
  final double temperature; // degrees Celsius

  /// Parses one line of the form `packetnumber,heartrate,temperature`.
  /// Returns null for blank or malformed lines.
  static BleSample? parse(String line) {
    line = line.trim();
    if (line.isEmpty) return null;
    final parts = line.split(',');
    if (parts.length != 3) return null;
    final packet = int.tryParse(parts[0].trim());
    final hr = double.tryParse(parts[1].trim());
    final temp = double.tryParse(parts[2].trim());
    if (packet == null || hr == null || temp == null) return null;
    return BleSample(
      packetNumber: packet,
      heartRate: hr,
      temperature: temp,
    );
  }
}

/// Result of analyzing a saved BLE stream file for sleep quality.
class SleepAnalysis {
  const SleepAnalysis({
    required this.source,
    required this.packetCount,
    required this.wakefulSamples,
    required this.sleepSamples,
    required this.wakefulnessPercent,
    required this.sleepPercent,
    required this.sleepScore,
    required this.transitions,
    required this.parseErrors,
  });

  /// Name of the file that was analyzed.
  final String source;
  /// Number of successfully parsed sample lines.
  final int packetCount;
  /// Number of samples classified as wakefulness.
  final int wakefulSamples;
  /// Number of samples classified as sleep.
  final int sleepSamples;
  /// Share of samples spent awake, 0..100.
  final double wakefulnessPercent;
  /// Share of samples spent asleep, 0..100.
  final double sleepPercent;
  /// Sleep quality score, 0..100 — higher means more time asleep.
  final int sleepScore;
  /// Number of sleep ↔ wakefulness state transitions.
  final int transitions;
  /// Lines that could not be parsed as samples.
  final int parseErrors;

  bool get isEmpty => packetCount == 0;
}

/// Heart-rate threshold above which an asleep user is considered awake (bpm).
const double kWakeHeartRateThreshold = 67;

/// Temperature threshold below which an asleep user is considered awake (°C).
const double kWakeTemperatureThreshold = 35.8;

/// Hysteresis applied in bpm before wakefulness can end and sleep resume.
const int kHeartRateHysteresis = 3;

/// Hysteresis applied in °C before wakefulness can end and sleep resume.
const double kTemperatureHysteresis = 0.2;

// Thresholds used to end wakefulness (return to sleep), derived from the
// wake thresholds with hysteresis applied in the recovery direction.
//   HR:   wake at > 67,  back to sleep at < 64   (67 - 3)
//   Temp: wake at < 35.8,  back to sleep at > 36   (35.8 + 0.2)
const double _sleepHeartRateThreshold = kWakeHeartRateThreshold - kHeartRateHysteresis;
const double _sleepTemperatureThreshold = kWakeTemperatureThreshold + kTemperatureHysteresis;

/// Analyzes saved BLE stream data and classifies each sample as sleep or
/// wakefulness.
///
/// A sample counts as wakefulness when heart rate is above 67 bpm or
/// temperature is below 35.8 °C. Once awake, the user stays awake until heart
/// rate drops below 64 bpm **and** temperature rises above 36 °C — the
/// hysteresis of 3 bpm and 0.2 °C prevents chattering around the thresholds.
class SleepAnalyzer {
  /// Analyzes the file at [path].
  static Future<SleepAnalysis> analyzeFile(File file) async {
    final contents = await file.readAsString();
    return analyzeText(contents, file.path.split(RegExp(r'[\\/]')).last);
  }

  /// Analyzes free-form text (e.g. pasted stream output) and returns the
  /// classification results. [source] is a label shown in the UI.
  static SleepAnalysis analyzeText(String text, [String source = 'Pasted data']) {
    int wakeful = 0;
    int sleep = 0;
    int errors = 0;
    int transitions = 0;
    bool awake = false; // assume the session starts asleep

    for (final rawLine in text.split(RegExp(r'\r?\n|\r'))) {
      final sample = BleSample.parse(rawLine);
      if (sample == null) {
        if (rawLine.trim().isNotEmpty) errors += 1;
        continue;
      }

      final nowAwake = _classify(sample, awake);
      if (nowAwake != awake) {
        transitions += 1;
        awake = nowAwake;
      }
      if (awake) {
        wakeful += 1;
      } else {
        sleep += 1;
      }
    }

    final total = wakeful + sleep;
    final wakefulnessPercent = total == 0 ? 0.0 : wakeful / total * 100;
    final sleepPercent = total == 0 ? 0.0 : sleep / total * 100;
    final sleepScore = total == 0 ? 0 : sleepPercent.round();

    return SleepAnalysis(
      source: source,
      packetCount: total,
      wakefulSamples: wakeful,
      sleepSamples: sleep,
      wakefulnessPercent: wakefulnessPercent,
      sleepPercent: sleepPercent,
      sleepScore: sleepScore,
      transitions: transitions,
      parseErrors: errors,
    );
  }

  /// Classifies [sample] given the current [awake] state, applying hysteresis.
  static bool _classify(BleSample sample, bool awake) {
    final hr = sample.heartRate;
    final temp = sample.temperature;
    if (awake) {
      // Stay awake until both vitals have recovered past the sleep thresholds.
      return !(hr < _sleepHeartRateThreshold && temp > _sleepTemperatureThreshold);
    }
    // Asleep: wake up if either vital crosses its wake threshold.
    return hr > kWakeHeartRateThreshold || temp < kWakeTemperatureThreshold;
  }
}
