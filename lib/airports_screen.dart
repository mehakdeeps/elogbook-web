import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'db.dart';
import 'metar.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

class _Apt {
  final String icao;
  String name = '', country = '', iata = '';
  double? lat, lon;
  int to = 0, ldg = 0;
  DateTime? last;
  _Apt(this.icao);
  int get total => to + ldg;
}

/// Every airfield used in the flying logbook, with the number of take-offs and landings at each.
class AirportsScreen extends StatefulWidget {
  const AirportsScreen({super.key});
  @override
  State<AirportsScreen> createState() => _AirportsScreenState();
}

class _AirportsScreenState extends State<AirportsScreen> {
  List<_Apt> list = [];
  final routes = <String, int>{}; // "FROM>TO" -> sorties
  int sorties = 0;
  bool ready = false;
  String q = '', sort = 'total';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await Db.i.sorties(sim: false, withOpening: false, withDrafts: false);
    final m = <String, _Apt>{};
    final rt = <String, int>{};
    for (final s in rows) {
      final t = s.toIcao.trim().toUpperCase(), l = s.ldgIcao.trim().toUpperCase();
      if (t.isNotEmpty) {
        final a = m.putIfAbsent(t, () => _Apt(t));
        a.to++;
        if (a.last == null || s.date.isAfter(a.last!)) a.last = s.date;
      }
      if (l.isNotEmpty) {
        final a = m.putIfAbsent(l, () => _Apt(l));
        a.ldg++;
        if (a.last == null || s.date.isAfter(a.last!)) a.last = s.date;
      }
      if (t.isNotEmpty && l.isNotEmpty && t != l) rt['$t>$l'] = (rt['$t>$l'] ?? 0) + 1;
    }
    for (final a in m.values) {
      final r = await Db.i.airport(a.icao);
      if (r != null) {
        a.name = (r['name'] as String?) ?? '';
        a.country = (r['country'] as String?) ?? '';
        a.iata = (r['iata'] as String?) ?? '';
        a.lat = (r['lat'] as num?)?.toDouble();
        a.lon = (r['lon'] as num?)?.toDouble();
      }
    }
    if (!mounted) return;
    setState(() {
      list = m.values.toList();
      routes
        ..clear()
        ..addAll(rt);
      sorties = rows.length;
      ready = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = list.where((a) => a.icao.contains(q.toUpperCase()) || a.name.toLowerCase().contains(q.toLowerCase()) || a.country.toLowerCase().contains(q.toLowerCase())).toList();
    l.sort((a, b) {
      switch (sort) {
        case 'to':
          return b.to.compareTo(a.to);
        case 'ldg':
          return b.ldg.compareTo(a.ldg);
        case 'name':
          return a.icao.compareTo(b.icao);
        case 'recent':
          return (b.last ?? DateTime(1950)).compareTo(a.last ?? DateTime(1950));
      }
      return b.total.compareTo(a.total);
    });
    final to = list.fold<int>(0, (x, a) => x + a.to), ldg = list.fold<int>(0, (x, a) => x + a.ldg);
    final countries = {for (final a in list) if (a.country.isNotEmpty) a.country}.length;
    final top = list.isEmpty ? 1 : list.map((a) => a.total).reduce(math.max);
    return HudPage(
      appBar: AppBar(title: const Text('AIRPORTS VISITED')),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
              // ---- route map of every airfield that has coordinates
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      _stat(context, '${list.length}', 'AIRPORTS'),
                      _stat(context, '$countries', 'COUNTRIES'),
                      _stat(context, '$to', 'TAKE-OFFS'),
                      _stat(context, '$ldg', 'LANDINGS'),
                    ]),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.open_in_full),
                    label: const Text('Open interactive map'),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _FullMap(list, routes))),
                  ),
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
                    child: GestureDetector(
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _FullMap(list, routes))),
                      child: SizedBox(
                        height: 260,
                        width: double.infinity,
                        child: IgnorePointer(child: _RouteMap(apts: list, routes: routes, interactive: false, labelCount: 6)),
                      ),
                    ),
                  ),
                ]),
              ),
              TextField(decoration: dec('Search airport, ICAO or country', suffix: const Icon(Icons.search)), onChanged: (v) => setState(() => q = v)),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final e in const {'total': 'Most used', 'recent': 'Recent', 'to': 'Take-offs', 'ldg': 'Landings', 'name': 'A-Z'}.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(e.value), selected: sort == e.key, onSelected: (_) => setState(() => sort = e.key)),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              if (list.isEmpty)
                const Panel(child: Text('No airports yet. Choose the take-off and landing airfield when you log a flying sortie and they will be counted here.')),
              for (var i = 0; i < l.length; i++) _card(context, l[i], i + 1, top),
              const Padding(padding: EdgeInsets.only(top: 4), child: Text('Counted from flying sorties (not simulator).', style: TextStyle(fontSize: 11.5))),
            ]),
    );
  }

  Widget _card(BuildContext c, _Apt a, int rank, int top) {
    final pr = Theme.of(c).colorScheme.primary;
    Widget pill(String t, int n, Color col) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: col.withValues(alpha: .14), borderRadius: BorderRadius.circular(20), border: Border.all(color: col.withValues(alpha: .6))),
          child: Text('$t  $n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: col, letterSpacing: .5)),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 76,
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(colors: [pr.withValues(alpha: .28), C.violet.withValues(alpha: .18)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              border: Border.all(color: pr.withValues(alpha: .5)),
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(a.icao, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 1, color: pr))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.name.isEmpty ? 'Airfield ${a.icao}' : a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text([if (a.iata.isNotEmpty) a.iata, if (a.country.isNotEmpty) a.country].join('  -  '), style: const TextStyle(fontSize: 12)),
            ]),
          ),
          Column(children: [
            Text('#$rank', style: TextStyle(fontSize: 12, color: pr.withValues(alpha: .7), fontWeight: FontWeight.w700)),
            IconButton(visualDensity: VisualDensity.compact, tooltip: 'METAR, TAF, runways', icon: const Icon(Icons.cloud_outlined), onPressed: () => showAirportWx(c, a.icao)),
          ]),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          pill('T/O', a.to, C.cyan),
          const SizedBox(width: 8),
          pill('LDG', a.ldg, C.green),
          const Spacer(),
          if (a.last != null) Text('last ${dmy(a.last!)}', style: const TextStyle(fontSize: 11.5)),
        ]),
        const SizedBox(height: 8),
        HBar(a.total / top, pr),
      ]),
    );
  }

  Widget _stat(BuildContext c, String v, String l) => Column(children: [
        Text(v, style: bigStyle(c, size: 28, color: Theme.of(c).colorScheme.primary)),
        Caps(l),
      ]);
}

