import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'platform/fsx.dart';
import 'platform/net.dart';

/// "Let's learn": one short lesson a day (aviation history, future of aviation, great aviators,
/// DGCA-syllabus topics, fun facts). The text and picture come from Wikipedia over the internet.
/// Tomorrow's lesson is downloaded a day in advance, every time the app is opened.
/// Only a public article name is sent; nothing about the pilot leaves the phone.

class LearnCat {
  final String label;
  final IconData icon;
  final List<Color> colors;
  const LearnCat(this.label, this.icon, this.colors);
}

const Map<String, LearnCat> kLearnCats = {
  'dgca': LearnCat('DGCA syllabus', Icons.school, [Color(0xFF1FB6FF), Color(0xFF283593)]),
  'history': LearnCat('Aviation history', Icons.history_edu, [Color(0xFFFFB020), Color(0xFFB23A1E)]),
  'future': LearnCat('Future of aviation', Icons.rocket_launch, [Color(0xFFB07CFF), Color(0xFF4527A0)]),
  'aviator': LearnCat('Great aviators', Icons.workspace_premium, [Color(0xFF19C3B1), Color(0xFF1B5E20)]),
  'fun': LearnCat('Fun fact', Icons.lightbulb, [Color(0xFFFF5CA8), Color(0xFF8E1A4D)]),
};

// Wikipedia article names. If one is missing or too short the next one is used, so a wrong name never breaks the lesson.
const Map<String, List<String>> _topics = {
  'dgca': [
    "Bernoulli's_principle", 'Pitot_tube', 'Stall_(fluid_dynamics)', 'Density_altitude', 'Instrument_landing_system', 'VHF_omnidirectional_range',
    'Altimeter', 'International_Standard_Atmosphere', 'METAR', 'Terminal_aerodrome_forecast', 'Mach_number', 'Crew_resource_management', 'Wind_shear',
    'Carburetor_icing', 'Flight_control_surfaces', 'Aileron', 'Flap_(aeronautics)', 'Transponder_(aviation)', 'Dead_reckoning', 'Magnetic_declination',
    'Hypoxia_(medical)', 'Airspeed', 'Angle_of_attack', 'Lift-induced_drag', 'Adverse_yaw', 'Coffin_corner_(aerodynamics)', 'Jet_stream', 'Cumulonimbus_cloud',
    'Holding_(aviation)', 'NOTAM', 'NATO_phonetic_alphabet', 'Squawk_code', 'Convention_on_International_Civil_Aviation', 'ICAO', 'Altitude_(aviation)',
    'Flight_level', 'Great-circle_distance', 'Vortex_generator', 'Spin_(aeronautics)', 'Ground_effect_(aerodynamics)', 'Slipstream', 'Mountain_wave',
    'Temperature_inversion', 'Atmospheric_icing', 'Wake_turbulence', 'Autopilot', 'Glass_cockpit', 'Traffic_collision_avoidance_system', 'Ground-proximity_warning_system',
  ],
  'history': [
    'Wright_brothers', 'Wright_Flyer', 'Charles_Lindbergh', 'Spirit_of_St._Louis', 'Louis_Blériot', 'Concorde', 'De_Havilland_Comet', 'Boeing_707',
    'Supermarine_Spitfire', 'Berlin_Airlift', 'Tuskegee_Airmen', 'Hindenburg_disaster', 'Zeppelin', 'Montgolfier_brothers', 'Otto_Lilienthal', 'Alberto_Santos-Dumont',
    'Pan_American_World_Airways', 'Air_India', 'Tata_Airlines', 'Imperial_Airways', 'Douglas_DC-3', 'Junkers_Ju_52', 'First_transatlantic_flight', 'Women_Airforce_Service_Pilots',
    'Royal_Air_Force', 'Indian_Air_Force', 'Red_Baron', 'Lockheed_SR-71_Blackbird', 'Bell_X-1', 'Boeing_747', 'Sikorsky_VS-300', 'Airmail',
  ],
  'future': [
    'Electric_aircraft', 'Sustainable_aviation_fuel', 'Hydrogen-powered_aircraft', 'Urban_air_mobility', 'VTOL', 'Supersonic_transport', 'Hypersonic_flight',
    'Next_Generation_Air_Transportation_System', 'Airbus_ZEROe', 'Solar_Impulse', 'Blended_wing_body', 'Unmanned_aerial_vehicle', 'Air_taxi', 'Contrail',
    'Single-pilot_operation', 'Air_traffic_control', 'Spaceplane', 'Virgin_Galactic', 'Boom_Overture', 'Electric_vertical_take-off_and_landing',
  ],
  'aviator': [
    'Amelia_Earhart', 'Chuck_Yeager', 'Sarla_Thakral', 'Bessie_Coleman', 'Harriet_Quimby', 'Beryl_Markham', 'Jean_Batten', 'Neil_Armstrong',
    'Chesley_Sullenberger', 'Antoine_de_Saint-Exupéry', 'J._R._D._Tata', 'Prem_Mathur', 'Valentina_Tereshkova', 'Yuri_Gagarin', 'Jacqueline_Cochran',
    'Rakesh_Sharma', 'Hanna_Reitsch', 'Charles_Kingsford_Smith', 'Wiley_Post', 'Howard_Hughes', 'Kalpana_Chawla', 'Sunita_Williams', 'Anne_Morrow_Lindbergh',
  ],
  'fun': [
    'Flight_recorder', 'Sonic_boom', 'Bird_strike', 'Gimli_Glider', 'US_Airways_Flight_1549', 'Airbus_A380', 'Antonov_An-225_Mriya', 'Heathrow_Airport',
    'Hartsfield–Jackson_Atlanta_International_Airport', 'Voyager_(aircraft)', 'Mayday', 'Cockpit', 'Hot_air_balloon', 'Paper_plane', 'Airship', 'Autogyro',
    'Tibet_Qamdo_Bamda_Airport', 'Lukla_Airport', 'Kai_Tak_Airport', 'Wind_tunnel', 'Aerobatics', 'Air_show', 'Frequent-flyer_program', 'Airport_code',
  ],
};

