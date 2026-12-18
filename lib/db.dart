import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'util.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'platform/fsx.dart';

const uuid = Uuid();

/// Counter columns, in the order of Sortie.v
const kCols = ['dual_day', 'dual_night', 'solo_day', 'solo_night', 'fp_day', 'fp_night', 'sp_day', 'sp_night'];

/// Fields of the actual logbook that can be switched on/off for the simulator logbook of an aircraft.
const kSimFields = <String, String>{
  'tail': 'Aircraft / tail number',
  'first': 'First pilot',
  'second': 'Second pilot',
  'profile': 'Sortie profile',
  'route': 'Route captain',
  'instr': 'Simulated / actual instrument',
  'approach': 'Approaches (ILS / IAP)',
  'runway': 'Runway landed',
  'airfield': 'Takeoff / landing airfield',
  'clearance': 'Clearance / currency update',
  'notes': 'Notes',
};
const kSimDefault = ['first', 'second', 'profile', 'route', 'instr', 'approach', 'clearance', 'notes'];

// ------------------------------------------------------------------ models

class Aircraft {
  String id, name, category, simType;
  bool multi, active;
  String? photo;
  List<String> simCols;
  Aircraft({
    required this.id,
    required this.name,
    this.category = '',
    this.multi = false,
    this.photo,
    this.active = true,
    this.simType = '',
    List<String>? simCols,
  }) : simCols = simCols ?? List.of(kSimDefault);
  String get engineLabel => multi ? 'Multi-engine' : 'Single-engine';
  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'engines': multi ? 'multi' : 'single',
        'photo': photo,
        'active': active ? 1 : 0,
        'sim_type': simType,
        'sim_cols': simCols.join(','),
      };
  factory Aircraft.fromMap(Map<String, Object?> m) {
    final sc = (m['sim_cols'] as String?);
    return Aircraft(
      id: m['id'] as String,
      name: m['name'] as String,
      category: (m['category'] as String?) ?? '',
      multi: m['engines'] == 'multi',
      photo: m['photo'] as String?,
      active: (m['active'] as int?) != 0,
      simType: (m['sim_type'] as String?) ?? '',
      simCols: sc == null || sc.isEmpty ? List.of(kSimDefault) : sc.split(','),
    );
  }
}

/// One sortie. v = [dualDay, dualNight, soloDay, soloNight, fpDay, fpNight, spDay, spNight] in minutes.
/// Duration = sum of v. routeCaptain / actInstr / simInstr are separate entries and are NOT in the duration.
/// kind 'opening' = hours brought forward from the paper logbook (set in the initial setup).
class Sortie {
  String id, aircraftId, aircraftName, aircraftNumber, firstPilot, secondPilot, profile, approaches, runway, toIcao, ldgIcao, notes, kind;
  bool sim, multi, draft;
  DateTime date;
  List<int> v;
  int routeCaptain, actInstr, simInstr, ils, iap;
  // duty and flight times (ms since epoch, UTC) that feed the fatigue meter; null = not entered
  int? dutyStart, takeoffAt, landingAt, dutyEnd;
  int? tzA, tzB; // clock zone (minutes from UTC) of take-off / of landing
  int? postFlight; // minutes, international sorties only
  bool intl, inflightRest, extAuth, authPost;
  int dutyRole, augPilots, augCso, gapMode;
  Sortie({
    required this.id,
    required this.sim,
    required this.date,
    required this.aircraftId,
    required this.aircraftName,
    required this.multi,
    List<int>? v,
    this.aircraftNumber = '',
    this.firstPilot = '',
    this.secondPilot = '',
    this.profile = '',
    this.routeCaptain = 0,
    this.actInstr = 0,
    this.simInstr = 0,
    this.ils = 0,
    this.iap = 0,
    this.approaches = '',
    this.runway = '',
    this.toIcao = '',
    this.ldgIcao = '',
    this.notes = '',
    this.kind = 'sortie',
    this.draft = false,
    this.dutyStart,
    this.takeoffAt,
    this.landingAt,
    this.dutyEnd,
    this.tzA,
    this.tzB,
    this.postFlight,
    this.intl = false,
    this.inflightRest = false,
    this.extAuth = false,
    this.authPost = false,
    this.dutyRole = 0,
    this.augPilots = 0,
    this.augCso = 0,
    this.gapMode = 0,
  }) : v = v ?? List.filled(8, 0);

  bool get opening => kind == 'opening';
  bool get hasTimes => takeoffAt != null && landingAt != null;
  int get total => v.fold(0, (a, b) => a + b);
  int get day => v[0] + v[2] + v[4] + v[6];
  int get night => v[1] + v[3] + v[5] + v[7];

  Map<String, Object?> toMap() => {
        'id': id,
        'sim': sim ? 1 : 0,
        'date': ymd(date),
        'aircraft_id': aircraftId,
        'aircraft_name': aircraftName,
        'multi': multi ? 1 : 0,
        'aircraft_number': aircraftNumber,
        'first_pilot': firstPilot,
        'second_pilot': secondPilot,
        'profile': profile,
        for (var i = 0; i < 8; i++) kCols[i]: v[i],
        'route_captain': routeCaptain,
        'act_instr': actInstr,
        'sim_instr': simInstr,
        'ils': ils,
        'iap': iap,
        'approaches': approaches,
        'runway': runway,
        'to_icao': toIcao,
        'ldg_icao': ldgIcao,
        'notes': notes,
        'kind': kind,
        'draft': draft ? 1 : 0,
        'created': DateTime.now().millisecondsSinceEpoch,
        'duty_start': dutyStart,
        'takeoff_at': takeoffAt,
        'landing_at': landingAt,
        'duty_end': dutyEnd,
        'tz_a': tzA,
        'tz_b': tzB,
        'post_flight': postFlight,
        'intl': intl ? 1 : 0,
        'inflight_rest': inflightRest ? 1 : 0,
        'ext_auth': extAuth ? 1 : 0,
        'auth_post': authPost ? 1 : 0,
        'duty_role': dutyRole,
        'aug_pilots': augPilots,
        'aug_cso': augCso,
        'gap_mode': gapMode,
      };

