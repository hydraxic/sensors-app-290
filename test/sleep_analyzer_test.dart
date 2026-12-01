import 'package:flutter_test/flutter_test.dart';

import '../lib/ble/sleep_analyzer.dart';

String streamOf(List<String> samples) => samples.join('\n');

void main() {
  group('BleSample.parse', () {
    test('parses a valid sample line', () {
      final sample = BleSample.parse('1,72,35.5')!;
      expect(sample.packetNumber, 1);
      expect(sample.heartRate, 72);
      expect(sample.temperature, 35.5);
    });

    test('handles whitespace around fields', () {
      final sample = BleSample.parse(' 2 , 80 , 33 ')!;
      expect(sample.packetNumber, 2);
      expect(sample.heartRate, 80);
      expect(sample.temperature, 33);
    });

    test('returns null for blank lines', () {
      expect(BleSample.parse(''), isNull);
      expect(BleSample.parse('   '), isNull);
    });

    test('returns null for malformed lines', () {
      expect(BleSample.parse('1,72'), isNull);
      expect(BleSample.parse('1,72,35,extra'), isNull);
      expect(BleSample.parse('abc,72,35'), isNull);
      expect(BleSample.parse('1,xyz,35'), isNull);
    });
  });

  group('SleepAnalyzer thresholds', () {
    test('steady sleep values score 100', () {
      final result = SleepAnalyzer.analyzeText(streamOf(List.generate(100, (_) => '1,60,36')));
      expect(result.packetCount, 100);
      expect(result.sleepSamples, 100);
      expect(result.wakefulSamples, 0);
      expect(result.sleepScore, 100);
      expect(result.transitions, 0);
    });

    test('steady wake values score 0', () {
      final result = SleepAnalyzer.analyzeText(streamOf(List.generate(100, (_) => '1,80,33')));
      expect(result.packetCount, 100);
      expect(result.sleepSamples, 0);
      expect(result.wakefulSamples, 100);
      expect(result.sleepScore, 0);
      expect(result.transitions, 0);
    });

    test('wake triggers on heart rate alone', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36', // asleep
        '2,75,36', // HR > 70 → wake
        '3,76,36', // stays awake
      ].join('\n'));
      expect(result.sleepSamples, 1);
      expect(result.wakefulSamples, 2);
      expect(result.transitions, 1);
    });

    test('wake triggers on temperature alone', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36', // asleep
        '2,60,33', // temp < 34 → wake
        '3,60,33', // stays awake
      ].join('\n'));
      expect(result.sleepSamples, 1);
      expect(result.wakefulSamples, 2);
      expect(result.transitions, 1);
    });

    test('heart rate hysteresis holds wakefulness between 65 and 70', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36', // asleep
        '2,75,36', // HR > 70 → wake
        '3,68,36', // HR back below 70 but above 65 → stays awake
        '4,64,36', // HR < 65 → back to sleep
      ].join('\n'));
      expect(result.sleepSamples, 2);
      expect(result.wakefulSamples, 2);
      expect(result.transitions, 2);
    });

    test('temperature hysteresis holds wakefulness between 34 and 35', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36', // asleep
        '2,60,33', // temp < 34 → wake
        '3,60,34.5', // temp back above 34 but below 35 → stays awake
        '4,60,36', // temp > 35 → back to sleep
      ].join('\n'));
      expect(result.sleepSamples, 2);
      expect(result.wakefulSamples, 2);
      expect(result.transitions, 2);
    });

    test('wakefulness ends only when both vitals recover', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36', // asleep
        '2,75,33', // both thresholds crossed → wake
        '3,64,33', // HR recovered but temp still low → stays awake
        '4,75,36', // temp recovered but HR high again → stays awake
        '5,64,36', // both recovered → back to sleep
      ].join('\n'));
      expect(result.sleepSamples, 2);
      expect(result.wakefulSamples, 3);
      expect(result.transitions, 2);
    });

    test('skips malformed lines and counts them as errors', () {
      final result = SleepAnalyzer.analyzeText([
        '1,60,36',
        'garbage',
        '',
        '2,80,33',
      ].join('\n'));
      expect(result.packetCount, 2);
      expect(result.parseErrors, 1);
      expect(result.wakefulSamples, 1);
      expect(result.sleepSamples, 1);
    });

    test('empty input yields zero score', () {
      final result = SleepAnalyzer.analyzeText('');
      expect(result.packetCount, 0);
      expect(result.sleepScore, 0);
      expect(result.wakefulnessPercent, 0);
      expect(result.sleepPercent, 0);
    });
  });
}