/// Great-circle distance in nautical miles.
double _nm(_Apt a, _Apt b) {
  const r = math.pi / 180;
  final h = math.pow(math.sin((b.lat! - a.lat!) * r / 2), 2) +
      math.cos(a.lat! * r) * math.cos(b.lat! * r) * math.pow(math.sin((b.lon! - a.lon!) * r / 2), 2);
  return 2 * 3440.065 * math.asin(math.min(1.0, math.sqrt(h)));
}

const kCartoApiKey = String.fromEnvironment('CARTO_API_KEY');

const kTileLight = 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png?key=$kCartoApiKey';
const kTileDark = 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png?key=$kCartoApiKey';

List<_Apt> _plottable(List<_Apt> l) => l.where((a) => a.lat != null && a.lon != null && !(a.lat == 0 && a.lon == 0)).toList();

/// Points along the great circle between two airfields (longitudes kept continuous across the date line).
List<LatLng> _arc(_Apt a, _Apt b) {
  const r = math.pi / 180;
  final la1 = a.lat! * r, lo1 = a.lon! * r, la2 = b.lat! * r, lo2 = b.lon! * r;
  final x1 = math.cos(la1) * math.cos(lo1), y1 = math.cos(la1) * math.sin(lo1), z1 = math.sin(la1);
  final x2 = math.cos(la2) * math.cos(lo2), y2 = math.cos(la2) * math.sin(lo2), z2 = math.sin(la2);
  final d = math.acos((x1 * x2 + y1 * y2 + z1 * z2).clamp(-1.0, 1.0));
  if (d < 1e-5) return [LatLng(a.lat!, a.lon!), LatLng(b.lat!, b.lon!)];
  final n = (d / r / 3).ceil().clamp(8, 60).toInt();
  final out = <LatLng>[];
  var prev = a.lon!;
  for (var i = 0; i <= n; i++) {
    final f = i / n;
    final k1 = math.sin((1 - f) * d) / math.sin(d), k2 = math.sin(f * d) / math.sin(d);
    final x = k1 * x1 + k2 * x2, y = k1 * y1 + k2 * y2, z = k1 * z1 + k2 * z2;
    final lat = math.atan2(z, math.sqrt(x * x + y * y)) / r;
    var lon = math.atan2(y, x) / r;
    while (lon - prev > 180) {
      lon -= 360;
    }
    while (lon - prev < -180) {
      lon += 360;
    }
    prev = lon;
    out.add(LatLng(lat, lon));
  }
  return out;
}