  factory Sortie.fromMap(Map<String, Object?> m) {
    int n(String k) => (m[k] as int?) ?? 0;
    String s(String k) => (m[k] as String?) ?? '';
    return Sortie(
      id: s('id'),
      sim: n('sim') == 1,
      date: DateTime.tryParse(s('date')) ?? DateTime.now(),
      aircraftId: s('aircraft_id'),
      aircraftName: s('aircraft_name'),
      multi: n('multi') == 1,
      v: [for (final c in kCols) n(c)],
      aircraftNumber: s('aircraft_number'),
      firstPilot: s('first_pilot'),
      secondPilot: s('second_pilot'),
      profile: s('profile'),
      routeCaptain: n('route_captain'),
      actInstr: n('act_instr'),
      simInstr: n('sim_instr'),
      ils: n('ils'),
      iap: n('iap'),
      approaches: s('approaches'),
      runway: s('runway'),
      toIcao: s('to_icao'),
      ldgIcao: s('ldg_icao'),
      notes: s('notes'),
      kind: s('kind').isEmpty ? 'sortie' : s('kind'),
      draft: n('draft') == 1,
      dutyStart: m['duty_start'] as int?,
      takeoffAt: m['takeoff_at'] as int?,
      landingAt: m['landing_at'] as int?,
      dutyEnd: m['duty_end'] as int?,
      tzA: m['tz_a'] as int?,
      tzB: m['tz_b'] as int?,
      postFlight: m['post_flight'] as int?,
      intl: n('intl') == 1,
      inflightRest: n('inflight_rest') == 1,
      extAuth: n('ext_auth') == 1,
      authPost: n('auth_post') == 1,
      dutyRole: n('duty_role'),
      augPilots: n('aug_pilots'),
      augCso: n('aug_cso'),
      gapMode: n('gap_mode'),
    );
  }
}

class Currency {
  String id, name, source, category, remindTime;
  int validityDays, required, remindDays;
  Currency({
    required this.id,
    required this.name,
    this.validityDays = 90,
    this.required = 1,
    this.source = 'either',
    this.category = '',
    this.remindDays = 5,
    this.remindTime = '09:00',
  });
  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'validity_days': validityDays,
        'required': required,
        'source': source,
        'category': category,
        'remind_days': remindDays,
        'remind_time': remindTime,
      };
  factory Currency.fromMap(Map<String, Object?> m) => Currency(
        id: m['id'] as String,
        name: m['name'] as String,
        validityDays: (m['validity_days'] as int?) ?? 90,
        required: (m['required'] as int?) ?? 1,
        source: (m['source'] as String?) ?? 'either',
        category: (m['category'] as String?) ?? '',
        remindDays: (m['remind_days'] as int?) ?? 5,
        remindTime: (m['remind_time'] as String?) ?? '09:00',
      );
  String get sourceLabel => source == 'actual' ? 'Actual flying' : source == 'simulator' ? 'Simulator' : 'Actual or simulator';
}

class CurrencyState {
  final DateTime? lastRenewed, expires;
  final String status; // Active, Expiring Soon, Expired, Not renewed
  final int? daysLeft;
  final int progress; // sorties counted towards the next renewal
  final List<DateTime> renewals;
  CurrencyState(this.lastRenewed, this.expires, this.status, this.daysLeft, this.progress, this.renewals);
}

/// Every credit row is one qualifying sortie (or a manual renewal). When the count reaches
/// `required`, the currency is renewed on that date and the count restarts.
CurrencyState evalCurrency(Currency c, List<Map<String, Object?>> credits) {
  final rows = [...credits]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
  final need = c.required < 1 ? 1 : c.required;
  var run = 0;
  final ren = <DateTime>[];
  for (final r in rows) {
    run++;
    if ((r['manual'] as int?) == 1 || run >= need) {
      ren.add(DateTime.parse(r['date'] as String));
      run = 0;
    }
  }
  final last = ren.isEmpty ? null : ren.last;
  final exp = last?.add(Duration(days: c.validityDays));
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  String st = 'Not renewed';
  int? left;
  if (exp != null) {
    left = exp.difference(today).inDays;
    st = left < 0 ? 'Expired' : (left <= c.remindDays ? 'Expiring Soon' : 'Active');
  }
  return CurrencyState(last, exp, st, left, run, ren);
}

/// Clearance levels a pilot can hold for each currency.
const kLevels = <String, String>{'none': 'Not set', 'eligible': 'Eligible', 'copilot': 'Cleared copilot', 'captain': 'Cleared captain', 'noteligible': 'Not eligible'};

/// A currency marked "Not eligible" is hidden everywhere except the Clearance page.
bool hiddenLevel(String? level) => level == 'noteligible';

/// A clearance is only valid while its currency is valid.
String clearanceStatus(String level, CurrencyState s) {
  if (level == 'none') return 'Not set';
  if (level == 'noteligible') return 'Not eligible';
  if (s.status == 'Expired' || s.status == 'Not renewed') return 'Expired';
  return s.status; // Active or Expiring Soon
}

