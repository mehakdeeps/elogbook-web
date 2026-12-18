import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'db.dart';
import 'extra.dart';
import 'fatigue.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

// ------------------------------------------------------------------ distance (nautical miles)

/// One flown leg: take-off airfield to landing airfield, as the crow flies (great circle).
class FlightLeg {
  final String from, to, aircraft;
  final double nm;
  final DateTime date;
  FlightLeg(this.from, this.to, this.aircraft, this.nm, this.date);
}

class DistanceStats {
  double totalNm = 0;
  final legs = <FlightLeg>[]; // legs between two different airfields
  final airfields = <String>{};
  final countries = <String>{};
  final byAircraft = <String, double>{};
  final byYear = <int, double>{};
  int sortiesCounted = 0, sortiesNoRoute = 0, circuits = 0;
  FlightLeg? get longest {
    FlightLeg? b;
    for (final l in legs) {
      if (b == null || l.nm > b.nm) b = l;
    }
    return b;
  }
}

/// Great-circle distance in nautical miles.
double greatCircleNm(double lat1, double lon1, double lat2, double lon2) {
  const r = math.pi / 180;
  final h = math.pow(math.sin((lat2 - lat1) * r / 2), 2) + math.cos(lat1 * r) * math.cos(lat2 * r) * math.pow(math.sin((lon2 - lon1) * r / 2), 2);
  return 2 * 3440.065 * math.asin(math.min(1.0, math.sqrt(h).toDouble()));
}

Future<DistanceStats> computeDistance(List<Sortie> flown) async {
  final d = DistanceStats();
  final cache = <String, Map<String, Object?>?>{};
  Future<Map<String, Object?>?> apt(String code) async {
    if (!cache.containsKey(code)) cache[code] = await Db.i.airport(code);
    return cache[code];
  }

  for (final s in flown) {
    final a = s.toIcao.trim().toUpperCase(), b = s.ldgIcao.trim().toUpperCase();
    for (final c in [a, b]) {
      if (c.isEmpty) continue;
      d.airfields.add(c);
      final row = await apt(c);
      final country = (row?['country'] as String?) ?? '';
      if (country.isNotEmpty) d.countries.add(country);
    }
    if (a.isEmpty || b.isEmpty) {
      d.sortiesNoRoute++;
      continue;
    }
    final pa = await apt(a), pb = await apt(b);
    if (pa == null || pb == null) {
      d.sortiesNoRoute++;
      continue;
    }
    d.sortiesCounted++;
    if (a == b) {
      d.circuits++;
      continue;
    }
    final nm = greatCircleNm((pa['lat'] as num).toDouble(), (pa['lon'] as num).toDouble(), (pb['lat'] as num).toDouble(), (pb['lon'] as num).toDouble());
    d.totalNm += nm;
    d.legs.add(FlightLeg(a, b, s.aircraftName, nm, s.date));
    d.byAircraft[s.aircraftName] = (d.byAircraft[s.aircraftName] ?? 0) + nm;
    d.byYear[s.date.year] = (d.byYear[s.date.year] ?? 0) + nm;
  }
  return d;
}

// ------------------------------------------------------------------ achievements

const _tierNames = ['Bronze', 'Silver', 'Gold', 'Platinum', 'Diamond', 'Legend'];
const _tierColors = [Color(0xFFCD7F32), Color(0xFFC0C8D0), Color(0xFFFFD34D), Color(0xFF7FE3FF), Color(0xFFB07CFF), Color(0xFFFF6FAE)];

class _Ach {
  final String title;
  final IconData icon;
  final double value;
  final List<double> tiers; // at most 6
  final String Function(double) fmt;
  final String? note;
  const _Ach(this.title, this.icon, this.value, this.tiers, this.fmt, {this.note});
  int get level => tiers.where((t) => value >= t).length;
}

List<double> _hrs(List<int> h) => [for (final x in h) x * 60.0];
String _fmtMin(double m) => fmtHm(m.round());
String _fmtInt(double v) => NumberFormat('#,##0').format(v.round());
String _fmtNm(double v) => '${NumberFormat('#,##0').format(v.round())} NM';
String _tierHours(double m) => '${NumberFormat('#,##0').format((m / 60).round())} h';

class _Data {
  final List<Sortie> actual, flownActual, sims;
  final ExtraBook xb;
  final DistanceStats dist;
  final Map<String, Currency> currencies;
  final Map<String, List<Map<String, Object?>>> credits;
  _Data(this.actual, this.flownActual, this.sims, this.xb, this.dist, this.currencies, this.credits);
}

