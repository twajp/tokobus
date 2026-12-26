import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;

import 'services/theme.dart';
import 'services/code.dart';
import 'services/timetable_api.dart';
import 'services/show_dialog_on_special_date.dart';
import 'services/json_alert_handler.dart';
import 'services/theme_provider.dart';
import 'services/intro_screen_handler.dart';
import 'pages/portrait_layout.dart';
import 'pages/landscape_layout.dart';
import 'pages/settings_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    // 縦向き
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]).then((_) {
    runApp(ChangeNotifierProvider(create: (_) => ThemeProvider(), child: const MyApp()));
  });
}

class MyApp extends StatelessWidget {
  final http.Client? httpClient;
  const MyApp({super.key, this.httpClient});

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return MaterialApp(
      title: 'TokoBus',
      debugShowCheckedModeBanner: false,
      initialRoute: '/',
      routes: {
        '/': (BuildContext context) => MyHomePage(httpClient: httpClient),
        '/settings': (BuildContext context) => const SettingsPage(),
        // '/fulltable':
      },
      themeMode: themeProvider.themeMode,
      theme: lightTheme,
      darkTheme: darkTheme,
    );
  }
}

class MyHomePage extends StatefulWidget {
  final http.Client? httpClient;
  const MyHomePage({super.key, this.httpClient});

  @override
  MyHomePageState createState() => MyHomePageState();
}

class MyHomePageState extends State<MyHomePage> {
  Map<String, dynamic>? timetable;
  Timer? _timer;
  bool _loading = true;

  Future<void> _loadTimetable() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      timetable = null;
    });
    try {
      final dataset = await fetchTimetableData(client: widget.httpClient);
      if (!mounted) return;
      setState(() {
        timetable = code(dataset);
        _loading = false;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => timetable = code(dataset));
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_showMessages());
      });
    } catch (error) {
      debugPrint('Timetable load error: $error');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showMessages() async {
    try {
      await showIntroIfRequired(context);
      if (!mounted || timetable == null) return;
      await showDialogOnSpecialDate(context: context, timetable: timetable!);
      if (!mounted) return;
      await jsonAlertHandler(context: context, client: widget.httpClient);
    } catch (error) {
      debugPrint('Alert error: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadTimetable());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final current = timetable;
    if (current == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('時刻表を取得できませんでした。'),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _loadTimetable, child: const Text('再試行')),
            ],
          ),
        ),
      );
    }
    final Size size = MediaQuery.of(context).size;
    if (MediaQuery.of(context).orientation == Orientation.portrait) {
      return PortraitLayout(size: size, timetable: current);
    } else {
      return LandscapeLayout(size: size, timetable: current);
    }
  }
}