class Stats {
  int n = 0, nActual = 0, nSim = 0, actual = 0, sim = 0, day = 0, night = 0;
  int rc = 0, act = 0, simInstr = 0;
  List<int> v = List.filled(8, 0); // actual flying only
  DateTime? last;
  Stats.of(Iterable<Sortie> l) {
    for (final s in l) {
      if (s.draft) continue;
      if (!s.opening) n++;
      if (s.sim) {
        sim += s.total;
        if (!s.opening) nSim++;
      } else {
        actual += s.total;
        day += s.day;
        night += s.night;
        rc += s.routeCaptain;
        act += s.actInstr;
        simInstr += s.simInstr;
        for (var i = 0; i < 8; i++) {
          v[i] += s.v[i];
        }
        if (!s.opening) nActual++;
      }
      if (!s.opening && (last == null || s.date.isAfter(last!))) last = s.date;
    }
  }
}

/// Extra hours that may be counted towards a requirement (notes: simulator hours,
/// co-pilot hours ...). [pct] % of the hours of [metric] ([src] = actual / sim) are credited,
/// limited to [cap] (0 = no limit): either hours (minutes) or, when [capPct], a % of the requirement.
class CatCredit {
  String metric, src;
  int pct, cap;
  bool capPct;
  CatCredit({this.metric = 'pilot', this.src = 'sim', this.pct = 100, this.cap = 0, this.capPct = true});
  Map<String, Object?> toJson() => {'m': metric, 'src': src, 'pct': pct, 'cap': cap, 'capPct': capPct ? 1 : 0};
  factory CatCredit.fromJson(Map<String, dynamic> j) => CatCredit(
        metric: (j['m'] as String?) ?? 'pilot',
        src: (j['src'] as String?) ?? 'sim',
        pct: (j['pct'] as num?)?.toInt() ?? 100,
        cap: (j['cap'] as num?)?.toInt() ?? 0,
        capPct: ((j['capPct'] as num?) ?? 1) != 0,
      );
}

class CatRule {
  String id, cat, title, metric, aircraftCat, aircraftId, source, mode;
  int months, target, grp;
  List<CatCredit> credits;
  CatRule({
    required this.id,
    required this.cat,
    this.title = '',
    this.metric = 'total',
    this.aircraftCat = '',
    this.aircraftId = '',
    this.source = 'actual',
    this.mode = 'must',
    this.months = 0,
    this.target = 0,
    this.grp = 0,
    List<CatCredit>? credits,
  }) : credits = credits ?? [];
  bool get isCount => metricInfo(metric)?.count ?? false;
  Map<String, Object?> toMap() => {
        'id': id,
        'cat': cat,
        'title': title,
        'metric': metric,
        'aircraft_cat': aircraftCat,
        'aircraft_id': aircraftId,
        'source': source,
        'mode': mode,
        'months': months,
        'target': target,
        'grp': grp,
        'credits': credits.isEmpty ? '' : jsonEncode(credits.map((e) => e.toJson()).toList()),
      };
  factory CatRule.fromMap(Map<String, Object?> m) {
    var metric = (m['metric'] as String?) ?? 'total';
    var source = (m['source'] as String?) ?? 'actual';
    if (source.isEmpty) source = 'actual';
    if (metric == 'sim_total') {
      // older versions: "Simulator hours"
      metric = 'total';
      source = 'sim';
    }
    final credits = <CatCredit>[];
    final raw = (m['credits'] as String?) ?? '';
    if (raw.isNotEmpty) {
      try {
        for (final e in jsonDecode(raw) as List) {
          credits.add(CatCredit.fromJson(Map<String, dynamic>.from(e as Map)));
        }
      } catch (_) {}
    }
    final mode = (m['mode'] as String?) ?? 'must';
    return CatRule(
      id: m['id'] as String,
      cat: (m['cat'] as String?) ?? '',
      title: (m['title'] as String?) ?? '',
      metric: metric,
      aircraftCat: (m['aircraft_cat'] as String?) ?? '',
      aircraftId: (m['aircraft_id'] as String?) ?? '',
      source: source,
      mode: mode == 'opt' ? 'opt' : 'must',
      months: (m['months'] as int?) ?? 0,
      target: (m['target'] as int?) ?? 0,
      grp: (m['grp'] as int?) ?? 0,
      credits: credits,
    );
  }
}

/// "Any [need] of these rules" - a set of alternative requirements.
class CatSet {
  String id, cat, title;
  int need;
  List<String> ruleIds;
  CatSet({required this.id, required this.cat, this.title = '', this.need = 1, List<String>? ruleIds}) : ruleIds = ruleIds ?? [];
  Map<String, Object?> toMap() => {'id': id, 'cat': cat, 'title': title, 'need': need, 'rule_ids': ruleIds.join(',')};
  factory CatSet.fromMap(Map<String, Object?> m) {
    final ids = ((m['rule_ids'] as String?) ?? '').split(',').where((e) => e.isNotEmpty).toList();
    final n = (m['need'] as int?) ?? 1;
    return CatSet(id: m['id'] as String, cat: (m['cat'] as String?) ?? '', title: (m['title'] as String?) ?? '', need: n < 1 ? 1 : n, ruleIds: ids);
  }
}

class MetricInfo {
  final String label;
  final bool count;
  const MetricInfo(this.label, {this.count = false});
}

