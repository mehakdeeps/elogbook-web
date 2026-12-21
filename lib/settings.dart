import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'access.dart';
import 'aircraft.dart';
import 'airports_screen.dart';
import 'auth.dart';
import 'backup.dart';
import 'bg3d.dart';
import 'catir.dart';
import 'db.dart';
import 'extra.dart';
import 'learn.dart';
import 'weather.dart';
import 'profile.dart';
import 'setup.dart';
import 'logxl.dart';
import 'theme.dart';
import 'unitpilots.dart';
import 'util.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool remember = false, reminders = true, bg = true, learnPop = true;
  String? page; // null = the main list of big buttons

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() {
        remember = p.getBool('remember') ?? false;
        reminders = p.getBool('reminders') ?? true;
        bg = p.getBool('bg3d') ?? true;
        learnPop = p.getBool('learn_popup') ?? true;
      });
    });
  }

  Future<void> _pref(String k, bool v) async => (await SharedPreferences.getInstance()).setBool(k, v);

  Future<void> _theme(ThemeMode m) async {
    themeMode.value = m;
    (await SharedPreferences.getInstance()).setString('theme', m == ThemeMode.light ? 'light' : (m == ThemeMode.system ? 'system' : 'dark'));
  }

  Future<void> _exportAll(bool sim) async {
    await exportLogbookExcel(context, sim: sim);
  }

  Future<void> _backup() async {
    final u = Session.user.value;
    try {
      final f = await createBackupFile('elogbook_${u?.username ?? 'pilot'}_${ymd(DateTime.now())}');
      await shareFilesSafe([XFile(f)], text: 'e-logbook backup');
    } catch (e) {
      if (mounted) snack(context, 'Backup failed: $e');
    }
  }

  Future<void> _restore() async {
    final files = await pickDbFiles();
    if (files.isEmpty || !mounted) return;
    snack(context, 'Restoring...');
    final n = await mergeFiles(files);
    if (mounted) {
      snack(context, lastRestoreError != null ? 'Restore problem: $lastRestoreError ($n records added)' : 'Restored from ${files.length} file(s): $n records added. Nothing was overwritten.');
    }
  }

  Future<void> _changePassword() async {
    final u = Session.user.value;
    if (u == null) return;
    if (!await askPassword(context, 'Enter current password') || !mounted) return;
    final a = TextEditingController(), b = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('New password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: a, obscureText: true, decoration: dec('New password')),
          const SizedBox(height: 10),
          TextField(controller: b, obscureText: true, decoration: dec('Confirm')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, a.text.length >= 4 && a.text == b.text), child: const Text('Change')),
        ],
      ),
    );
    if (ok == true) {
      await Session.changePassword(u, a.text);
      if (mounted) snack(context, 'Password changed');
    } else if (mounted) {
      snack(context, 'Not changed (at least 4 characters, both entries must match)');
    }
  }

  Widget _group(String t, List<Widget> kids) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Caps(t), const SizedBox(height: 4), ...kids]),
      );

  Widget _tile(IconData i, String t, VoidCallback f, {String? sub}) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(i),
        title: Text(t),
        subtitle: sub == null ? null : Text(sub),
        trailing: const Icon(Icons.chevron_right),
        onTap: f,
      );

  void _go(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final u = Session.user.value;
    return PopScope(
      canPop: page == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => page = null);
      },
      child: HudPage(
      appBar: AppBar(
        title: const Text('SETTINGS'),
        leading: page == null ? null : IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => page = null)),
      ),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 110), children: [
          if (page == null)
            TileGrid(children: [
              GameTile(icon: Icons.apps, title: 'My tools', colors: Tiles.sky, onTap: () => setState(() => page = 'tools')),
              GameTile(icon: Icons.person, title: 'Account', colors: Tiles.grape, onTap: () => setState(() => page = 'account')),
              GameTile(icon: Icons.palette, title: 'Look and alerts', colors: Tiles.sunset, onTap: () => setState(() => page = 'look')),
              GameTile(icon: Icons.cloud_upload, title: 'Data and backup', colors: Tiles.mint, onTap: () => setState(() => page = 'data')),
              GameTile(icon: Icons.lock_open, title: 'Unlock', colors: Tiles.lava, onTap: () => setState(() => page = 'access')),
              GameTile(icon: Icons.help, title: 'Help', colors: Tiles.night, onTap: () => setState(() => page = 'help')),
            ]),
          if (page == 'tools') const SectionTitle('Pilot', color: C.cyan),
          if (page == 'tools') TileGrid(children: [
            GameTile(icon: Icons.badge_outlined, title: 'Pilot profile', sub: 'Name, rank, medical', colors: Tiles.sky, compact: true, onTap: () => _go(const ProfileScreen())),
            GameTile(icon: Icons.flight, title: 'Aircraft', sub: 'Tail numbers and photos', colors: Tiles.mint, compact: true, onTap: () => _go(const AircraftScreen())),
            GameTile(icon: Icons.flight_land, title: 'Airports', sub: 'Take-offs and landings', colors: Tiles.lime, compact: true, onTap: () => _go(const AirportsScreen())),
            GameTile(icon: Icons.playlist_add_check, title: 'Initial setup', sub: 'Previous hours, currency', colors: Tiles.sunset, compact: true, onTap: () => _go(const SetupHub())),
            GameTile(icon: Icons.rule, title: 'CAT IR', sub: 'Hours needed per category', colors: Tiles.night, compact: true, onTap: () => _go(const CatIrScreen())),
            GameTile(icon: Icons.tune, title: 'Extra hours', sub: 'NVG and other columns', colors: Tiles.berry, compact: true, onTap: () => _go(const ExtraColsScreen())),
            GameTile(icon: Icons.cloud, title: 'Weather', sub: 'METAR, TAF, runways, satellite, radar', colors: Tiles.sky, compact: true, onTap: () => _go(const WeatherScreen())),
            GameTile(icon: Icons.lightbulb, title: "Let's learn", sub: 'Today and the previous 5 days', colors: Tiles.grape, compact: true, onTap: () => _go(const LearnScreen())),
          ]),
          if (page == 'tools') const SectionTitle('Unit', color: C.violet),
          if (page == 'tools') TileGrid(children: [
            GameTile(icon: Icons.qr_code_2, title: 'Share my status', sub: 'Show a code with your status', colors: Tiles.grape, compact: true, onTap: () => _go(const ShareStatusScreen())),
            GameTile(icon: Icons.groups_outlined, title: 'Unit pilots', sub: 'Scan and track who is current', colors: Tiles.lava, compact: true, onTap: () => _go(const UnitPilotsScreen())),
          ]),
          if (page == 'account') _group('Account', [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text('Logged in as ${u?.name.isEmpty ?? true ? u?.username : u?.name}'),
              subtitle: Text('@${u?.username ?? ''}'),
            ),
            _tile(Icons.swap_horiz, 'Log out / switch pilot', () async {
              await Session.logout();
              if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            }, sub: 'Your logbook stays on this phone; log in again with your password'),
            _tile(Icons.password, 'Change password', _changePassword),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Remember this device'),
              subtitle: const Text('Open straight into your logbook. Deleting still asks for the password.'),
              value: remember,
              onChanged: (v) {
                setState(() => remember = v);
                _pref('remember', v);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_forever_outlined, color: C.red),
              title: const Text('Delete account and all data'),
              subtitle: const Text('Permanently removes your login, logbook, photos and settings from this device. Save a backup first if you may need it.'),
              onTap: () async {
                if (u == null) return;
                if (await confirmDelete(context, 'the account ${u.username} and ALL its logbook data, photos and settings') && mounted) {
                  await Session.remove(u);
                  if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }
              },
            ),
          ]),
          if (page == 'look') _group('Appearance', [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: themeMode,
                builder: (_, m, __) => SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                  ],
                  selected: {m},
                  onSelectionChanged: (s) => _theme(s.first),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: showHolo,
              builder: (_, on, __) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hologram background'),
                subtitle: const Text('Turn off for a plain background and longer battery'),
                value: on,
                onChanged: (v) {
                  showHolo.value = v;
                  BgClock.i.setEnabled(v);
                  _pref('holo_show', v);
                },
              ),
            ),
          ]),
          if (page == 'look') _group('Notifications', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text("Daily \"Let's learn\" pop-up"),
              subtitle: const Text('One aviation lesson a day, downloaded a day in advance (needs internet)'),
              value: learnPop,
              onChanged: (v) {
                setState(() => learnPop = v);
                _pref('learn_popup', v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reminders on Home'),
              subtitle: const Text('Currency expiry, annual medical and AEB exam'),
              value: reminders,
              onChanged: (v) {
                setState(() => reminders = v);
                _pref('reminders', v);
              },
            ),
          ]),
          if (page == 'access') _group('Access', [
            ValueListenableBuilder<AccessState>(
              valueListenable: Access.i.state,
              builder: (ctx, st, _) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(st == AccessState.unlocked ? Icons.verified : Icons.lock_clock_outlined),
                title: Text(st == AccessState.unlocked ? 'Unlocked - thank you' : 'Free trial'),
                subtitle: Text(st == AccessState.unlocked ? 'Full access, one-time purchase' : 'Tap to unlock with a one-time purchase'),
                trailing: st == AccessState.unlocked ? null : const Icon(Icons.chevron_right),
                onTap: st == AccessState.unlocked ? null : () => _go(const UnlockScreen()),
              ),
            ),
          ]),
          if (page == 'data') _group('Data and backup', [
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.calendar_month_outlined), title: const Text('Generate monthly summary (flying)'), subtitle: const Text('Pick a month, get its logbook page in Excel'), onTap: () => generateMonthlySummary(context, sim: false)),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.calendar_month_outlined), title: const Text('Generate monthly summary (simulator)'), onTap: () => generateMonthlySummary(context, sim: true)),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.menu_book_outlined), title: const Text('Export flight logbook (Excel)'), subtitle: const Text('One logbook page per month'), trailing: IconButton(tooltip: 'Preview in the app', icon: const Icon(Icons.visibility_outlined), onPressed: () => exportLogbookExcel(context, sim: false, preview: true)), onTap: () => _exportAll(false)),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.view_in_ar_outlined), title: const Text('Export simulator logbook (Excel)'), subtitle: const Text('One logbook page per month'), trailing: IconButton(tooltip: 'Preview in the app', icon: const Icon(Icons.visibility_outlined), onPressed: () => exportLogbookExcel(context, sim: true, preview: true)), onTap: () => _exportAll(true)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Back up data and photos'),
              subtitle: const Text('One file with your logbook, pilot photo and aircraft photos, via the share sheet'),
              onTap: _backup,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restore),
              title: const Text('Restore from backup file(s)'),
              subtitle: const Text('Choose backup files (.elbk or older .db); data and missing photos are added, never overwritten'),
              onTap: _restore,
            ),
          ]),
          if (page == 'help') _group('Help', [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.school_outlined),
              title: const Text('Show tutorials again'),
              onTap: () async {
                final p = await SharedPreferences.getInstance();
                for (final k in tutorials.keys) {
                  await p.remove('tut_$k');
                }
                if (mounted) snack(context, 'Tutorials will show again when you open each section');
              },
            ),
          ]),
          const _Credit(),
        ]),
      ]),
    ),
    );
  }
}

/// Credit block at the very bottom of Settings (only seen after scrolling down).
class _Credit extends StatelessWidget {
  const _Credit();
  @override
  Widget build(BuildContext context) {
    final pr = Theme.of(context).colorScheme.primary;
    Widget line() => Expanded(child: Container(height: 1, decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, pr.withValues(alpha: .6), Colors.transparent]))));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 28, 8, 8),
      child: Column(children: [
        Row(children: [line(), const SizedBox(width: 10), Icon(Icons.flight, size: 18, color: pr), const SizedBox(width: 10), line()]),
        const SizedBox(height: 14),
        Text('DEVELOPED BY', style: TextStyle(fontSize: 11, letterSpacing: 5, fontWeight: FontWeight.w600, color: pr.withValues(alpha: .85))),
        const SizedBox(height: 6),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(colors: [C.cyan, Colors.white, C.violet]).createShader(r),
          child: const Text('Mehakdeep Singh', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w300, letterSpacing: 2.5, color: Colors.white)),
        ),
        const SizedBox(height: 14),
        const Text('Report bugs: 7340944427', style: TextStyle(fontSize: 12.5, letterSpacing: .8)),
      ]),
    );
  }
}