// one cycle of six days: DGCA, history, DGCA, future, aviators, fun
const _slots = ['dgca', 'history', 'dgca', 'future', 'aviator', 'fun'];

class Lesson {
  final String date, cat, page, title, desc, text, url;
  final String? imgPath;
  Lesson(this.date, this.cat, this.page, this.title, this.desc, this.text, this.url, this.imgPath);

  Map<String, Object?> toJson() => {'date': date, 'cat': cat, 'page': page, 'title': title, 'desc': desc, 'text': text, 'url': url, 'img': imgPath};
  static Lesson fromJson(Map<String, dynamic> j) => Lesson(j['date'] as String, j['cat'] as String, (j['page'] as String?) ?? '', j['title'] as String, (j['desc'] as String?) ?? '',
      j['text'] as String, (j['url'] as String?) ?? '', j['img'] as String?);
  LearnCat get category => kLearnCats[cat] ?? kLearnCats['fun']!;
  bool get hasImage => fsExistsSync(imgPath);
}

class Learn {
  static String _key(DateTime d) => 'learn:${ymd(d)}';
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static Future<String?> _get(String url, {bool bytes = false, List<int>? out}) async {
    final r = await netGet(url,
        headers: {'User-Agent': 'e-logbook/9.8 (pilot logbook app; learning feature)', 'Accept': bytes ? 'image/*' : 'application/json'},
        timeout: const Duration(seconds: 15));
    if (r == null || r.status != 200) return null;
    if (bytes) {
      out!.addAll(r.bytes);
      return 'ok';
    }
    return r.text;
  }

  static String _trim(String s) {
    s = s.trim();
    if (s.length <= 720) return s;
    final cut = s.substring(0, 720);
    final i = cut.lastIndexOf(RegExp(r'[.!?] '));
    return i > 200 ? cut.substring(0, i + 1) : '$cut...';
  }