/// A real map (country borders, cities, labels) with the visited airfields and the flown routes on top.
/// Dot size follows how often the airfield was used; routes are great-circle arcs, thicker when flown more often.
class _RouteMap extends StatelessWidget {
  final List<_Apt> apts;
  final Map<String, int> routes;
  final bool interactive, showRoutes, labels;
  final int labelCount; // how many of the busiest airfields get a name (0 = all)
  final MapController? controller;
  final _Apt? from, to;
  final ValueChanged<_Apt>? onTapApt;
  const _RouteMap({
    required this.apts,
    required this.routes,
    this.interactive = true,
    this.showRoutes = true,
    this.labels = true,
    this.labelCount = 0,
    this.controller,
    this.from,
    this.to,
    this.onTapApt,
  });

  /// Camera that shows every airfield, or null when there is nothing (or only one place) to fit.
  static CameraFit? fitFor(List<_Apt> pts) {
    if (pts.length < 2) return null;
    final lats = pts.map((a) => a.lat!), lons = pts.map((a) => a.lon!);
    if (lats.reduce(math.max) - lats.reduce(math.min) < .05 && lons.reduce(math.max) - lons.reduce(math.min) < .05) return null;
    return CameraFit.bounds(bounds: LatLngBounds.fromPoints([for (final a in pts) LatLng(a.lat!, a.lon!)]), padding: const EdgeInsets.all(44), maxZoom: 9);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = Theme.of(context).colorScheme.primary;
    final pts = _plottable(apts);
    final by = {for (final a in pts) a.icao: a};
    final fit = fitFor(pts);
    final center = pts.isEmpty ? const LatLng(22, 79) : LatLng(pts.first.lat!, pts.first.lon!);
    final top = pts.isEmpty ? 1 : pts.map((a) => a.total).reduce(math.max);
    final named = <String>{};
    if (labels) {
      final sorted = [...pts]..sort((a, b) => b.total.compareTo(a.total));
      for (final a in (labelCount == 0 ? sorted : sorted.take(labelCount))) {
        named.add(a.icao);
      }
    }
    final lineCol = dark ? Colors.cyanAccent : color;
    final lines = <Polyline>[
      if (showRoutes)
        for (final e in routes.entries)
          if (by[e.key.split('>').first] != null && by[e.key.split('>').last] != null)
            Polyline(points: _arc(by[e.key.split('>').first]!, by[e.key.split('>').last]!), strokeWidth: 1.6 + math.min(3.0, math.log(e.value) * 1.2), color: lineCol.withValues(alpha: .65)),
      if (from != null && to != null && by[from!.icao] != null && by[to!.icao] != null) Polyline(points: _arc(from!, to!), strokeWidth: 4, color: Colors.orange),
    ];
    return Stack(children: [
      FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center,
          initialZoom: pts.isEmpty ? 3.5 : 7,
          initialCameraFit: fit,
          minZoom: 2,
          maxZoom: 18,
          backgroundColor: dark ? const Color(0xFF0E1621) : const Color(0xFFDCE6EE),
          interactionOptions: InteractionOptions(flags: interactive ? (InteractiveFlag.all & ~InteractiveFlag.rotate) : InteractiveFlag.none),
        ),
        children: [
          TileLayer(
            urlTemplate: dark ? kTileDark : kTileLight,
            subdomains: const ['a', 'b', 'c', 'd'],
            userAgentPackageName: 'com.mehakdeep.elogbook',
            retinaMode: RetinaMode.isHighDensity(context),
            maxNativeZoom: 18,
          ),
          PolylineLayer(polylines: lines),
          MarkerLayer(markers: [
            for (final a in pts)
              Marker(
                point: LatLng(a.lat!, a.lon!),
                width: 90,
                height: 60,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: onTapApt == null ? null : () => onTapApt!(a),
                  child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                    Container(
                      width: 12 + 12 * (a.total / top),
                      height: 12 + 12 * (a.total / top),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (a == from || a == to) ? Colors.orange : color,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
                      ),
                    ),
                    if (named.contains(a.icao))
                      Positioned(
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: (dark ? Colors.black : Colors.white).withValues(alpha: .75), borderRadius: BorderRadius.circular(6)),
                          child: Text(a.icao, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: dark ? Colors.white : Colors.black87)),
                        ),
                      ),
                  ]),
                ),
              ),
          ]),
        ],
      ),
      Positioned(
        right: 6,
        bottom: 3,
        child: Text('© OpenStreetMap contributors © CARTO', style: TextStyle(fontSize: 9, color: dark ? Colors.white70 : Colors.black54)),
      ),
    ]);
  }
}

