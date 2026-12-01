import 'package:flutter/material.dart';

import 'commands_screen.dart';
import 'device_screen.dart';
import 'sleep_analysis_screen.dart';
import 'stream_screen.dart';

/// Root screen: bottom navigation between the pairing screen,
/// the command sender, the data stream viewer and the sleep analysis screen.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _tabs = [
    ('Device', Icons.bluetooth_searching),
    ('Commands', Icons.send_outlined),
    ('Data stream', Icons.waves),
    ('Sleep analysis', Icons.analytics_outlined),
  ];

  final _screens = const [DeviceScreen(), CommandsScreen(), StreamScreen(), SleepAnalysisScreen()];

  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final (label, icon) in _tabs) NavigationDestination(icon: Icon(icon), label: label),
        ],
      ),
    );
  }
}
