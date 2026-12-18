import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'access.dart';
import 'auth.dart';
import 'bg3d.dart';
import 'logo.dart';
import 'platform/fsx.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await fsInit(); // web: selects the browser database and loads saved photos
  final prefs = await SharedPreferences.getInstance();
  themeMode.value = {'system': ThemeMode.system, 'dark': ThemeMode.dark}[prefs.getString('theme')] ?? ThemeMode.light;
  showHolo.value = prefs.getBool('holo_show') ?? true;
  BgClock.i.enabled = showHolo.value;
  runApp(const FlightLogApp());
}

class FlightLogApp extends StatefulWidget {
  const FlightLogApp({super.key});
  @override
  State<FlightLogApp> createState() => _FlightLogAppState();
}

class _FlightLogAppState extends State<FlightLogApp> with SingleTickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    BgClock.i.start(this);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (_, m, __) => MaterialApp(
          title: 'e-logbook',
          debugShowCheckedModeBanner: false,
          themeMode: m,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: const Boot(),
        ),
      );
}

class Boot extends StatefulWidget {
  const Boot({super.key});
  @override
  State<Boot> createState() => _BootState();
}

class _BootState extends State<Boot> {
  late final Future<void> ready = Session.tryAuto();
  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: ready,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.done) {
            return const AuthGate(child: AccessGate(child: Shell()));
          }
          return const HudPage(
            body: SafeArea(
              child: Column(children: [
                Expanded(
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AppLogo(height: 120),
                      SizedBox(height: 14),
                      Text('E-LOGBOOK', style: TextStyle(fontSize: 22, letterSpacing: 7)),
                      SizedBox(height: 24),
                      SizedBox(width: 160, child: LinearProgressIndicator()),
                    ]),
                  ),
                ),
                CreditFooter(),
              ]),
            ),
          );
        },
      );
}
