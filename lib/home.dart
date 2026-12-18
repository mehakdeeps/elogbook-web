import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'aircraft.dart';
import 'airports_screen.dart';
import 'catir.dart';
import 'extra.dart';
import 'fatigue.dart';
import 'learn.dart';
import 'weather.dart';
import 'db.dart';
import 'logo.dart';
import 'profile.dart';
import 'settings.dart';
import 'sortie_form.dart';
import 'stats.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'platform/fsx.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<int> onGo;
  const HomeScreen({super.key, required this.onGo});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Stats st = Stats.of([]);
  List<Currency> cur = [];
  Map<String, CurrencyState> cs = {};
  Map<String, Object?> prof = {};
  bool reminders = true;
  Map<String, String> level = {};
  int drafts = 0;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, 'home'));
  }

  Future<void> _load() async {
    final all = await Db.i.sorties();
    final c = await Db.i.currencies();
    final credits = await Db.i.allCredits();
    final pr = await Db.i.profile();
    final lv = await Db.i.clearances();
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      st = Stats.of(all);
      cur = c.where((x) => !hiddenLevel(lv[x.id])).toList();
      cs = {for (final x in c) x.id: evalCurrency(x, credits[x.id] ?? [])};
      prof = pr;
      level = lv;
      drafts = all.where((x) => x.draft).length;
      reminders = prefs.getBool('reminders') ?? true;
    });
  }

  Future<void> _open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _load();
  }

  static const _rankNames = ['Rookie', 'Cadet', 'Aviator', 'Skilled', 'Veteran', 'Ace', 'Legend'];
  static const _rankHours = [0, 25, 100, 250, 500, 1000, 2000];

  @override
  Widget build(BuildContext context) {
    final alerts = cur.where((c) => ['Expiring Soon', 'Expired'].contains(cs[c.id]?.status)).toList();
    final photo = prof['photo'] as String?;
    final name = (prof['name'] as String?) ?? '';
    final List<DateAlert> pAlerts = reminders ? profileAlerts(prof) : <DateAlert>[];
    final hours = st.actual / 60.0;
    var lv = 0;
    for (var i = 0; i < _rankHours.length; i++) {
      if (hours >= _rankHours[i]) lv = i;
    }
    final nextH = lv + 1 < _rankHours.length ? _rankHours[lv + 1] : null;
    final xp = nextH == null ? 1.0 : (hours - _rankHours[lv]) / (nextH - _rankHours[lv]);

    return HudPage(
      appBar: AppBar(
        title: const Row(children: [AppLogo(height: 30), SizedBox(width: 10), Text('E-LOGBOOK')]),
        actions: [IconButton(icon: const Icon(Icons.settings_outlined), onPressed: () => _open(const SettingsScreen()))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: [
          // ---- pilot card with level and progress
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1FB6FF), Color(0xFF6C63FF), Color(0xFFB07CFF)]),
                boxShadow: [BoxShadow(color: C.indigo.withValues(alpha: .4), blurRadius: 18, offset: const Offset(0, 6))],
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(28),
                child: InkWell(
                  borderRadius: BorderRadius.circular(28),
                  onTap: () => _open(const ProfileScreen()),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: CircleAvatar(
                              radius: 28,
                              backgroundImage: fsImage(photo),
                              child: photo == null ? const Icon(Icons.person_outline) : null),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name.isEmpty ? 'Set up your pilot profile' : name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
                            Text(
                                ((prof['rank'] as String?) ?? '').isEmpty
                                    ? 'Tap to add name, rank and photo'
                                    : '${prof['rank']}${((prof['cat_ir'] as String?) ?? '').isEmpty ? '' : '   |   CAT IR ${prof['cat_ir']}'}',
                                style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: .9))),
                          ]),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(14)),
                          child: Column(children: [
                            const Text('LEVEL', style: TextStyle(fontSize: 9, letterSpacing: 1.5, color: Colors.white70, fontWeight: FontWeight.w800)),
                            Text('${lv + 1}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      Row(children: [
                        Text(_rankNames[lv].toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white)),
                        const Spacer(),
                        Text(nextH == null ? 'Top level reached' : '${hours.toStringAsFixed(0)} / $nextH h to ${_rankNames[lv + 1]}', style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: .9))),
                      ]),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(value: xp.clamp(0.0, 1.0).toDouble(), minHeight: 10, color: C.lime, backgroundColor: Colors.white.withValues(alpha: .25)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),

          // ---- the one big action
          CandyButton(
            label: 'NEW SORTIE',
            icon: Icons.add_circle,
            colors: const [Color(0xFFFFB020), Color(0xFFFF6B3D)],
            onTap: () => _open(const SortieForm(sim: false)),
          ),

          // ---- one bar for everything that needs attention
          if (pAlerts.isNotEmpty || drafts > 0 || (reminders && alerts.isNotEmpty))
            Panel(
              accent: C.amber,
              onTap: () => _headsUp(alerts, pAlerts),
              child: Row(children: [
                const Icon(Icons.notifications_active, color: C.amber, size: 30),
                const SizedBox(width: 12),
                Expanded(child: Text('${(reminders ? alerts.length + pAlerts.length : 0) + (drafts > 0 ? 1 : 0)} thing(s) need you', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
                const Icon(Icons.chevron_right),
              ]),
            ),

          TileGrid(children: [
            GameTile(icon: Icons.flight, title: 'Flying hours', value: fmtHm(st.actual), colors: Tiles.sky, onTap: () => _open(const AircraftScreen())),
            GameTile(icon: Icons.flight_takeoff, title: 'Simulator', value: fmtHm(st.sim), colors: Tiles.grape, onTap: () => widget.onGo(3)),
          ]),
          TileGrid(columns: 1, children: [
            GameTile(
              icon: alerts.isEmpty ? Icons.verified : Icons.warning_amber_rounded,
              title: alerts.isEmpty ? 'Currency: all good' : 'Currency: ${alerts.length} due',
              colors: alerts.isEmpty ? Tiles.lime : Tiles.lava,
              compact: true,
              onTap: () => widget.onGo(4),
            ),
          ]),

          // ---- everything else, big and simple
          TileGrid(columns: 3, children: [
            GameTile(icon: Icons.cloud, title: 'Weather', colors: Tiles.sky, compact: true, onTap: () => _open(const WeatherScreen())),
            GameTile(icon: Icons.lightbulb, title: 'Learn', colors: Tiles.grape, compact: true, onTap: () => _open(const LearnScreen())),
            GameTile(icon: Icons.emoji_events, title: 'Awards', colors: Tiles.sunset, compact: true, onTap: () => _open(const StatsScreen())),
            GameTile(icon: Icons.bedtime, title: 'Fatigue', colors: Tiles.lava, compact: true, onTap: () => _open(const FatigueScreen())),
            GameTile(icon: Icons.location_on, title: 'Airports', colors: Tiles.mint, compact: true, onTap: () => _open(const AirportsScreen())),
            GameTile(icon: Icons.apps, title: 'More', colors: Tiles.night, compact: true, onTap: () => _open(const _MoreScreen())),
          ]),
        ]),
      ),
    );
  }

  void _headsUp(List<Currency> alerts, List<DateAlert> pAlerts) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (d) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), children: [
          if (drafts > 0)
            ListTile(
              leading: const Icon(Icons.edit_note, color: C.violet, size: 30),
              title: Text('$drafts unfinished sortie${drafts == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w800)),
              onTap: () {
                Navigator.pop(d);
                widget.onGo(1);
              },
            ),
          for (final a in pAlerts)
            ListTile(
              leading: Icon(Icons.health_and_safety, size: 30, color: a.days < 0 ? C.red : C.amber),
              title: Text(a.label, style: const TextStyle(fontWeight: FontWeight.w800)),
              trailing: Text(a.days < 0 ? 'expired' : 'in ${a.days} d', style: TextStyle(fontWeight: FontWeight.w900, color: a.days < 0 ? C.red : C.amber)),
            ),
          if (reminders)
            for (final c in alerts)
              ListTile(
                leading: Icon(Icons.verified, size: 30, color: StatusChip.colorOf(cs[c.id]!.status)),
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                trailing: Text(cs[c.id]!.status == 'Expired' ? 'expired' : 'in ${cs[c.id]!.daysLeft} d', style: TextStyle(fontWeight: FontWeight.w900, color: StatusChip.colorOf(cs[c.id]!.status))),
                onTap: () {
                  Navigator.pop(d);
                  widget.onGo(4);
                },
              ),
        ]),
      ),
    );
  }
}

/// Everything that is not used every day.
class _MoreScreen extends StatelessWidget {
  const _MoreScreen();

  void _go(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('MORE')),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          TileGrid(children: [
            GameTile(icon: Icons.person, title: 'Pilot profile', colors: Tiles.sky, onTap: () => _go(context, const ProfileScreen())),
            GameTile(icon: Icons.flight, title: 'Aircraft', colors: Tiles.mint, onTap: () => _go(context, const AircraftScreen())),
            GameTile(icon: Icons.rule, title: 'CAT IR', colors: Tiles.night, onTap: () => _go(context, const CatIrScreen())),
            GameTile(icon: Icons.tune, title: 'Extra hours', colors: Tiles.berry, onTap: () => _go(context, const ExtraColsScreen())),
            GameTile(icon: Icons.settings, title: 'Settings', colors: Tiles.sunset, onTap: () => _go(context, const SettingsScreen())),
          ]),
        ]),
      );
}
