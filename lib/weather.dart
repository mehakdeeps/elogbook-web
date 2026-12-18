import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'metar.dart';
import 'theme.dart';
import 'widgets.dart';
import 'platform/net.dart';

/// Weather section: INSAT satellite images (Asia sector and Global) and Doppler weather radar images.
/// Every picture is downloaded live from the India Meteorological Department (IMD), mausam.imd.gov.in.
/// The image is fetched again each time a screen opens, with the refresh button, and every 10 minutes while it is open.
/// The radar station list and each station's image code are read from IMD's own radar pages.

const _ua = 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Mobile Safari/537.36 e-logbook';

class _Fetched {
  final Uint8List bytes;
  final String url;
  final DateTime? modified; // time of the file on the IMD server
  final DateTime fetched;
  _Fetched(this.bytes, this.url, this.modified, this.fetched);
}

Future<_Fetched?> _getImage(String url) async {
  final sep = url.contains('?') ? '&' : '?';
  final r = await netGet('$url${sep}t=${DateTime.now().millisecondsSinceEpoch}',
      headers: {'User-Agent': _ua, 'Cache-Control': 'no-cache'}, timeout: const Duration(seconds: 30));
  if (r == null || r.status != 200) return null;
  final type = (r.headers['content-type'] ?? '').split('/').first.trim().toLowerCase();
  if (type != 'image' || r.bytes.length < 3000) return null; // an error page, not a picture
  DateTime? mod;
  try {
    final h = r.headers['last-modified'];
    if (h != null) mod = _parseHttpDate(h);
  } catch (_) {}
  return _Fetched(r.bytes, url, mod, DateTime.now());
}

/// Parses "Tue, 15 Nov 1994 08:12:31 GMT".
DateTime? _parseHttpDate(String s) {
  final m = RegExp(r'(\d{1,2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(s);
  if (m == null) return null;
  const mons = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  final mi = mons.indexOf(m.group(2)!.toLowerCase());
  if (mi < 0) return null;
  return DateTime.utc(int.parse(m.group(3)!), mi + 1, int.parse(m.group(1)!), int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6)!));
}

Future<_Fetched?> _getFirst(List<String> urls) async {
  for (final u in urls) {
    final r = await _getImage(u);
    if (r != null) return r;
  }
  return null;
}

Future<String?> _getText(String url) async {
  final r = await netGet(url, headers: {'User-Agent': _ua}, timeout: const Duration(seconds: 30));
  if (r == null || r.status != 200) return null;
  return r.text;
}

Future<void> _openUrl(BuildContext context, String url) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) snack(context, 'Could not open the IMD page');
}

String _ist(DateTime t) {
  final x = t.toUtc().add(const Duration(hours: 5, minutes: 30));
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${x.day} ${m[x.month - 1]} ${two(x.hour)}:${two(x.minute)} IST';
}

String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

// ------------------------------------------------------------------ zoomable live image

class ImdImageView extends StatefulWidget {
  final List<String> urls; // tried in order, the first one that is a real picture is used
  final VoidCallback? onFailed; // called when none of the addresses gives a picture
  const ImdImageView({super.key, required this.urls, this.onFailed});
  @override
  State<ImdImageView> createState() => _ImdImageViewState();
}