/// Everything a CAT IR requirement can count (the requirements table: first pilot / second pilot / dual,
/// day / night, instrument flying, route captain, approaches ...).
const kMetrics = <String, MetricInfo>{
  'total': MetricInfo('Total flying hours'),
  'pilot': MetricInfo('First pilot - day + night'),
  'pilot_day': MetricInfo('First pilot - day'),
  'pilot_night': MetricInfo('First pilot - night'),
  'copilot': MetricInfo('Second pilot (co-pilot) - day + night'),
  'copilot_day': MetricInfo('Second pilot - day'),
  'copilot_night': MetricInfo('Second pilot - night'),
  'dual': MetricInfo('Dual - day + night'),
  'dual_day': MetricInfo('Dual - day'),
  'dual_night': MetricInfo('Dual - night'),
  'day': MetricInfo('All day hours'),
  'night': MetricInfo('All night hours'),
  'actual_instr': MetricInfo('Actual instrument flying (actual IF)'),
  'sim_instr': MetricInfo('Simulated instrument flying (simulated IF)'),
  'route': MetricInfo('Route captain hours'),
  'ils': MetricInfo('ILS approaches', count: true),
  'iap': MetricInfo('Other IAP approaches', count: true),
  'sorties': MetricInfo('Number of sorties', count: true),
};

/// Custom hour columns as CAT IR metrics ('x:<column id>'); filled by [refreshExtraMetrics].
final Map<String, MetricInfo> kExtraMetrics = {};

/// Label and kind of any metric, built in or a custom column.
MetricInfo? metricInfo(String key) => kMetrics[key] ?? kExtraMetrics[key];

/// Every metric a requirement can use: built-in ones, then the custom columns.
Map<String, MetricInfo> allMetrics() => {...kMetrics, ...kExtraMetrics};

Future<void> refreshExtraMetrics() async {
  kExtraMetrics.clear();
  for (final r in await Db.i.db.query('extra_cols', orderBy: 'name COLLATE NOCASE')) {
    kExtraMetrics['x:${r['id']}'] = MetricInfo('Custom: ${r['name']}');
  }
}

/// Where the hours come from.
const kSources = <String, String>{'actual': 'Actual aircraft', 'sim': 'Simulator', 'both': 'Aircraft + simulator'};

class UnitPilot {
  String pid, name, rank, catIr, data;
  int scanned;
  UnitPilot(this.pid, this.name, this.rank, this.catIr, this.scanned, this.data);
}

// ---------------------------------------------------------------- database

class Db {
  Db._();
  static final Db i = Db._();
  late Database db;
  Database? apt;
  String? uid;
  String? _path;

  static const _schema = [
    '''CREATE TABLE profile(id INTEGER PRIMARY KEY, name TEXT, rank TEXT, join_date TEXT, cat_ir TEXT, photo TEXT,
       med_date TEXT, aeb_exam_date TEXT, aeb_date TEXT, optram_date TEXT, crm_date TEXT, setup_done INTEGER DEFAULT 0, active_aircraft TEXT)''',
    'CREATE TABLE rank_history(id INTEGER PRIMARY KEY AUTOINCREMENT, rank TEXT, effective TEXT)',
    "CREATE TABLE aircraft(id TEXT PRIMARY KEY, name TEXT, category TEXT, engines TEXT, photo TEXT, active INTEGER DEFAULT 1, sim_type TEXT DEFAULT '', sim_cols TEXT DEFAULT '')",
    'CREATE TABLE tails(id TEXT PRIMARY KEY, aircraft_id TEXT, number TEXT)',
    '''CREATE TABLE sorties(id TEXT PRIMARY KEY, sim INTEGER, date TEXT, aircraft_id TEXT, aircraft_name TEXT, multi INTEGER,
       aircraft_number TEXT, first_pilot TEXT, second_pilot TEXT, profile TEXT,
       dual_day INTEGER, dual_night INTEGER, solo_day INTEGER, solo_night INTEGER,
       fp_day INTEGER, fp_night INTEGER, sp_day INTEGER, sp_night INTEGER,
       route_captain INTEGER, act_instr INTEGER, sim_instr INTEGER, ils INTEGER DEFAULT 0, iap INTEGER DEFAULT 0,
       approaches TEXT, runway TEXT, to_icao TEXT, ldg_icao TEXT, notes TEXT,
       kind TEXT DEFAULT 'sortie', draft INTEGER DEFAULT 0, created INTEGER,
       duty_start INTEGER, takeoff_at INTEGER, landing_at INTEGER, duty_end INTEGER, tz_a INTEGER, tz_b INTEGER, post_flight INTEGER,
       intl INTEGER DEFAULT 0, inflight_rest INTEGER DEFAULT 0, ext_auth INTEGER DEFAULT 0, auth_post INTEGER DEFAULT 0,
       duty_role INTEGER DEFAULT 0, aug_pilots INTEGER DEFAULT 0, aug_cso INTEGER DEFAULT 0, gap_mode INTEGER DEFAULT 0)''',
    'CREATE TABLE currencies(id TEXT PRIMARY KEY, name TEXT, validity_days INTEGER, required INTEGER, source TEXT, category TEXT, remind_days INTEGER, remind_time TEXT)',
    'CREATE TABLE currency_credits(id INTEGER PRIMARY KEY AUTOINCREMENT, currency_id TEXT, sortie_id TEXT, date TEXT, manual INTEGER, note TEXT)',
    'CREATE TABLE clearances(currency_id TEXT PRIMARY KEY, level TEXT)',
    "CREATE TABLE cat_rules(id TEXT PRIMARY KEY, cat TEXT, title TEXT, metric TEXT, aircraft_cat TEXT, months INTEGER, target INTEGER, grp INTEGER, aircraft_id TEXT DEFAULT '', source TEXT DEFAULT 'actual', mode TEXT DEFAULT 'must', credits TEXT DEFAULT '')",
    'CREATE TABLE cat_sets(id TEXT PRIMARY KEY, cat TEXT, title TEXT, need INTEGER, rule_ids TEXT)',
    'CREATE TABLE unit_pilots(pid TEXT PRIMARY KEY, name TEXT, rank TEXT, cat_ir TEXT, scanned INTEGER, data TEXT)',
  ];