  /// Which article belongs to [day]: the topic order is fixed, so tomorrow can be fetched today.
  static List<String> _candidates(DateTime day) {
    final n = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(2024, 1, 1)).inDays;
    final cycle = n ~/ _slots.length, slot = n % _slots.length;
    final cat = _slots[slot];
    final perCycle = _slots.where((c) => c == cat).length;
    final occ = _slots.sublist(0, slot).where((c) => c == cat).length;
    final list = _topics[cat]!;
    final start = (cycle * perCycle + occ) % list.length;
    return [cat, for (var t = 0; t < 6; t++) list[(start + t) % list.length]];
  }

  static Future<Lesson?> _download(DateTime day) async {
    final cand = _candidates(day);
    final cat = cand.first;
    for (final page in cand.skip(1)) {
      final body = await _get('https://en.wikipedia.org/api/rest_v1/page/summary/${Uri.encodeComponent(page)}');
      if (body == null) continue;
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        final text = _trim((j['extract'] as String?) ?? '');
        if (j['type'] == 'disambiguation' || text.length < 80) continue;
        final url = (((j['content_urls'] as Map?)?['mobile'] as Map?)?['page'] as String?) ?? 'https://en.wikipedia.org/wiki/$page';
        String? img;
        final thumb = ((j['thumbnail'] as Map?)?['source'] as String?);
        if (thumb != null) {
          final bytes = <int>[];
          if (await _get(thumb, bytes: true, out: bytes) != null && bytes.length > 500) {
            final dir = await fsDocsDir();
            final fp = '$dir/learn_${ymd(day)}.img';
            await fsWrite(fp, bytes);
            img = fp;
          }
        }
        return Lesson(ymd(day), cat, page, (j['title'] as String?) ?? page.replaceAll('_', ' '), (j['description'] as String?) ?? '', text, url, img);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static Future<Lesson?> cached(DateTime day) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(day));
    if (raw == null) return null;
    try {
      return Lesson.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// The lesson of [day]: from the phone if already downloaded, otherwise downloaded now.
  static Future<Lesson?> ensure(DateTime day) async {
    final have = await cached(day);
    if (have != null) return have;
    final l = await _download(day);
    if (l != null) await (await SharedPreferences.getInstance()).setString(_key(day), jsonEncode(l.toJson()));
    return l;
  }

  /// Makes sure today's AND tomorrow's lesson are on the phone, and removes lessons older than 14 days.
  static Future<void> prefetch() async {
    final now = _day(DateTime.now());
    await ensure(now);
    await ensure(now.add(const Duration(days: 1)));
    final p = await SharedPreferences.getInstance();
    final oldest = _key(now.subtract(const Duration(days: 14)));
    for (final k in p.getKeys().where((k) => k.startsWith('learn:') && k.compareTo(oldest) < 0).toList()) {
      final l = await cached(DateTime.tryParse(k.substring(6)) ?? now);
      if (l?.imgPath != null) {
        try {
          await fsDelete(l!.imgPath!);
        } catch (_) {}
      }
      await p.remove(k);
    }
  }

  /// Lessons already on the phone, newest first (up to tomorrow's).
  static Future<List<Lesson>> recent() async {
    final now = _day(DateTime.now());
    final out = <Lesson>[];
    for (var i = -1; i < 14; i++) {
      final l = await cached(now.subtract(Duration(days: i)));
      if (l != null) out.add(l);
    }
    return out;
  }

  static Future<int> streak() async {
    final p = await SharedPreferences.getInstance();
    final last = p.getString('learn_last');
    final now = _day(DateTime.now());
    if (last == ymd(now) || last == ymd(now.subtract(const Duration(days: 1)))) return p.getInt('learn_streak') ?? 0;
    return 0;
  }

  static Future<void> markRead() async {
    final p = await SharedPreferences.getInstance();
    final now = _day(DateTime.now());
    final last = p.getString('learn_last');
    if (last == ymd(now)) return;
    final s = last == ymd(now.subtract(const Duration(days: 1))) ? (p.getInt('learn_streak') ?? 0) + 1 : 1;
    await p.setInt('learn_streak', s);
    await p.setString('learn_last', ymd(now));
    await p.setInt('learn_total', (p.getInt('learn_total') ?? 0) + 1);
  }

  /// Shows today's lesson once a day when the app is opened, and downloads tomorrow's in the background.
  static Future<void> maybeShow(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    final today = ymd(DateTime.now());
    final wants = (p.getBool('learn_popup') ?? true) && p.getString('learn_shown') != today;
    Lesson? l;
    if (wants) l = await ensure(DateTime.now()).timeout(const Duration(seconds: 25), onTimeout: () => null);
    unawaited(prefetch());
    if (!wants || l == null || !context.mounted) return;
    await p.setString('learn_shown', today);
    await showLessonDialog(context, l);
  }
}

Future<void> showLessonDialog(BuildContext context, Lesson l) => showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: .6),
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (c, _, __) => SafeArea(
        child: Center(
          child: Material(type: MaterialType.transparency, child: Padding(padding: const EdgeInsets.all(18), child: LessonCard(l, onClose: () => Navigator.of(c).pop()))),
        ),
      ),
      transitionBuilder: (c, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child)),
    );