Future<_Data> _load() async {
  final all = await Db.i.sorties(withDrafts: false);
  final actual = all.where((s) => !s.sim).toList();
  final flown = actual.where((s) => !s.opening).toList();
  final sims = all.where((s) => s.sim).toList();
  return _Data(actual, flown, sims, await ExtraBook.load(), await computeDistance(flown), {for (final c in await Db.i.currencies()) c.id: c}, await Db.i.allCredits());
}

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  Widget _card(String title, List<Widget> rows, {IconData? icon, Color? accent}) => Fold(
        title: title,
        icon: icon ?? Icons.emoji_events_outlined,
        color: accent,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
      );

  Widget _achRow(BuildContext context, _Ach a) {
    final lv = a.level;
    final next = lv < a.tiers.length ? a.tiers[lv] : null;
    final col = lv == 0 ? Theme.of(context).colorScheme.primary : _tierColors[math.min(lv - 1, 5)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(a.icon, size: 20, color: col),
          const SizedBox(width: 8),
          Expanded(child: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (lv > 0) Text(_tierNames[math.min(lv - 1, 5)].toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: col)),
        ]),
        const SizedBox(height: 4),
        HBar(next == null ? 1 : a.value / next, col),
        const SizedBox(height: 3),
        Text(next == null ? '${a.fmt(a.value)}  -  all levels reached' : '${a.fmt(a.value)}  -  next level at ${a.fmt(next)}', style: const TextStyle(fontSize: 11.5)),
        if (a.note != null) Text(a.note!, style: const TextStyle(fontSize: 11, color: C.violet)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (var i = 0; i < a.tiers.length; i++)
            Chip(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              avatar: Icon(i < lv ? Icons.emoji_events : Icons.lock_outline, size: 15, color: i < lv ? _tierColors[math.min(i, 5)] : null),
              label: Text(a.fmt(a.tiers[i]), style: const TextStyle(fontSize: 11)),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('STATISTICS')),
        body: FutureBuilder<_Data>(
          future: _load(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Could not load: ${snap.error}'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final d = snap.data!;
            final actual = d.actual, flown = d.flownActual;
            int sum(Iterable<Sortie> l, int Function(Sortie) f) => l.fold<int>(0, (a, s) => a + f(s));
            final total = sum(actual, (s) => s.total);

            // calendar days in UTC, so streak arithmetic is exact
            DateTime day(DateTime x) => DateTime.utc(x.year, x.month, x.day);
            final today = day(DateTime.now());
            final days = flown.map((s) => day(s.date)).where((x) => !x.isAfter(today)).toSet().toList()..sort();
            var best = 0, run = 0;
            DateTime? prev;
            for (final x in days) {
              run = prev != null && x.difference(prev).inDays == 1 ? run + 1 : 1;
              if (run > best) best = run;
              prev = x;
            }
            final current = prev != null && today.difference(prev).inDays <= 1 ? run : 0;
            String last(int n) => fmtHm(sum(flown.where((s) {
              final age = today.difference(day(s.date)).inDays;
              return age >= 0 && age < n;
            }), (s) => s.total));
            final longest = flown.fold<int>(0, (a, s) => s.total > a ? s.total : a);

            // ---- achievements, grouped by kind of flying (everything from actual flying; simulator has its own group)
            final dist = d.dist;
            final longestLeg = dist.longest?.nm ?? 0;
            final groups = <String, List<_Ach>>{
              'Flying hours': [
                _Ach('Total flying hours', Icons.flight, total.toDouble(), _hrs([50, 100, 250, 500, 1000, 2500]), _tierHours, note: 'Includes the hours brought forward from your paper logbook'),
                _Ach('Sorties flown', Icons.flight_takeoff, flown.length.toDouble(), [25, 100, 250, 500, 1000, 2500], _fmtInt),
                _Ach('Longest sortie', Icons.timer_outlined, longest.toDouble(), _hrs([1, 2, 3, 5, 8, 12]), _fmtMin),
                _Ach('Flying streak (best, days)', Icons.local_fire_department_outlined, best.toDouble(), [3, 7, 14, 30, 60, 100], _fmtInt),
              ],
              'Day and night': [
                _Ach('Day flying', Icons.wb_sunny_outlined, sum(actual, (s) => s.day).toDouble(), _hrs([25, 100, 250, 500, 1000, 2000]), _tierHours),
                _Ach('Night flying', Icons.nightlight_outlined, sum(actual, (s) => s.night).toDouble(), _hrs([10, 25, 100, 250, 500, 1000]), _tierHours),
              ],
              'Role in the aircraft': [
                _Ach('Dual (with an instructor)', Icons.school_outlined, sum(actual, (s) => s.v[0] + s.v[1]).toDouble(), _hrs([10, 50, 100, 250, 500, 1000]), _tierHours),
                _Ach('First pilot / solo', Icons.airline_seat_recline_extra, sum(actual, (s) => s.v[2] + s.v[3] + s.v[4] + s.v[5]).toDouble(), _hrs([10, 50, 100, 250, 500, 1000]), _tierHours),
                _Ach('Second pilot (co-pilot)', Icons.people_outline, sum(actual, (s) => s.v[6] + s.v[7]).toDouble(), _hrs([10, 50, 100, 250, 500, 1000]), _tierHours),
                _Ach('Route captain', Icons.explore_outlined, sum(actual, (s) => s.routeCaptain).toDouble(), _hrs([10, 25, 50, 100, 250, 500]), _tierHours),
              ],
              'Type of aircraft': [
                _Ach('Single-engine flying', Icons.looks_one_outlined, sum(actual.where((s) => !s.multi), (s) => s.total).toDouble(), _hrs([25, 100, 250, 500, 1000, 2000]), _tierHours),
                _Ach('Multi-engine flying', Icons.looks_two_outlined, sum(actual.where((s) => s.multi), (s) => s.total).toDouble(), _hrs([25, 100, 250, 500, 1000, 2000]), _tierHours),
              ],
              'Instrument flying': [
                _Ach('Actual instrument (in cloud)', Icons.cloud_outlined, sum(actual, (s) => s.actInstr).toDouble(), _hrs([5, 25, 50, 100, 250, 500]), _tierHours),
                _Ach('Simulated instrument (hood)', Icons.visibility_off_outlined, sum(actual, (s) => s.simInstr).toDouble(), _hrs([5, 25, 50, 100, 250, 500]), _tierHours),
                _Ach('ILS approaches', Icons.connecting_airports, sum(actual, (s) => s.ils).toDouble(), [10, 25, 50, 100, 250, 500], _fmtInt),
                _Ach('Other instrument approaches', Icons.south_east, sum(actual, (s) => s.iap).toDouble(), [10, 25, 50, 100, 250, 500], _fmtInt),
              ],
              'Simulator': [
                _Ach('Simulator hours', Icons.computer_outlined, sum(d.sims, (s) => s.total).toDouble(), _hrs([10, 25, 50, 100, 250, 500]), _tierHours),
              ],
              'Distance and places': [
                _Ach('Distance flown', Icons.public, dist.totalNm, [500, 2500, 10000, 21600, 50000, 100000], _fmtNm, note: '21,600 NM is once around the Earth'),
                _Ach('Longest leg', Icons.straighten, longestLeg, [100, 250, 500, 1000, 2000, 3000], _fmtNm),
                _Ach('Airfields visited', Icons.location_on_outlined, dist.airfields.length.toDouble(), [5, 10, 25, 50, 100, 200], _fmtInt),
                _Ach('Countries visited', Icons.flag_outlined, dist.countries.length.toDouble(), [2, 3, 5, 10, 20, 40], _fmtInt),
              ],
              if (d.xb.cols.isNotEmpty)
                'Custom hours': [
                  for (final c in d.xb.cols)
                    _Ach(c.name, Icons.tune, d.xb.total(c, flown, sim: false).toDouble(), _hrs([5, 10, 25, 50, 100, 250]), _tierHours, note: 'Flying only. Separate from the totals above'),
                ],
            };
            var earned = 0, possible = 0;
            for (final g in groups.values) {
              for (final a in g) {
                earned += a.level;
                possible += a.tiers.length;
              }
            }

            final nf = NumberFormat('#,##0');
            final topLegs = ([...dist.legs]..sort((a, b) => b.nm.compareTo(a.nm))).take(5).toList();
            final years = dist.byYear.keys.toList()..sort();
            final maxYear = dist.byYear.values.fold<double>(0, (a, b) => b > a ? b : a);
            final acs = dist.byAircraft.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

            return ListView(padding: const EdgeInsets.all(14), children: [
              Panel(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FatigueScreen())),
                child: const Text('Fatigue meter  ›'),
              ),
              TileGrid(children: [
                GameTile(icon: Icons.flight, title: 'Flying', value: fmtHm(total), sub: '${flown.length} sorties', colors: Tiles.sky),
                GameTile(icon: Icons.view_in_ar, title: 'Simulator', value: fmtHm(sum(d.sims, (s) => s.total)), colors: Tiles.grape),
                GameTile(icon: Icons.public, title: 'Distance', value: '${NumberFormat('#,##0').format(dist.totalNm.round())} NM', sub: '${(dist.totalNm / 21600).toStringAsFixed(2)} x around the Earth', colors: Tiles.mint),
                GameTile(icon: Icons.emoji_events, title: 'Achievements', value: '$earned / $possible', sub: 'Streak now $current day${current == 1 ? '' : 's'}, best $best', colors: Tiles.sunset),
              ]),
              for (final g in groups.entries)
                _card(g.key, [for (final a in g.value) _achRow(context, a)],
                    accent: const [C.orange, C.pink, C.lime, C.violet, C.cyan, C.teal, C.green, C.amber][groups.keys.toList().indexOf(g.key) % 8],
                    icon: g.key == 'Distance and places' ? Icons.public : (g.key == 'Custom hours' ? Icons.tune : Icons.emoji_events_outlined)),
              _card('Nautical miles flown', [
                Text('${nf.format(dist.totalNm.round())} NM', style: bigStyle(context, size: 34, color: Theme.of(context).colorScheme.primary)),
                Text('${(dist.totalNm / 21600).toStringAsFixed(2)} times around the Earth'),
                const SizedBox(height: 8),
                Text('Legs between two airfields: ${dist.legs.length}'),
                if (dist.legs.isNotEmpty) Text('Average leg: ${nf.format((dist.totalNm / dist.legs.length).round())} NM'),
                if (dist.circuits > 0) Text('Local sorties (same take-off and landing airfield): ${dist.circuits}'),
                if (dist.sortiesNoRoute > 0)
                  Text('${dist.sortiesNoRoute} sortie(s) not counted: take-off or landing airfield missing or not in the airport list', style: const TextStyle(fontSize: 11.5, color: C.amber)),
                const Text('Distance is the straight line between take-off and landing airfield, so the track actually flown is usually longer.', style: TextStyle(fontSize: 11.5)),
                if (topLegs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Caps('Longest legs'),
                  const SizedBox(height: 4),
                  for (final l in topLegs) Text('${l.from} - ${l.to}   ${nf.format(l.nm.round())} NM   (${dmy(l.date)}${l.aircraft.isEmpty ? '' : ', ${l.aircraft}'})', style: const TextStyle(fontSize: 12.5)),
                ],
                if (years.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Caps('By year'),
                  const SizedBox(height: 4),
                  for (final y in years.reversed.take(6))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(children: [
                        SizedBox(width: 44, child: Text('$y', style: const TextStyle(fontSize: 12))),
                        Expanded(child: HBar(maxYear == 0 ? 0 : dist.byYear[y]! / maxYear, C.cyan)),
                        SizedBox(width: 74, child: Text('${nf.format(dist.byYear[y]!.round())} NM', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
                      ]),
                    ),
                ],
                if (acs.length > 1) ...[
                  const SizedBox(height: 10),
                  const Caps('By aircraft'),
                  const SizedBox(height: 4),
                  for (final e in acs.take(6)) Text('${e.key.isEmpty ? '(no aircraft)' : e.key}:  ${nf.format(e.value.round())} NM', style: const TextStyle(fontSize: 12.5)),
                ],
              ], icon: Icons.public),
              if (d.xb.cols.isNotEmpty)
                _card('Custom hours', [
                  const Text('Separate hours. They are never added to the flying or simulator totals.', style: TextStyle(fontSize: 11.5)),
                  const SizedBox(height: 8),
                  for (final c in d.xb.cols) _customRow(context, d, c),
                ], icon: Icons.tune),
              _card('Recent flying', [
                for (final n in [7, 28, 90, 365]) Text('Last $n days:  ${last(n)}'),
              ], icon: Icons.history),
              _card('Records', [
                Text('Sorties logged: ${flown.length}'),
                Text('Longest sortie: ${fmtHm(longest)}'),
                Text('Day: ${fmtHm(sum(actual, (s) => s.day))}'),
                Text('Night: ${fmtHm(sum(actual, (s) => s.night))}'),
              ], icon: Icons.military_tech_outlined),
            ]);
          },
        ),
      );

  Widget _customRow(BuildContext context, _Data d, ExtraCol c) {
    final cur = d.currencies[c.currencyId];
    final st = cur == null ? null : evalCurrency(cur, d.credits[cur.id] ?? []);
    final fly = d.xb.total(c, d.flownActual, sim: false), sim = d.xb.total(c, d.sims, sim: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('Flying ${fmtHm(fly)}   |   Simulator ${fmtHm(sim)}', style: const TextStyle(fontSize: 12.5)),
            if (st != null) Text(st.expires == null ? 'Currency: not renewed yet' : 'Currency valid until ${dmy(st.expires!)}', style: const TextStyle(fontSize: 12)),
          ]),
        ),
        if (st != null) StatusChip(st.status),
      ]),
    );
  }
}