class _ImdImageViewState extends State<ImdImageView> {
  _Fetched? img;
  bool loading = true;
  Timer? timer;
  final tc = TransformationController();
  Offset tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(minutes: 10), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    tc.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => loading = true);
    final r = await _getFirst(widget.urls);
    if (!mounted) return;
    setState(() {
      if (r != null || !silent) img = r ?? (silent ? img : null);
      loading = false;
    });
    if (r == null && img == null) widget.onFailed?.call();
  }

  void _doubleTap() {
    if (tc.value.getMaxScaleOnAxis() > 1.2) {
      tc.value = Matrix4.identity();
    } else {
      const s = 3.0;
      tc.value = Matrix4.identity()
        ..translate(-tap.dx * (s - 1), -tap.dy * (s - 1))
        ..scale(s);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && img == null) return const Center(child: CircularProgressIndicator());
    final i = img;
    if (i == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 44),
            const SizedBox(height: 10),
            const Text('This image is not available from IMD right now.\nCheck your internet, or IMD may not publish it at the moment.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
          ]),
        ),
      );
    }
    return Stack(children: [
      Positioned.fill(
        child: ColoredBox(
          color: Colors.black,
          child: GestureDetector(
            onDoubleTapDown: (d) => tap = d.localPosition,
            onDoubleTap: _doubleTap,
            child: InteractiveViewer(
              transformationController: tc,
              minScale: 1,
              maxScale: 12,
              child: Center(child: Image.memory(i.bytes, fit: BoxFit.contain, gaplessPlayback: true, filterQuality: FilterQuality.medium)),
            ),
          ),
        ),
      ),
      Positioned(
        left: 8,
        right: 8,
        bottom: 8,
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(14)),
            child: Text(
              '${i.modified != null ? 'IMD image time ${_ist(i.modified!)}   |   ' : ''}checked ${_hm(i.fetched)}   |   pinch or double-tap to zoom',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 11.5),
            ),
          ),
        ),
      ),
      if (loading) const Positioned(top: 8, right: 8, child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))),
    ]);
  }
}

// ------------------------------------------------------------------ hub

class WeatherScreen extends StatelessWidget {
  const WeatherScreen({super.key});

  void _go(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('WEATHER')),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
          const SectionTitle('Airport weather (type ICAO codes)', color: C.green),
          TileGrid(children: [
            GameTile(icon: Icons.cloud_circle, title: 'METAR and TAF', colors: Tiles.mint, onTap: () => _go(context, const AirportWxScreen())),
            GameTile(icon: Icons.map, title: 'Weather map', colors: Tiles.sky, onTap: () => _go(context, const WxMapScreen())),
            GameTile(icon: Icons.add_road, title: 'Runways and wind', sub: 'Runway list, headwind, crosswind', colors: Tiles.lime, compact: true, onTap: () => _go(context, const AirportWxScreen(metar: true, taf: false, runways: true))),
            GameTile(icon: Icons.schedule, title: 'TAF only', sub: 'Forecast by period', colors: Tiles.night, compact: true, onTap: () => _go(context, const AirportWxScreen(metar: false, taf: true, runways: false))),
          ]),
          const SectionTitle('Satellite (INSAT-3DS)', color: C.cyan),
          TileGrid(children: [
            GameTile(icon: Icons.satellite_alt, title: 'Asia sector', sub: 'IR-1, visible, water vapour, cloud-top temp', colors: Tiles.sky, onTap: () => _go(context, const SatelliteScreen(global: false))),
            GameTile(icon: Icons.public, title: 'Global', sub: 'Full disk: IR-1, visible, water vapour', colors: Tiles.night, onTap: () => _go(context, const SatelliteScreen(global: true))),
          ]),
          const SectionTitle('Doppler weather radar', color: C.pink),
          TileGrid(columns: 1, children: [
            GameTile(icon: Icons.radar, title: 'Doppler radar stations', sub: 'All IMD radars, 7 products each, zoomable', colors: Tiles.lava, onTap: () => _go(context, const RadarScreen())),
          ]),
          const SectionTitle('More from IMD (opens in browser)', color: C.amber),
          TileGrid(children: [
            GameTile(icon: Icons.article, title: 'Satellite bulletins', sub: 'Detailed and special', colors: Tiles.grape, compact: true, onTap: () => _openUrl(context, 'https://mausam.imd.gov.in/Forecast/satellite_bulletin_view.php')),
            GameTile(icon: Icons.speed, title: 'Rapid scan images', sub: 'Frequent scans of Indian region', colors: Tiles.mint, compact: true, onTap: () => _openUrl(context, 'https://mausam.imd.gov.in/responsive/satellite_rapidscan.php')),
            GameTile(icon: Icons.waves, title: 'Polar satellites', sub: 'Real-time products (INCOIS)', colors: Tiles.berry, compact: true, onTap: () => _openUrl(context, 'https://incois.gov.in/site/datainfo/remotesensing.jsp')),
          ]),
          const Panel(
            accent: C.amber,
            child: Text(
              'Satellite and radar images are downloaded live from the India Meteorological Department (mausam.imd.gov.in); METAR, TAF and runway data come from NOAA Aviation Weather Center (aviationweather.gov). All need internet. '
              'They are for awareness only. For flight planning use the official aviation weather briefing.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ]),
      );
}

// ------------------------------------------------------------------ satellite

class _Band {
  final String label, file;
  final List<String> alt; // other file names IMD may use for the same product, tried in turn
  const _Band(this.label, this.file, [this.alt = const []]);
}

const _bands = <_Band>[
  _Band('Infrared-1', 'ir1'),
  _Band('Visible', 'vis'),
  _Band('Water vapour', 'wv'),
  _Band('Cloud-top brightness temp', 'ir1_bt', ['ir1bt', 'ctbt', 'ir1_ctbt', 'ir1_temp', 'ir1temp', 'irbt']),
];

class SatelliteScreen extends StatefulWidget {
  final bool global;
  const SatelliteScreen({super.key, required this.global});
  @override
  State<SatelliteScreen> createState() => _SatelliteScreenState();
}

class _SatelliteScreenState extends State<SatelliteScreen> {
  int band = 0, nonce = 0;
  final gone = <int>{}; // optional products IMD is not publishing: hidden once they fail to load