  static Future<String> pathFor(String userId) async => p.join(await getDatabasesPath(), 'elb_$userId.db');
  String get path => _path ?? '';

  /// Opens the database of one pilot account (and the shared airport list).
  Future<void> openUser(String userId) async {
    await closeUser();
    final pa = await pathFor(userId);
    db = await openDatabase(pa, version: 3, onCreate: (d, v) async {
      for (final s in _schema) {
        await d.execute(s);
      }
    }, onUpgrade: (d, from, to) async {
      if (from < 2) {
        for (final q in const [
          'ALTER TABLE profile ADD COLUMN active_aircraft TEXT',
          "ALTER TABLE cat_rules ADD COLUMN aircraft_id TEXT DEFAULT ''",
          "ALTER TABLE cat_rules ADD COLUMN source TEXT DEFAULT 'actual'",
          "ALTER TABLE cat_rules ADD COLUMN mode TEXT DEFAULT 'must'",
          "ALTER TABLE cat_rules ADD COLUMN credits TEXT DEFAULT ''",
          'CREATE TABLE IF NOT EXISTS cat_sets(id TEXT PRIMARY KEY, cat TEXT, title TEXT, need INTEGER, rule_ids TEXT)',
        ]) {
          try {
            await d.execute(q);
          } catch (_) {}
        }
        await _migrateGroups(d);
      }
      if (from < 3) {
        for (final q in const [
          'ALTER TABLE sorties ADD COLUMN duty_start INTEGER',
          'ALTER TABLE sorties ADD COLUMN takeoff_at INTEGER',
          'ALTER TABLE sorties ADD COLUMN landing_at INTEGER',
          'ALTER TABLE sorties ADD COLUMN duty_end INTEGER',
          'ALTER TABLE sorties ADD COLUMN tz_a INTEGER',
          'ALTER TABLE sorties ADD COLUMN tz_b INTEGER',
          'ALTER TABLE sorties ADD COLUMN post_flight INTEGER',
          'ALTER TABLE sorties ADD COLUMN intl INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN inflight_rest INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN ext_auth INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN auth_post INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN duty_role INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN aug_pilots INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN aug_cso INTEGER DEFAULT 0',
          'ALTER TABLE sorties ADD COLUMN gap_mode INTEGER DEFAULT 0',
        ]) {
          try {
            await d.execute(q);
          } catch (_) {}
        }
      }
    });
    await db.execute('CREATE TABLE IF NOT EXISTS extra_cols(id TEXT PRIMARY KEY, name TEXT, currency_id TEXT, open_act INTEGER, open_sim INTEGER)');
    await db.execute('CREATE TABLE IF NOT EXISTS extra_vals(sortie_id TEXT, col_id TEXT, minutes INTEGER, PRIMARY KEY(sortie_id, col_id))');
    await db.execute('CREATE TABLE IF NOT EXISTS extra_open(col_id TEXT, aircraft_id TEXT, sim INTEGER, minutes INTEGER, PRIMARY KEY(col_id, aircraft_id, sim))');
    _path = pa;
    uid = userId;
    final r = await db.query('profile', where: 'id = 1');
    if (r.isEmpty) await db.insert('profile', {'id': 1, 'name': '', 'setup_done': 0});
    await _openAirports();
  }

  Future<void> closeUser() async {
    if (uid != null) {
      try {
        await db.close();
      } catch (_) {}
    }
    uid = null;
    _path = null;
  }

  /// Paths of the photo files (pilot profile + aircraft) of the pilot whose database is open.
  Future<List<String>> photoFiles() async {
    final out = <String>[];
    if (uid == null) return out;
    for (final table in const ['profile', 'aircraft']) {
      try {
        for (final r in await db.query(table, columns: ['photo'])) {
          final v = r['photo'] as String?;
          if (v != null && v.isNotEmpty) out.add(v);
        }
      } catch (_) {}
    }
    return out;
  }