/// The lesson card, used in the daily pop-up and on the Let's learn screen.
class LessonCard extends StatelessWidget {
  final Lesson l;
  final VoidCallback? onClose;
  const LessonCard(this.l, {super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    final cat = l.category;
    final maxH = MediaQuery.of(context).size.height * (onClose == null ? 2 : .78);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 440, maxHeight: maxH),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cat.colors),
          boxShadow: [BoxShadow(color: cat.colors.first.withValues(alpha: .5), blurRadius: 28, offset: const Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), shape: BoxShape.circle), child: Icon(cat.icon, color: Colors.white, size: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text("LET'S LEARN", style: TextStyle(color: Colors.white70, fontSize: 10.5, letterSpacing: 2.2, fontWeight: FontWeight.w900)),
                    Text(cat.label, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
                  ]),
                ),
                FutureBuilder<int>(
                  future: Learn.streak(),
                  builder: (_, s) => (s.data ?? 0) <= 0
                      ? const SizedBox.shrink()
                      : Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(16)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.local_fire_department, color: C.amber, size: 16),
                            const SizedBox(width: 3),
                            Text('${s.data}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                          ]),
                        ),
                ),
              ]),
            ),
            if (l.hasImage) SizedBox(height: 150, child: Image(image: fsImage(l.imgPath)!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.title, style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900, height: 1.15)),
                  if (l.desc.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(l.desc, style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13, fontStyle: FontStyle.italic)),
                  ],
                  const SizedBox(height: 12),
                  Text(l.text, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.45)),
                  const SizedBox(height: 10),
                  Text('Source: Wikipedia', style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 11)),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(children: [
                if (l.url.isNotEmpty) ...[
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: () async {
                      var ok = false;
                      try {
                        ok = await launchUrl(Uri.parse(l.url), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                      if (!ok && context.mounted) snack(context, 'Could not open the link');
                    },
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Read more'),
                  ),
                  IconButton(
                    tooltip: 'Copy link',
                    color: Colors.white,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: l.url));
                      snack(context, 'Link copied');
                    },
                    icon: const Icon(Icons.copy, size: 18),
                  ),
                ],
                const Spacer(),
                if (onClose != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: cat.colors.last),
                    onPressed: () async {
                      await Learn.markRead();
                      onClose!();
                    },
                    icon: const Icon(Icons.check_circle),
                    label: const Text('Got it!'),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Today's lesson, the lessons already downloaded, and a note that tomorrow's is ready.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});
  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  List<Lesson> lessons = [];
  int streak = 0, total = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Learn.ensure(DateTime.now()).timeout(const Duration(seconds: 25), onTimeout: () => null);
    final l = await Learn.recent();
    final s = await Learn.streak();
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        lessons = l;
        streak = s;
        total = p.getInt('learn_total') ?? 0;
        loading = false;
      });
    }
    await Learn.prefetch(); // tomorrow's lesson, a day in advance
    // the last five days: downloaded now if the app was not opened on that day
    final now = DateTime.now();
    for (var i = 1; i <= 5; i++) {
      await Learn.ensure(DateTime(now.year, now.month, now.day).subtract(Duration(days: i)));
      if (!mounted) return;
      final more = await Learn.recent();
      if (mounted) setState(() => lessons = more);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ymd(DateTime.now());
    final tomorrow = ymd(DateTime.now().add(const Duration(days: 1)));
    final todays = lessons.where((x) => x.date == today).toList();
    final ready = lessons.any((x) => x.date == tomorrow);
    final fiveAgo = ymd(DateTime.now().subtract(const Duration(days: 5)));
    final past = lessons.where((x) => x.date.compareTo(today) < 0 && x.date.compareTo(fiveAgo) >= 0).toList();
    return HudPage(
      appBar: AppBar(title: const Text("LET'S LEARN")),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
                TileGrid(children: [
                  GameTile(icon: Icons.local_fire_department, title: 'Learning streak', value: '$streak day${streak == 1 ? '' : 's'}', colors: Tiles.sunset, compact: true),
                  GameTile(icon: Icons.menu_book, title: 'Lessons read', value: '$total', colors: Tiles.mint, compact: true),
                ]),
                if (todays.isEmpty)
                  const Panel(child: Text('Could not download today\'s lesson. Check your internet and pull down to try again.'))
                else
                  Padding(padding: const EdgeInsets.only(bottom: 12), child: Center(child: LessonCard(todays.first))),
                Panel(
                  accent: ready ? C.green : C.amber,
                  child: Row(children: [
                    Icon(ready ? Icons.download_done : Icons.hourglass_bottom, color: ready ? C.green : C.amber),
                    const SizedBox(width: 10),
                    Expanded(child: Text(ready ? "Tomorrow's lesson is already downloaded." : "Tomorrow's lesson will download when you are online.")),
                  ]),
                ),
                const SectionTitle('Previous 5 days', color: C.violet),
                if (past.isEmpty) const Panel(child: Text('Loading the previous lessons... pull down to refresh.', style: TextStyle(fontSize: 12.5))),
                for (final x in past)
                  Panel(
                    accent: x.category.colors.first,
                    onTap: () => showLessonDialog(context, x),
                    child: Row(children: [
                      Icon(x.category.icon, color: x.category.colors.first),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${DateFormat('EEE d MMM').format(DateTime.tryParse(x.date) ?? DateTime.now())}  |  ${x.category.label}', style: const TextStyle(fontSize: 12)),
                        ]),
                      ),
                      const Icon(Icons.chevron_right),
                    ]),
                  ),
              ]),
            ),
    );
  }
}