/// Full-screen map: pan and zoom, tap an airfield for details, tap a second one to measure.
class _FullMap extends StatefulWidget {
  final List<_Apt> apts;
  final Map<String, int> routes;
  const _FullMap(this.apts, this.routes);
  @override
  State<_FullMap> createState() => _FullMapState();
}

class _FullMapState extends State<_FullMap> {
  final controller = MapController();
  _Apt? from, to;
  bool showRoutes = true, labels = true;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _tap(_Apt a) => setState(() {
        if (from == null || to != null) {
          from = a;
          to = null;
        } else if (a != from) {
          to = a;
        }
      });

  @override
  Widget build(BuildContext context) {
    final pts = _plottable(widget.apts);
    var flownNm = 0.0;
    final by = {for (final a in pts) a.icao: a};
    widget.routes.forEach((k, n) {
      final p = k.split('>');
      final a = by[p.first], b = by[p.last];
      if (a != null && b != null) flownNm += _nm(a, b) * n;
    });
    return Scaffold(
      appBar: AppBar(title: const Text('ROUTE MAP'), actions: [
        IconButton(tooltip: 'Weather map (METAR / TAF)', icon: const Icon(Icons.cloud), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WxMapScreen()))),
        IconButton(tooltip: 'Routes', icon: Icon(showRoutes ? Icons.route : Icons.route_outlined), onPressed: () => setState(() => showRoutes = !showRoutes)),
        IconButton(tooltip: 'Names', icon: Icon(labels ? Icons.label : Icons.label_off), onPressed: () => setState(() => labels = !labels)),
        IconButton(
            tooltip: 'Show all',
            icon: const Icon(Icons.center_focus_strong),
            onPressed: () {
              final f = _RouteMap.fitFor(pts);
              if (f != null) {
                controller.fitCamera(f);
              } else if (pts.isNotEmpty) {
                controller.move(LatLng(pts.first.lat!, pts.first.lon!), 7);
              }
              setState(() => from = to = null);
            }),
      ]),
      body: Column(children: [
        Expanded(
          child: pts.isEmpty
              ? const Center(child: Text('No airfields with coordinates yet'))
              : _RouteMap(apts: widget.apts, routes: widget.routes, controller: controller, showRoutes: showRoutes, labels: labels, from: from, to: to, onTapApt: _tap),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (from != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(spacing: 8, children: [
                  FilledButton.icon(onPressed: () => showAirportWx(context, from!.icao), icon: const Icon(Icons.cloud, size: 18), label: Text('METAR / TAF  ${from!.icao}')),
                  if (to != null) OutlinedButton.icon(onPressed: () => showAirportWx(context, to!.icao), icon: const Icon(Icons.cloud_outlined, size: 18), label: Text(to!.icao)),
                ]),
              ),
            Text(from == null
                ? '${pts.length} airfields • about ${flownNm.round()} NM between logged airfields\nTap an airfield for details. The map needs internet; without it only the airfields and routes are drawn.'
                : to == null
                    ? '${from!.icao} ${from!.iata}  ${from!.name}\nTake-offs ${from!.to} • Landings ${from!.ldg}${from!.last == null ? '' : ' • Last ${from!.last!.toString().substring(0, 10)}'}\nTap another airfield to measure.'
                    : '${from!.icao} → ${to!.icao}:  ${_nm(from!, to!).round()} NM\nFlown this way ${widget.routes['${from!.icao}>${to!.icao}'] ?? 0} • Return ${widget.routes['${to!.icao}>${from!.icao}'] ?? 0}'),
            ]),
          ),
        ),
      ]),
    );
  }
}