  /// Deletes the pilot's database and its SQLite side files (journal / wal / shm).
  Future<void> deleteUserFile(String userId) async {
    final base = await pathFor(userId);
    if (kIsWeb) {
      try {
        await fsDeleteDb(base);
      } catch (_) {}
      return;
    }
    for (final suffix in const ['', '-journal', '-wal', '-shm']) {
      try {
        await fsDelete('$base$suffix');
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------- airports (shared by all pilots)

  Future<void> _openAirports() async {
    if (apt != null) return;
    final pa = p.join(await getDatabasesPath(), 'elb_airports.db');
    final a = await openDatabase(pa, version: 1, onCreate: (d, v) async {
      await d.execute('CREATE TABLE airports(icao TEXT PRIMARY KEY, iata TEXT, name TEXT, lat REAL, lon REAL, country TEXT)');
    });
    apt = a;
    final txt = await rootBundle.loadString('assets/airports.csv');
    final prefs = await SharedPreferences.getInstance();
    final have = Sqflite.firstIntValue(await a.rawQuery('SELECT COUNT(*) FROM airports')) ?? 0;
    if (have > 0 && prefs.getString('apt_sig') == '${txt.length}') return;
    final rows = await compute(parseCsv, txt);
    await a.transaction((t) async {
      await t.delete('airports');
      final b = t.batch();
      for (var i = 1; i < rows.length; i++) {
        final r = rows[i];
        if (r.length < 6 || r[0].isEmpty) continue;
        b.insert('airports', {'icao': r[0], 'name': r[1], 'lat': double.tryParse(r[2]) ?? 0, 'lon': double.tryParse(r[3]) ?? 0, 'country': r[4], 'iata': r[5]},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await b.commit(noResult: true);
    });
    await prefs.setString('apt_sig', '${txt.length}');
  }

  Future<List<Map<String, Object?>>> searchAirports(String q) async {
    q = q.trim().toUpperCase();
    final a = apt;
    if (q.length < 2 || a == null) return [];
    return a.query('airports', where: 'icao LIKE ? OR iata = ? OR UPPER(name) LIKE ?', whereArgs: ['$q%', q, '%$q%'], orderBy: 'icao', limit: 12);
  }

  Future<Map<String, Object?>?> airport(String icao) async {
    final a = apt;
    if (a == null) return null;
    final r = await a.query('airports', where: 'icao = ?', whereArgs: [icao.toUpperCase()], limit: 1);
    return r.isEmpty ? null : r.first;
  }

  // ---------------------------------------------------------- profile

  Future<Map<String, Object?>> profile() async {
    final r = await db.query('profile', where: 'id = 1');
    return r.isEmpty ? <String, Object?>{} : Map<String, Object?>.of(r.first);
  }

  Future<void> saveProfile(Map<String, Object?> m) async {
    final cur = await profile();
    await db.insert('profile', {...cur, ...m, 'id': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> rankHistory() => db.query('rank_history', orderBy: 'effective DESC, id DESC');
  Future<void> addRank(String rank, DateTime d) => db.insert('rank_history', {'rank': rank, 'effective': ymd(d)});

  // ---------------------------------------------------------- aircraft + tail numbers

  Future<List<Aircraft>> aircraft() async => (await db.query('aircraft', orderBy: 'name COLLATE NOCASE')).map(Aircraft.fromMap).toList();
  Future<void> saveAircraft(Aircraft a) => db.insert('aircraft', a.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  /// The aircraft the pilot is flying at present (used by the Excel summary and as the default in new sorties).
  Future<String?> activeAircraftId() async {
    final id = (await profile())['active_aircraft'] as String?;
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> setActiveAircraft(String? id) => saveProfile({'active_aircraft': id ?? ''});

  Future<List<String>> categories() async =>
      (await db.rawQuery("SELECT DISTINCT category FROM aircraft WHERE category != '' ORDER BY category")).map((r) => r['category'] as String).toList();

  Future<List<String>> tails(String aircraftId) async =>
      (await db.query('tails', where: 'aircraft_id = ?', whereArgs: [aircraftId], orderBy: 'number COLLATE NOCASE')).map((r) => r['number'] as String).toList();

  Future<void> setTails(String aircraftId, List<String> numbers) async {
    await db.transaction((t) async {
      await t.delete('tails', where: 'aircraft_id = ?', whereArgs: [aircraftId]);
      for (final n in numbers.toSet()) {
        if (n.trim().isEmpty) continue;
        await t.insert('tails', {'id': uuid.v4(), 'aircraft_id': aircraftId, 'number': n.trim()});
      }
    });
  }

  Future<void> addTailIfNew(String aircraftId, String number) async {
    final n = number.trim();
    if (aircraftId.isEmpty || n.isEmpty) return;
    final r = await db.query('tails', where: 'aircraft_id = ? AND number = ? COLLATE NOCASE', whereArgs: [aircraftId, n], limit: 1);
    if (r.isEmpty) await db.insert('tails', {'id': uuid.v4(), 'aircraft_id': aircraftId, 'number': n});
  }

  /// Names typed earlier as first / second pilot, for the search-as-you-type fields.
  Future<List<String>> pilotNames() async {
    final r = await db.rawQuery(
        "SELECT name FROM (SELECT first_pilot AS name FROM sorties UNION SELECT second_pilot AS name FROM sorties) WHERE name IS NOT NULL AND name != '' ORDER BY name COLLATE NOCASE");
    return r.map((e) => e['name'] as String).toList();
  }

  // ---------------------------------------------------------- sorties

  /// Drafts and opening balances are returned too; callers decide (Stats ignores drafts).
  Future<List<Sortie>> sorties({bool? sim, String? from, String? to, String? aircraftId, bool withOpening = true, bool withDrafts = true}) async {
    final w = <String>[];
    final a = <Object?>[];
    if (sim != null) {
      w.add('sim = ?');
      a.add(sim ? 1 : 0);
    }
    if (from != null) {
      w.add('date >= ?');
      a.add(from);
    }
    if (to != null) {
      w.add('date <= ?');
      a.add(to);
    }
    if (aircraftId != null) {
      w.add('aircraft_id = ?');
      a.add(aircraftId);
    }
    if (!withOpening) w.add("COALESCE(kind,'sortie') != 'opening'");
    if (!withDrafts) w.add('COALESCE(draft,0) = 0');
    final r = await db.query('sorties', where: w.isEmpty ? null : w.join(' AND '), whereArgs: a, orderBy: 'date DESC, created DESC');
    return r.map(Sortie.fromMap).toList();
  }

  Future<void> saveSortie(Sortie s, List<String> currencyIds) async {
    await db.transaction((t) async {
      await t.insert('sorties', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await t.delete('currency_credits', where: 'sortie_id = ?', whereArgs: [s.id]);
      if (!s.draft) {
        for (final c in currencyIds) {
          await t.insert('currency_credits', {'currency_id': c, 'sortie_id': s.id, 'date': ymd(s.date), 'manual': 0, 'note': ''});
        }
      }
    });
  }

  /// Auto-save of an unfinished sortie: keeps the entry, does not touch currencies.
  Future<void> saveDraft(Sortie s) async {
    s.draft = true;
    await db.insert('sorties', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteSortie(String id) async {
    await db.transaction((t) async {
      await t.delete('currency_credits', where: 'sortie_id = ?', whereArgs: [id]);
      await t.delete('extra_vals', where: 'sortie_id = ?', whereArgs: [id]);
      await t.delete('sorties', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Opening balance (hours brought forward) for one aircraft, actual or simulator.
  Future<Sortie?> opening(String aircraftId, bool sim) async {
    final r = await db.query('sorties', where: 'id = ?', whereArgs: ['open_${aircraftId}_${sim ? 1 : 0}'], limit: 1);
    return r.isEmpty ? null : Sortie.fromMap(r.first);
  }

  Future<void> saveOpening(Sortie s) => db.insert('sorties', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------------------------------------------------------- currencies + clearances

  Future<List<Currency>> currencies() async => (await db.query('currencies', orderBy: 'name COLLATE NOCASE')).map(Currency.fromMap).toList();
  Future<void> saveCurrency(Currency c) => db.insert('currencies', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> deleteCurrency(String id) async {
    await db.delete('currency_credits', where: 'currency_id = ?', whereArgs: [id]);
    await db.delete('clearances', where: 'currency_id = ?', whereArgs: [id]);
    await db.delete('currencies', where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<String, List<Map<String, Object?>>>> allCredits() async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final r in await db.query('currency_credits')) {
      out.putIfAbsent(r['currency_id'] as String, () => []).add(r);
    }
    return out;
  }

  Future<List<Map<String, Object?>>> creditRows(String currencyId) =>
      db.query('currency_credits', where: 'currency_id = ?', whereArgs: [currencyId], orderBy: 'date DESC, id DESC');

  Future<Set<String>> creditsForSortie(String sortieId) async =>
      (await db.query('currency_credits', where: 'sortie_id = ?', whereArgs: [sortieId])).map((r) => r['currency_id'] as String).toSet();

  Future<void> addManualRenewal(String currencyId, DateTime d, String note) =>
      db.insert('currency_credits', {'currency_id': currencyId, 'sortie_id': null, 'date': ymd(d), 'manual': 1, 'note': note});

  Future<void> deleteCreditRow(int id) => db.delete('currency_credits', where: 'id = ?', whereArgs: [id]);

  /// Initial-setup status of a currency: the last renewal date entered by the pilot (null clears it).
  Future<void> setInitialRenewal(String currencyId, DateTime? d) async {
    await db.delete('currency_credits', where: "currency_id = ? AND manual = 1 AND note = 'Initial status'", whereArgs: [currencyId]);
    if (d != null) await addManualRenewal(currencyId, d, 'Initial status');
  }

  Future<DateTime?> initialRenewal(String currencyId) async {
    final r = await db.query('currency_credits', where: "currency_id = ? AND manual = 1 AND note = 'Initial status'", whereArgs: [currencyId], limit: 1);
    return r.isEmpty ? null : DateTime.tryParse(r.first['date'] as String);
  }

  Future<Map<String, String>> clearances() async => {for (final r in await db.query('clearances')) r['currency_id'] as String: (r['level'] as String?) ?? 'none'};

  Future<void> setClearance(String currencyId, String level) async {
    if (level == 'none') {
      await db.delete('clearances', where: 'currency_id = ?', whereArgs: [currencyId]);
    } else {
      await db.insert('clearances', {'currency_id': currencyId, 'level': level}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ---------------------------------------------------------- CAT IR rules

  Future<List<CatRule>> catRules([String? cat]) async =>
      (await db.query('cat_rules', where: cat == null ? null : 'cat = ?', whereArgs: cat == null ? null : [cat], orderBy: 'cat, grp, title')).map(CatRule.fromMap).toList();
  Future<void> saveCatRule(CatRule r) => db.insert('cat_rules', r.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> deleteCatRule(String id) async {
    await db.delete('cat_rules', where: 'id = ?', whereArgs: [id]);
    for (final st in await catSets()) {
      if (!st.ruleIds.contains(id)) continue;
      st.ruleIds.remove(id);
      if (st.ruleIds.length < 2) {
        await deleteCatSet(st.id);
      } else {
        if (st.need > st.ruleIds.length) st.need = st.ruleIds.length;
        await saveCatSet(st);
      }
    }
  }

  Future<List<CatSet>> catSets([String? cat]) async =>
      (await db.query('cat_sets', where: cat == null ? null : 'cat = ?', whereArgs: cat == null ? null : [cat], orderBy: 'cat, title')).map(CatSet.fromMap).toList();
  Future<void> saveCatSet(CatSet s) => db.insert('cat_sets', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> deleteCatSet(String id) => db.delete('cat_sets', where: 'id = ?', whereArgs: [id]);

  /// Older versions had one "any one of these" group per category (grp = 1). Turns it into a set.
  static Future<void> _migrateGroups(DatabaseExecutor d) async {
    final rows = await d.query('cat_rules', where: 'grp > 0');
    if (rows.isEmpty) return;
    final byCat = <String, List<String>>{};
    for (final r in rows) {
      byCat.putIfAbsent((r['cat'] as String?) ?? '', () => []).add(r['id'] as String);
    }
    for (final e in byCat.entries) {
      await d.insert('cat_sets', {'id': uuid.v4(), 'cat': e.key, 'title': 'Any one of these', 'need': 1, 'rule_ids': e.value.join(',')});
    }
    await d.rawUpdate('UPDATE cat_rules SET grp = 0 WHERE grp > 0');
  }

  // ---------------------------------------------------------- unit pilots (scanned from other phones)

  Future<List<UnitPilot>> unitPilots() async => (await db.query('unit_pilots', orderBy: 'name COLLATE NOCASE'))
      .map((r) => UnitPilot(r['pid'] as String, (r['name'] as String?) ?? '', (r['rank'] as String?) ?? '', (r['cat_ir'] as String?) ?? '', (r['scanned'] as int?) ?? 0,
          (r['data'] as String?) ?? '{}'))
      .toList();

  Future<void> saveUnitPilot(UnitPilot u) => db.insert('unit_pilots', {'pid': u.pid, 'name': u.name, 'rank': u.rank, 'cat_ir': u.catIr, 'scanned': u.scanned, 'data': u.data},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteUnitPilot(String pid) => db.delete('unit_pilots', where: 'pid = ?', whereArgs: [pid]);

  // ---------------------------------------------------------- backup / restore (merge)

  /// Writes a consistent copy of the open database to a temporary file and returns its path.
  Future<String> backupCopy(String fileName) async {
    final tmp = p.join(fsTempDir(), fileName);
    if (kIsWeb) {
      // Close and reopen so that everything is written to the browser database before it is read.
      final id = uid;
      if (id == null) throw StateError('No pilot is open');
      await closeUser();
      try {
        await fsWrite(tmp, await fsReadDb(await pathFor(id)));
      } finally {
        await openUser(id);
      }
      return tmp;
    }
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
    } catch (_) {}
    await fsWrite(tmp, await fsRead(path));
    return tmp;
  }

  /// Merges another E logbook (or older FLIGHTLOG) database file into the open one.
  /// Nothing is overwritten: rows that already exist are kept, new rows are added.
  /// Returns the number of rows added.
  Future<int> mergeFrom(String srcPath) async {
    final src = await openDatabase(srcPath, readOnly: true);
    var added = 0;
    try {
      Future<bool> has(String t) async => (await src.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name = ?", [t])).isNotEmpty;
      Future<Set<String>> cols(Database d, String t) async => (await d.rawQuery('PRAGMA table_info($t)')).map((r) => r['name'] as String).toSet();

      for (final t in const ['aircraft', 'tails', 'sorties', 'currencies', 'clearances', 'cat_rules', 'cat_sets', 'unit_pilots', 'extra_cols', 'extra_vals', 'extra_open']) {
        if (!await has(t)) continue;
        final use = (await cols(src, t)).intersection(await cols(db, t)).toList();
        if (use.isEmpty) continue;
        final rows = await src.query(t, columns: use);
        for (final r in rows) {
          final n = await db.insert(t, Map<String, Object?>.of(r), conflictAlgorithm: ConflictAlgorithm.ignore);
          if (n > 0) added++;
        }
      }
      await _migrateGroups(db);
      if (await has('currency_credits')) {
        for (final r in await src.query('currency_credits')) {
          final ex = await db.query('currency_credits',
              where: "currency_id = ? AND date = ? AND COALESCE(manual,0) = ? AND COALESCE(sortie_id,'') = ?",
              whereArgs: [r['currency_id'], r['date'], r['manual'] ?? 0, r['sortie_id'] ?? ''],
              limit: 1);
          if (ex.isEmpty) {
            await db.insert('currency_credits',
                {'currency_id': r['currency_id'], 'sortie_id': r['sortie_id'], 'date': r['date'], 'manual': r['manual'] ?? 0, 'note': r['note'] ?? ''});
            added++;
          }
        }
      }
      if (await has('rank_history')) {
        for (final r in await src.query('rank_history')) {
          final ex = await db.query('rank_history', where: 'rank = ? AND effective = ?', whereArgs: [r['rank'], r['effective']], limit: 1);
          if (ex.isEmpty) {
            await db.insert('rank_history', {'rank': r['rank'], 'effective': r['effective']});
            added++;
          }
        }
      }
      if (await has('profile')) {
        final pr = await src.query('profile', limit: 1);
        if (pr.isNotEmpty) {
          final dc = await cols(db, 'profile');
          final cur = await profile();
          final fill = <String, Object?>{};
          for (final e in pr.first.entries) {
            if (e.key == 'id' || !dc.contains(e.key) || e.value == null || '${e.value}'.isEmpty) continue;
            final have = cur[e.key];
            if (have != null && '$have'.isNotEmpty && e.key != 'setup_done') continue;
            if (e.key == 'photo' && !fsExistsSync('${e.value}')) continue;
            if (e.key == 'setup_done' && have == 1) continue;
            fill[e.key] = e.value;
          }
          if (fill.isNotEmpty) await saveProfile(fill);
        }
      }
    } finally {
      await src.close();
    }
    return added;
  }
}
