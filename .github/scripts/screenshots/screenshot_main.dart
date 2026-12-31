// CI-only entrypoint copied into lib/ by the screenshot workflow.
// Reuse the app without enforcing its production orientation lock.
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tokobus/main.dart' as app;
import 'package:tokobus/services/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final info = await PackageInfo.fromPlatform();
  final introSaved = await prefs.setInt(
    'lastShownBuild',
    int.parse(info.buildNumber),
  );
  final themeSaved = await prefs.setInt('themeMode', ThemeModeOption.system.index);
  if (!introSaved || !themeSaved) {
    throw StateError('Could not initialize screenshot preferences');
  }
  runApp(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: const app.MyApp(),
    ),
  );
}