  List<String> _urls(_Band b) {
    final sector = widget.global ? 'globe' : 'asiasec';
    return [
      for (final f in [b.file, ...b.alt]) ...[
        'https://mausam.imd.gov.in/Satellite/3D${sector}_$f.jpg',
        'https://satellite.imd.gov.in/img/3D${sector}_$f.jpg',
        'https://satellite.imd.gov.in/imgr/3D${sector}_$f.jpg',
      ]
    ];
  }

  @override
  Widget build(BuildContext context) {
    final b = _bands[band];
    final sector = widget.global ? 'globe' : 'asiasec';
    return HudPage(
      appBar: AppBar(
        title: Text(widget.global ? 'SATELLITE - GLOBAL' : 'SATELLITE - ASIA'),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() => nonce++)),
        ],
      ),
      body: Column(children: [
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (var i = 0; i < _bands.length; i++)
              if (!gone.contains(i) && !(widget.global && i == 3))
                Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(_bands[i].label), selected: i == band, onSelected: (_) => setState(() => band = i)),
              ),
          ]),
        ),
        Expanded(
          child: ImdImageView(
            key: ValueKey('$sector$band$nonce'),
            urls: _urls(b),
            onFailed: band < 3
                ? null
                : () {
                    if (!mounted) return;
                    setState(() {
                      gone.add(_bands.indexOf(b));
                      band = 0;
                    });
                    snack(context, '${b.label} is not published by IMD right now, so it was removed from the list.');
                  },
          ),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Doppler weather radar

const _radarFallback = [
  'Agartala', 'Bhopal', 'Bhuj', 'Chennai', 'Delhi', 'Goa', 'Gopalpur', 'Hyderabad', 'Jaipur', 'Karaikal', 'Kochi', 'Kolkata', 'Lucknow', 'Machilipatnam',
  'Mohanbari', 'Mumbai', 'Nagpur', 'Paradip', 'Patiala', 'Patna', 'Sohra', 'Srinagar', 'Thiruvananthapuram', 'Visakhapatnam',
];

const _radarProducts = <(String, String)>[
  ('caz', 'MAX (Z)'),
  ('ppz', 'PPI (Z)'),
  ('ppi', 'PPI (Z) close range'),
  ('ppv', 'PPI (V) velocity'),
  ('sri', 'Rainfall intensity'),
  ('pac', 'Rain accumulation'),
  ('vp2', 'Volume velocity'),
];

class _RadarApi {
  /// The radar stations, read from IMD's radar page (cached for a week). A built-in list is used if that page cannot be read.
  static Future<List<String>> stations() async {
    final p = await SharedPreferences.getInstance();
    final at = p.getInt('radar_stations_at') ?? 0;
    final cached = p.getStringList('radar_stations');
    if (cached != null && cached.length >= 8 && DateTime.now().millisecondsSinceEpoch - at < 7 * 86400000) return cached;
    final html = await _getText('https://mausam.imd.gov.in/responsive/radar.php');
    final found = <String>[];
    if (html != null) {
      for (final m in RegExp(r'radar(?:_animation)?\.php\?id=([A-Za-z0-9_\-\.%+]+)').allMatches(html)) {
        try {
          final n = Uri.decodeComponent(m[1]!.replaceAll('+', ' ')).trim();
          if (n.isNotEmpty && !found.contains(n)) found.add(n);
        } catch (_) {}
      }
    }
    if (found.length >= 8) {
      found.sort();
      await p.setStringList('radar_stations', found);
      await p.setInt('radar_stations_at', DateTime.now().millisecondsSinceEpoch);
      return found;
    }
    return cached ?? _radarFallback;
  }

  /// IMD names each radar's pictures with a short code that is not the city name (for example Mumbai is "vrv").
  /// It is read from the station's own IMD page and remembered.
  static Future<String?> code(String name) async {
    final p = await SharedPreferences.getInstance();
    final have = p.getString('radar_code:$name');
    if (have != null && have.isNotEmpty) return have;
    final url = name == 'Delhi' ? 'https://mausam.imd.gov.in/responsive/radar.php' : 'https://mausam.imd.gov.in/responsive/radar.php?id=${Uri.encodeQueryComponent(name)}';
    final html = await _getText(url);
    if (html == null) return null;
    final m = RegExp(r'/Radar/caz_([A-Za-z0-9]+)\.gif').firstMatch(html) ?? RegExp(r'/Radar/[a-z0-9]{2,4}_([A-Za-z0-9]+)\.gif').firstMatch(html);
    if (m == null) return null;
    await p.setString('radar_code:$name', m[1]!);
    return m[1];
  }
}

class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key});
  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  List<String> stations = [];
  String? station, code;
  String? error;
  int prod = 0, nonce = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    final list = await _RadarApi.stations();
    if (!mounted) return;
    stations = list;
    final last = p.getString('radar_last');
    await _pick(last != null && list.contains(last) ? last : (list.contains('Delhi') ? 'Delhi' : list.first));
  }

  Future<void> _pick(String name) async {
    setState(() {
      station = name;
      loading = true;
      error = null;
      code = null;
    });
    final c = await _RadarApi.code(name);
    if (!mounted) return;
    if (c != null) (await SharedPreferences.getInstance()).setString('radar_last', name);
    setState(() {
      code = c;
      loading = false;
      error = c == null ? 'Could not read the image address of $name from IMD. Check your internet or choose another station.' : null;
    });
  }

  Future<void> _chooseStation() async {
    final q = TextEditingController();
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (d) => StatefulBuilder(
        builder: (d, set) {
          final shown = [for (final s in stations) if (s.toLowerCase().contains(q.text.trim().toLowerCase())) s];
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 14, 14, MediaQuery.of(d).viewInsets.bottom + 10),
              child: SizedBox(
                height: MediaQuery.of(d).size.height * .7,
                child: Column(children: [
                  TextField(controller: q, onChanged: (_) => set(() {}), decoration: dec('Search radar station')),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(children: [
                      for (final s in shown) ListTile(leading: const Icon(Icons.radar), title: Text(s), selected: s == station, onTap: () => Navigator.pop(d, s)),
                    ]),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
    if (r != null) _pick(r);
  }

  @override
  Widget build(BuildContext context) {
    final pr = _radarProducts[prod];
    return HudPage(
      appBar: AppBar(
        title: const Text('DOPPLER RADAR'),
        actions: [
          if (station != null) IconButton(tooltip: '3-hour animation on the IMD site', icon: const Icon(Icons.movie_filter_outlined), onPressed: () => _openUrl(context, 'https://mausam.imd.gov.in/responsive/radar_animation.php?id=${Uri.encodeQueryComponent(station!)}')),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() => nonce++)),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: stations.isEmpty ? null : _chooseStation,
            child: InputDecorator(
              decoration: dec('Radar station (${stations.length} available)'),
              child: Row(children: [Expanded(child: Text(station ?? 'Loading...', style: const TextStyle(fontWeight: FontWeight.w700))), const Icon(Icons.arrow_drop_down)]),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (var i = 0; i < _radarProducts.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(_radarProducts[i].$2), selected: i == prod, onSelected: (_) => setState(() => prod = i)),
              ),
          ]),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)))
                  : ImdImageView(key: ValueKey('$station$code${pr.$1}$nonce'), urls: ['https://mausam.imd.gov.in/Radar/${pr.$1}_$code.gif']),
        ),
      ]),
    );
  }
}
