import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../ble/sleep_analyzer.dart';

/// Screen where the user can pick a file saved by the BLE data streaming
/// feature and have it analyzed for sleep quality.
///
/// Stream files live in the app's documents directory
/// (`stream_YYYYMMDD_HHMMSS.txt`, written by [StreamRecorder]) and contain one
/// `packetnumber,heartrate,temperature` sample per line. The analyzer scores
/// how much of the recording was spent asleep vs awake using heart-rate and
/// temperature thresholds with hysteresis.
class SleepAnalysisScreen extends StatefulWidget {
  const SleepAnalysisScreen({super.key});

  @override
  State<SleepAnalysisScreen> createState() => _SleepAnalysisScreenState();
}

class _SleepAnalysisScreenState extends State<SleepAnalysisScreen> {
  bool _loadingFiles = true;
  List<File> _streamFiles = [];
  SleepAnalysis? _result;
  bool _analyzing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSavedFiles();
  }

  Future<void> _loadSavedFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      List<File> streamFiles = [];
      if (await dir.exists()) {
        streamFiles = dir
            .listSync()
            .whereType<File>()
            .where((f) => RegExp(r'^stream_\d{8}_\d{6}\.txt$').hasMatch(f.uri.pathSegments.last))
            .toList()
          ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      }
      if (!mounted) return;
      setState(() {
        _streamFiles = streamFiles;
        _loadingFiles = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFiles = false;
        _error = 'Could not read saved stream files: $e';
      });
    }
  }

  Future<void> _analyze(File file) async {
    setState(() {
      _analyzing = true;
      _error = null;
      _result = null;
    });
    try {
      final result = await SleepAnalyzer.analyzeFile(file);
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) setState(() => _error = 'Analysis failed: $e');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sleep analysis')),
      body: _loadingFiles
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pick a saved BLE stream file to analyze. '
                    'Each line is `packetnumber,heartrate,temperature`.',
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  if (_analyzing) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                  ],
                  Expanded(
                    child: _streamFiles.isEmpty
                        ? const Center(
                            child: Text('No saved stream files found — record one on the Data stream tab first.'))
                        : ListView.builder(
                            itemCount: _streamFiles.length,
                            itemBuilder: (context, index) {
                              final file = _streamFiles[index];
                              return ListTile(
                                enabled: !_analyzing,
                                leading: const Icon(Icons.insert_drive_file, size: 28),
                                title: Text(
                                  file.uri.pathSegments.last,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  'Modified ${_formatDate(file.lastModifiedSync())}',
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _analyze(file),
                              );
                            },
                          ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Colors.red)),
                    ),
                  ],
                  if (_result != null) ...[
                    const SizedBox(height: 16),
                    _buildResultCard(_result!),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildResultCard(SleepAnalysis r) {
    final isGood = r.sleepScore >= 75;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.landscape, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.source,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${r.packetCount} samples • ${r.transitions} sleep-wake transitions'
                            '${r.parseErrors > 0 ? ' • ${r.parseErrors} unparseable lines' : ''}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (isGood ? Colors.green : Colors.orange).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: isGood ? Colors.green : Colors.orange),
                  ),
                  child: Text(
                    'Sleep score: ${r.sleepScore}/100',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: isGood ? Colors.green.shade800 : Colors.orange.shade800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildStatTile(
                    'Asleep (N2 or N3)',
                    '${r.sleepPercent.toStringAsFixed(1)}%',
                    Icons.bedtime_outlined,
                    Colors.indigo,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildStatTile(
                    'Wakefulness',
                    '${r.wakefulnessPercent.toStringAsFixed(1)}%',
                    Icons.wb_sunny_outlined,
                    Colors.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'How it works: a sample counts as wakefulness when heart rate is '
              'above $kWakeHeartRateThreshold bpm or temperature below $kWakeTemperatureThreshold °C. Once awake, the user '
              'stays awake until heart rate drops below ${kWakeHeartRateThreshold-kHeartRateHysteresis} bpm and temperature '
              'rises above ${kWakeHeartRateThreshold+kTemperatureHysteresis} °C ($kHeartRateHysteresis bpm / $kTemperatureHysteresis °C hysteresis). The sleep score is '
              'the share of time spent asleep.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatTile(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
}
