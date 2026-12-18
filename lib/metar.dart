import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'airports_screen.dart' show kTileLight, kTileDark;
import 'db.dart';
import 'theme.dart';
import 'widgets.dart';
import 'platform/net.dart';

/// Aviation weather: METAR, TAF and runway information for any airfield, typed by ICAO code,
/// plus an interactive map of live METAR stations. Data comes from the public NOAA Aviation Weather Center
/// data API (aviationweather.gov). Nothing about the pilot or the logbook is sent.

const _base = 'https://aviationweather.gov/api/data';
const _ua = 'e-logbook (aviation weather viewer)';

// ------------------------------------------------------------------ network

/// Returns the body, '' when the server has no data (HTTP 204), or null when the request failed.
Future<String?> _get(String url, {int seconds = 20}) async {
  final r = await netGet(url, headers: {'User-Agent': _ua}, timeout: Duration(seconds: seconds));
  if (r == null) return null;
  if (r.status == 204) return '';
  if (r.status != 200) return null;
  return r.text;
}

/// Decoded JSON list, [] for "no data", null for a failed request.
Future<List<dynamic>?> _getList(String url) async {
  final b = await _get(url);
  if (b == null) return null;
  if (b.trim().isEmpty) return [];
  try {
    final j = jsonDecode(b);
    if (j is List) return j;
    if (j is Map && j['data'] is List) return j['data'] as List;
    return [];
  } catch (_) {
    return null;
  }
}

// ------------------------------------------------------------------ lenient JSON helpers

double? _d(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll('+', '').trim());
  return null;
}

int? _i(Object? v) => _d(v)?.round();

DateTime? _t(Object? v) {
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000, isUtc: true);
  if (v is String && v.isNotEmpty) {
    final n = int.tryParse(v);
    if (n != null) return DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true);
    final s = v.replaceFirst(' ', 'T');
    return DateTime.tryParse(s.endsWith('Z') || s.contains('+') ? s : '${s}Z')?.toUtc();
  }
  return null;
}

String _s(Object? v) => v == null ? '' : v.toString();

// ------------------------------------------------------------------ models

class Cloud {
  final String cover;
  final int? base; // feet above the aerodrome
  final String type; // CB / TCU when reported
  const Cloud(this.cover, this.base, [this.type = '']);
  bool get isCeiling => cover == 'BKN' || cover == 'OVC' || cover == 'OVX' || cover == 'VV';
}

List<Cloud> _clouds(Object? v) {
  final out = <Cloud>[];
  if (v is List) {
    for (final c in v) {
      if (c is Map) out.add(Cloud(_s(c['cover']).toUpperCase(), _i(c['base']), _s(c['type']).toUpperCase()));
    }
  }
  return out;
}

class Metar {
  final String icao, name, raw, type, wx, visText, cat;
  final DateTime? obs;
  final double? temp, dew, visSm, qnh, slp, lat, lon, elevM, wspd, wgst;
  final Object? wdir; // degrees or "VRB"
  final List<Cloud> clouds;
  Metar({
    required this.icao,
    required this.name,
    required this.raw,
    required this.type,
    required this.wx,
    required this.visText,
    required this.cat,
    required this.obs,
    required this.temp,
    required this.dew,
    required this.visSm,
    required this.qnh,
    required this.slp,
    required this.lat,
    required this.lon,
    required this.elevM,
    required this.wspd,
    required this.wgst,
    required this.wdir,
    required this.clouds,
  });

  factory Metar.fromJson(Map j) {
    var q = _d(j['altim']);
    if (q != null && q < 100) q = q * 33.8639; // some feeds give inches of mercury
    final vis = j['visib'];
    return Metar(
      icao: _s(j['icaoId'] ?? j['station_id']).toUpperCase(),
      name: _s(j['name']),
      raw: _s(j['rawOb'] ?? j['raw_text']).trim(),
      type: _s(j['metarType']).toUpperCase(),
      wx: _s(j['wxString']).trim(),
      visText: _s(vis),
      cat: _s(j['fltCat']).toUpperCase(),
      obs: _t(j['obsTime']) ?? _t(j['reportTime']),
      temp: _d(j['temp']),
      dew: _d(j['dewp']),
      visSm: _d(vis),
      qnh: q,
      slp: _d(j['slp']),
      lat: _d(j['lat']),
      lon: _d(j['lon']),
      elevM: _d(j['elev']),
      wspd: _d(j['wspd']),
      wgst: _d(j['wgst']),
      wdir: j['wdir'],
      clouds: _clouds(j['clouds']),
    );
  }

  int? get ceilingFt {
    int? c;
    for (final k in clouds) {
      if (k.isCeiling && k.base != null && (c == null || k.base! < c)) c = k.base;
    }
    return c;
  }

  double? get wdirDeg => wdir is num ? (wdir as num).toDouble() : double.tryParse(_s(wdir));
  bool get variable => _s(wdir).toUpperCase() == 'VRB';
  String get category => cat.isNotEmpty ? cat : flightCat(visSm, ceilingFt) ?? '';
}

class TafPeriod {
  final String change, fromTo;
  final int? prob;
  final Object? wdir;
  final double? wspd, wgst, visSm;
  final String wx, visText, wshear, icing, turb;
  final List<Cloud> clouds;
  final DateTime? from, to;
  TafPeriod({
    required this.change,
    required this.fromTo,
    required this.prob,
    required this.wdir,
    required this.wspd,
    required this.wgst,
    required this.visSm,
    required this.visText,
    required this.wx,
    required this.wshear,
    required this.icing,
    required this.turb,
    required this.clouds,
    required this.from,
    required this.to,
  });

  int? get ceilingFt {
    int? c;
    for (final k in clouds) {
      if (k.isCeiling && k.base != null && (c == null || k.base! < c)) c = k.base;
    }
    return c;
  }
}

class Taf {
  final String icao, name, raw, remarks;
  final DateTime? issued, from, to;
  final List<TafPeriod> periods;
  Taf({required this.icao, required this.name, required this.raw, required this.remarks, required this.issued, required this.from, required this.to, required this.periods});

  factory Taf.fromJson(Map j) {
    final ps = <TafPeriod>[];
    final f = j['fcsts'];
    if (f is List) {
      for (final p in f) {
        if (p is! Map) continue;
        String ice = '', turb = '';
        final ic = p['icgTurb'];
        if (ic is List) {
          for (final e in ic) {
            if (e is Map) {
              final t = _s(e['var'] ?? e['type']).toLowerCase();
              final txt = '${_s(e['intensity'])} ${_s(e['minAlt'])}-${_s(e['maxAlt'])} ft'.trim();
              if (t.contains('ic')) {
                ice += (ice.isEmpty ? '' : '; ') + txt;
              } else if (t.contains('tu')) {
                turb += (turb.isEmpty ? '' : '; ') + txt;
              }
            }
          }
        }
        var ws = '';
        if (p['wshearHgt'] != null) ws = '${_s(p['wshearHgt'])} ft: ${_s(p['wshearDir'])}° / ${_s(p['wshearSpd'])} kt';
        ps.add(TafPeriod(
          change: _s(p['fcstChange']).toUpperCase(),
          fromTo: '',
          prob: _i(p['probability']),
          wdir: p['wdir'],
          wspd: _d(p['wspd']),
          wgst: _d(p['wgst']),
          visSm: _d(p['visib']),
          visText: _s(p['visib']),
          wx: _s(p['wxString']).trim(),
          wshear: ws,
          icing: ice,
          turb: turb,
          clouds: _clouds(p['clouds']),
          from: _t(p['timeFrom']),
          to: _t(p['timeTo']),
        ));
      }
    }
    return Taf(
      icao: _s(j['icaoId']).toUpperCase(),
      name: _s(j['name']),
      raw: _s(j['rawTAF'] ?? j['raw_text']).trim(),
      remarks: _s(j['remarks']),
      issued: _t(j['issueTime']) ?? _t(j['bulletinTime']),
      from: _t(j['validTimeFrom']),
      to: _t(j['validTimeTo']),
      periods: ps,
    );
  }
}

class Runway {
  final String id, surface;
  final double? lengthFt, widthFt;
  Runway(this.id, this.surface, this.lengthFt, this.widthFt);
}

class AptInfo {
  final String icao, iata, name, country, state, type, freqs;
  final double? lat, lon, elevM;
  final double? magVar; // degrees, east positive
  final String magVarText;
  final List<Runway> runways;
  AptInfo({
    required this.icao,
    required this.iata,
    required this.name,
    required this.country,
    required this.state,
    required this.type,
    required this.freqs,
    required this.lat,
    required this.lon,
    required this.elevM,
    required this.magVar,
    required this.magVarText,
    required this.runways,
  });

  factory AptInfo.fromJson(Map j) {
    final rws = <Runway>[];
    final r = j['runways'];
    if (r is List) {
      for (final e in r) {
        if (e is! Map) continue;
        final id = _s(e['id'] ?? e['ident'] ?? e['name']).trim();
        if (id.isEmpty) continue;
        double? len, wid;
        final dim = _s(e['dimension']);
        final m = RegExp(r'(\d+(?:\.\d+)?)\s*[xX]\s*(\d+(?:\.\d+)?)').firstMatch(dim);
        if (m != null) {
          len = double.tryParse(m[1]!);
          wid = double.tryParse(m[2]!);
        } else {
          len = _d(e['length']);
          wid = _d(e['width']);
        }
        rws.add(Runway(id, _s(e['surface']), len, wid));
      }
    }
    final mv = _s(j['magdec']).trim();
    double? mag;
    final mm = RegExp(r'^(-?\d+(?:\.\d+)?)\s*([EWew]?)$').firstMatch(mv);
    if (mm != null) {
      mag = double.tryParse(mm[1]!);
      if (mag != null && mm[2]!.toUpperCase() == 'W') mag = -mag.abs();
    }
    return AptInfo(
      icao: _s(j['icaoId']).toUpperCase(),
      iata: _s(j['iataId']),
      name: _s(j['name']),
      country: _s(j['country']),
      state: _s(j['state']),
      type: _s(j['type']),
      freqs: _s(j['freqs']),
      lat: _d(j['lat']),
      lon: _d(j['lon']),
      elevM: _d(j['elev']),
      magVar: mag,
      magVarText: mv,
      runways: rws,
    );
  }
}

class WxStation {
  final String code;
  Metar? metar;
  List<Metar> history = [];
  Taf? taf;
  AptInfo? apt;
  double? lat, lon;
  String name = '';
  WxStation(this.code);
}

class WxOptions {
  bool metar, taf, runways;
  int hours;
  WxOptions({this.metar = true, this.taf = true, this.runways = true, this.hours = 0});
}

class WxResult {
  final Map<String, WxStation> stations;
  final bool netFail;
  WxResult(this.stations, this.netFail);
}

// ------------------------------------------------------------------ weather maths and decoding

String? flightCat(double? visSm, int? ceilingFt) {
  if (visSm == null && ceilingFt == null) return null;
  final v = visSm ?? 99, c = ceilingFt ?? 99999;
  if (v < 1 || c < 500) return 'LIFR';
  if (v < 3 || c < 1000) return 'IFR';
  if (v <= 5 || c <= 3000) return 'MVFR';
  return 'VFR';
}

Color catColor(String c) {
  switch (c) {
    case 'VFR':
      return const Color(0xFF2ECC71);
    case 'MVFR':
      return const Color(0xFF4C7DFF);
    case 'IFR':
      return const Color(0xFFFF4D4D);
    case 'LIFR':
      return const Color(0xFFD946EF);
  }
  return Colors.grey;
}

const _wxCodes = {
  'MI': 'shallow', 'PR': 'partial', 'BC': 'patches of', 'DR': 'low drifting', 'BL': 'blowing', 'SH': 'showers of', 'TS': 'thunderstorm with', 'FZ': 'freezing',
  'DZ': 'drizzle', 'RA': 'rain', 'SN': 'snow', 'SG': 'snow grains', 'IC': 'ice crystals', 'PL': 'ice pellets', 'GR': 'hail', 'GS': 'small hail',
  'UP': 'unknown precipitation', 'BR': 'mist', 'FG': 'fog', 'FU': 'smoke', 'VA': 'volcanic ash', 'DU': 'dust', 'SA': 'sand', 'HZ': 'haze',
  'PO': 'dust whirls', 'SQ': 'squalls', 'FC': 'funnel cloud / tornado', 'SS': 'sandstorm', 'DS': 'duststorm',
};

String decodeWx(String wx) {
  if (wx.trim().isEmpty) return '';
  final out = <String>[];
  for (var tok in wx.trim().split(RegExp(r'\s+'))) {
    var pre = '';
    if (tok.startsWith('-')) {
      pre = 'light ';
      tok = tok.substring(1);
    } else if (tok.startsWith('+')) {
      pre = 'heavy ';
      tok = tok.substring(1);
    }
    var vc = '';
    if (tok.startsWith('VC')) {
      vc = ' in the vicinity';
      tok = tok.substring(2);
    }
    final parts = <String>[];
    for (var k = 0; k + 2 <= tok.length; k += 2) {
      parts.add(_wxCodes[tok.substring(k, k + 2)] ?? tok.substring(k, k + 2));
    }
    out.add('$pre${parts.join(' ')}$vc'.trim());
  }
  return out.join(', ');
}

String decodeClouds(List<Cloud> l) {
  if (l.isEmpty) return '';
  const names = {'SKC': 'sky clear', 'CLR': 'clear', 'NSC': 'no significant cloud', 'NCD': 'no cloud detected', 'FEW': 'few', 'SCT': 'scattered', 'BKN': 'broken', 'OVC': 'overcast', 'OVX': 'sky obscured', 'VV': 'vertical visibility'};
  return l.map((c) {
    final n = names[c.cover] ?? c.cover;
    final t = c.type.isEmpty ? '' : ' ${c.type == 'CB' ? 'cumulonimbus' : c.type == 'TCU' ? 'towering cumulus' : c.type}';
    return c.base == null ? n : '$n$t at ${c.base} ft';
  }).join('\n');
}

String compass(double deg) {
  const p = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
  return p[((deg % 360) / 22.5).round() % 16];
}

String windText(Object? dir, double? spd, double? gst) {
  if (spd == null && dir == null) return '—';
  if ((spd ?? 0) == 0) return 'Calm';
  final d = dir is num ? dir.toInt().toString().padLeft(3, '0') : _s(dir);
  final g = gst != null && gst > 0 ? ', gusting ${gst.round()} kt' : '';
  final from = dir is num ? 'from $d° (${compass(dir.toDouble())})' : (_s(dir).toUpperCase() == 'VRB' ? 'variable' : 'from $d°');
  return '$from at ${spd!.round()} kt$g';
}

String visText(double? sm, String txt) {
  if (sm == null) return '—';
  final plus = txt.trim().endsWith('+');
  final km = sm * 1.609344;
  final m = sm * 1609.344;
  final metric = m >= 5000 ? '${plus ? '≥ ' : ''}${km.toStringAsFixed(km >= 10 ? 0 : 1)} km' : '${(m / 100).round() * 100} m';
  return '${plus ? '≥ ' : ''}${sm % 1 == 0 ? sm.toInt() : sm.toStringAsFixed(1)} SM  ($metric)';
}

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _two(int n) => n.toString().padLeft(2, '0');

String zTime(DateTime t) {
  final u = t.toUtc();
  return '${u.day} ${_mon[u.month - 1]} ${_two(u.hour)}${_two(u.minute)}Z';
}

String istTime(DateTime t) {
  final x = t.toUtc().add(const Duration(hours: 5, minutes: 30));
  return '${_two(x.hour)}:${_two(x.minute)} IST';
}

String age(DateTime t) {
  final m = DateTime.now().toUtc().difference(t.toUtc()).inMinutes;
  if (m < 1) return 'just now';
  if (m < 90) return '$m min ago';
  final h = m ~/ 60;
  return h < 48 ? '$h h ${m % 60} min ago' : '${h ~/ 24} days ago';
}

double _rad(double d) => d * math.pi / 180;

double distNm(double la1, double lo1, double la2, double lo2) {
  final h = math.pow(math.sin(_rad(la2 - la1) / 2), 2) + math.cos(_rad(la1)) * math.cos(_rad(la2)) * math.pow(math.sin(_rad(lo2 - lo1) / 2), 2);
  return 2 * 3440.065 * math.asin(math.min(1.0, math.sqrt(h)));
}

double bearing(double la1, double lo1, double la2, double lo2) {
  final y = math.sin(_rad(lo2 - lo1)) * math.cos(_rad(la2));
  final x = math.cos(_rad(la1)) * math.sin(_rad(la2)) - math.sin(_rad(la1)) * math.cos(_rad(la2)) * math.cos(_rad(lo2 - lo1));
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Runway end heading from its identifier (magnetic), e.g. "27R" -> 270.
({String ident, double hdg})? _rwyEnd(String s) {
  final m = RegExp(r'^(\d{1,2})([LRCW]?)$').firstMatch(s.trim().toUpperCase());
  if (m == null) return null;
  var n = int.parse(m[1]!);
  if (n == 0) n = 36;
  if (n > 36) return null;
  return (ident: s.trim().toUpperCase(), hdg: n * 10.0);
}

({double head, double cross, bool right}) windComp(double windFrom, double spd, double rwyTrue) {
  final a = _rad(windFrom - rwyTrue);
  final head = spd * math.cos(a);
  final cross = spd * math.sin(a); // positive: wind from the right
  return (head: head, cross: cross.abs(), right: cross > 0);
}

String _surface(String s) {
  const m = {'A': 'Asphalt', 'ASP': 'Asphalt', 'ASPH': 'Asphalt', 'C': 'Concrete', 'CON': 'Concrete', 'CONC': 'Concrete', 'T': 'Turf', 'TURF': 'Turf', 'G': 'Gravel', 'GRVL': 'Gravel', 'D': 'Dirt', 'DIRT': 'Dirt', 'W': 'Water', 'H': 'Hard surface', 'S': 'Soft surface', 'U': 'Unknown', 'GRS': 'Grass', 'GRASS': 'Grass', 'SAND': 'Sand'};
  return m[s.toUpperCase().trim()] ?? s;
}

// ------------------------------------------------------------------ fetching

/// Turns what the pilot typed (ICAO codes separated by space, comma, newline) into a clean list.
/// A 3-letter code is looked up as an IATA code in the bundled airport list.
Future<List<String>> parseCodes(String text) async {
  final out = <String>[];
  for (final t in text.toUpperCase().split(RegExp(r'[^A-Z0-9]+'))) {
    if (t.isEmpty) continue;
    var c = t;
    if (t.length == 3) {
      final r = await Db.i.searchAirports(t);
      final hit = r.where((x) => (x['iata'] as String?)?.toUpperCase() == t).toList();
      if (hit.isEmpty) continue;
      c = hit.first['icao'] as String;
    }
    if (c.length >= 3 && c.length <= 5 && !out.contains(c)) out.add(c);
  }
  return out.take(25).toList();
}

Future<WxResult> fetchWx(List<String> codes, WxOptions o) async {
  final ids = codes.join(',');
  final hrs = math.max(o.hours, 6); // look back far enough to always find the latest report
  final fm = o.metar ? _getList('$_base/metar?ids=$ids&format=json&hours=$hrs') : Future<List<dynamic>?>.value([]);
  final ft = o.taf ? _getList('$_base/taf?ids=$ids&format=json') : Future<List<dynamic>?>.value([]);
  final fa = o.runways ? _getList('$_base/airport?ids=$ids&format=json') : Future<List<dynamic>?>.value([]);
  final res = await Future.wait([fm, ft, fa]);
  final st = {for (final c in codes) c: WxStation(c)};
  final failed = [o.metar && res[0] == null, o.taf && res[1] == null, o.runways && res[2] == null];
  final netFail = failed.where((x) => x).length == [o.metar, o.taf, o.runways].where((x) => x).length;

  for (final e in res[0] ?? const []) {
    if (e is! Map) continue;
    final m = Metar.fromJson(e);
    st[m.icao]?.history.add(m);
  }
  for (final s in st.values) {
    s.history.sort((a, b) => (b.obs ?? DateTime(1970)).compareTo(a.obs ?? DateTime(1970)));
    if (s.history.isNotEmpty) s.metar = s.history.first;
    s.history = s.history.where((m) => m.obs == null || DateTime.now().toUtc().difference(m.obs!).inMinutes <= math.max(o.hours, 1) * 60 + 5).toList();
  }
  for (final e in res[1] ?? const []) {
    if (e is! Map) continue;
    final t = Taf.fromJson(e);
    final s = st[t.icao];
    if (s != null && (s.taf == null || (t.issued ?? DateTime(1970)).isAfter(s.taf!.issued ?? DateTime(1970)))) s.taf = t;
  }
  for (final e in res[2] ?? const []) {
    if (e is! Map) continue;
    final a = AptInfo.fromJson(e);
    final k = a.icao.isNotEmpty ? a.icao : _s(e['icaoId']).toUpperCase();
    if (st[k] != null) st[k]!.apt = a;
  }
  for (final s in st.values) {
    s.name = s.apt?.name.isNotEmpty == true ? s.apt!.name : (s.metar?.name ?? s.taf?.name ?? '');
    s.lat = s.apt?.lat ?? s.metar?.lat;
    s.lon = s.apt?.lon ?? s.metar?.lon;
    if (s.lat == null || s.lon == null) {
      final b = await Db.i.airport(s.code);
      if (b != null) {
        s.lat = (b['lat'] as num?)?.toDouble();
        s.lon = (b['lon'] as num?)?.toDouble();
        if (s.name.isEmpty) s.name = (b['name'] as String?) ?? '';
      }
    }
  }
  return WxResult(st, netFail);
}

/// All stations that currently report a METAR inside a box (latest report of each).
Future<List<Metar>?> fetchBox(double south, double west, double north, double east) async {
  double cl(double v) => v.clamp(-180.0, 180.0);
  final l = await _getList('$_base/metar?bbox=${south.clamp(-90.0, 90.0).toStringAsFixed(2)},${cl(west).toStringAsFixed(2)},${north.clamp(-90.0, 90.0).toStringAsFixed(2)},${cl(east).toStringAsFixed(2)}&format=json');
  if (l == null) return null;
  final by = <String, Metar>{};
  for (final e in l) {
    if (e is! Map) continue;
    final m = Metar.fromJson(e);
    if (m.icao.isEmpty || m.lat == null || m.lon == null) continue;
    final o = by[m.icao];
    if (o == null || (m.obs ?? DateTime(1970)).isAfter(o.obs ?? DateTime(1970))) by[m.icao] = m;
  }
  return by.values.toList();
}

/// Nearest station that has a METAR, searching a widening box around a point.
Future<(Metar, double, double)?> nearestMetar(double lat, double lon) async {
  for (final r in const [1.5, 3.0, 6.0]) {
    final l = await fetchBox(lat - r, lon - r, lat + r, lon + r);
    if (l == null) return null;
    if (l.isEmpty) continue;
    l.sort((a, b) => distNm(lat, lon, a.lat!, a.lon!).compareTo(distNm(lat, lon, b.lat!, b.lon!)));
    final m = l.first;
    return (m, distNm(lat, lon, m.lat!, m.lon!), bearing(lat, lon, m.lat!, m.lon!));
  }
  return null;
}

Future<Map<String, dynamic>?> currentWeatherAt(double lat, double lon) async {
  final b = await _get('https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon'
      '&current=temperature_2m,relative_humidity_2m,dew_point_2m,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m,cloud_cover,visibility,precipitation'
      '&wind_speed_unit=kn&timezone=UTC');
  if (b == null || b.isEmpty) return null;
  try {
    final j = jsonDecode(b);
    return j is Map<String, dynamic> ? j : null;
  } catch (_) {
    return null;
  }
}

// ------------------------------------------------------------------ small UI pieces

class _Kv extends StatelessWidget {
  final String k, v;
  final Color? color;
  const _Kv(this.k, this.v, {this.color});
  @override
  Widget build(BuildContext context) => v.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 96, child: Caps(k)),
            Expanded(child: Text(v, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color))),
          ]),
        );
}

class _CatChip extends StatelessWidget {
  final String cat;
  const _CatChip(this.cat);
  @override
  Widget build(BuildContext context) {
    if (cat.isEmpty) return const SizedBox.shrink();
    final c = catColor(cat);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .18), borderRadius: BorderRadius.circular(20), border: Border.all(color: c)),
      child: Text(cat, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: .8)),
    );
  }
}

class _Raw extends StatelessWidget {
  final String text;
  const _Raw(this.text);
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .25), borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.35))),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Copy',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              snack(context, 'Copied');
            },
          ),
        ]),
      );
}

String _timeLine(DateTime? t) => t == null ? '—' : '${zTime(t)}  |  ${istTime(t)}  (${age(t)})';

// ------------------------------------------------------------------ decoded METAR

class MetarView extends StatelessWidget {
  final Metar m;
  final AptInfo? apt;
  const MetarView(this.m, {super.key, this.apt});

  @override
  Widget build(BuildContext context) {
    final stale = m.obs != null && DateTime.now().toUtc().difference(m.obs!).inMinutes > 120;
    final ceil = m.ceilingFt;
    String temp = '—';
    if (m.temp != null) {
      temp = '${m.temp!.round()} °C';
      if (m.dew != null) {
        final spread = m.temp! - m.dew!;
        final rh = 100 * math.exp((17.625 * m.dew!) / (243.04 + m.dew!)) / math.exp((17.625 * m.temp!) / (243.04 + m.temp!));
        temp += '   |   dew point ${m.dew!.round()} °C   |   spread ${spread.round()}°   |   RH ~${rh.round()}%';
      }
    }
    String pa = '';
    final elevFt = (m.elevM ?? apt?.elevM) == null ? null : (m.elevM ?? apt!.elevM!) * 3.28084;
    if (elevFt != null && m.qnh != null) {
      final p = elevFt + (1013.25 - m.qnh!) * 27;
      pa = 'Pressure altitude ${p.round()} ft';
      if (m.temp != null) {
        final isa = 15 - 2 * p / 1000;
        pa += '   |   Density altitude ~${(p + 120 * (m.temp! - isa)).round()} ft';
      }
    }
    final trend = RegExp(r'\b(NOSIG|BECMG[^=]*|TEMPO[^=]*)').firstMatch(m.raw);
    final fogRisk = m.temp != null && m.dew != null && (m.temp! - m.dew!) <= 2;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Kv('OBSERVED', _timeLine(m.obs), color: stale ? C.amber : null),
      if (stale) const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('This report is more than 2 hours old.', style: TextStyle(color: C.amber, fontSize: 12))),
      _Kv('TYPE', [if (m.type.isNotEmpty) m.type, if (RegExp(r'\bCAVOK\b').hasMatch(m.raw)) 'CAVOK', if (RegExp(r'\bAUTO\b').hasMatch(m.raw)) 'automatic', if (RegExp(r'\bCOR\b').hasMatch(m.raw)) 'corrected'].join('  |  ')),
      _Kv('WIND', windText(m.wdir, m.wspd, m.wgst)),
      _Kv('VISIBILITY', visText(m.visSm, m.visText)),
      _Kv('WEATHER', decodeWx(m.wx).isEmpty ? (m.raw.isEmpty ? '' : 'None reported') : decodeWx(m.wx)),
      _Kv('CLOUDS', decodeClouds(m.clouds)),
      _Kv('CEILING', ceil == null ? (m.clouds.isEmpty ? '' : 'None (no broken or overcast layer)') : '$ceil ft'),
      _Kv('TEMPERATURE', temp, color: fogRisk ? C.amber : null),
      if (fogRisk) const Padding(padding: EdgeInsets.only(bottom: 2), child: Text('Temperature and dew point are close: fog or low cloud may form.', style: TextStyle(color: C.amber, fontSize: 12))),
      _Kv('QNH', m.qnh == null ? '' : '${m.qnh!.round()} hPa   |   ${(m.qnh! / 33.8639).toStringAsFixed(2)} inHg'),
      _Kv('SEA-LEVEL', m.slp == null ? '' : '${m.slp!.toStringAsFixed(1)} hPa'),
      _Kv('ALTITUDES', pa),
      _Kv('TREND', trend?[0] ?? ''),
      const SizedBox(height: 6),
      _Raw(m.raw),
    ]);
  }
}

// ------------------------------------------------------------------ decoded TAF

class TafView extends StatelessWidget {
  final Taf t;
  const TafView(this.t, {super.key});

  String _range(DateTime? a, DateTime? b) {
    if (a == null) return '';
    String hm(DateTime x) => '${_two(x.toUtc().hour)}${_two(x.toUtc().minute)}Z';
    final d = a.toUtc();
    final sameDay = b != null && b.toUtc().day == d.day;
    return '${d.day} ${_mon[d.month - 1]} ${hm(a)} to ${b == null ? '?' : (sameDay ? '' : '${b.toUtc().day} ${_mon[b.toUtc().month - 1]} ')}${b == null ? '' : hm(b)}'
        '   (${istTime(a)} – ${b == null ? '?' : istTime(b)})';
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Kv('ISSUED', _timeLine(t.issued)),
      _Kv('VALID', _range(t.from, t.to)),
      const SizedBox(height: 6),
      _Raw(t.raw),
      for (var i = 0; i < t.periods.length; i++) _period(context, t.periods[i], i),
      if (t.remarks.trim().isNotEmpty) _Kv('REMARKS', t.remarks),
    ]);
  }

  Widget _period(BuildContext context, TafPeriod p, int i) {
    var label = p.change.isEmpty ? (i == 0 ? 'BASE FORECAST' : 'FORECAST') : p.change;
    if (p.change == 'FM') label = 'FROM';
    if (p.change == 'BECMG') label = 'BECOMING';
    if (p.change == 'TEMPO') label = 'TEMPORARY';
    if (p.prob != null && p.prob! > 0) label = 'PROB${p.prob} ${p.change == 'TEMPO' ? 'TEMPORARY' : ''}'.trim();
    final cat = flightCat(p.visSm, p.ceilingFt);
    final col = cat == null ? Theme.of(context).colorScheme.primary : catColor(cat);
    final wx = decodeWx(p.wx);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: col.withValues(alpha: .55)), color: col.withValues(alpha: .07)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(label, style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: .8)),
          const Spacer(),
          if (cat != null) _CatChip(cat),
        ]),
        const SizedBox(height: 2),
        Text(_range(p.from, p.to), style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 4),
        _Kv('WIND', p.wspd == null && p.wdir == null ? '' : windText(p.wdir, p.wspd, p.wgst)),
        _Kv('VISIBILITY', p.visSm == null ? '' : visText(p.visSm, p.visText)),
        _Kv('WEATHER', wx),
        _Kv('CLOUDS', decodeClouds(p.clouds)),
        _Kv('WIND SHEAR', p.wshear),
        _Kv('ICING', p.icing),
        _Kv('TURBULENCE', p.turb),
      ]),
    );
  }
}

// ------------------------------------------------------------------ runways

class RunwayView extends StatelessWidget {
  final AptInfo? apt;
  final Metar? metar;
  const RunwayView({super.key, required this.apt, required this.metar});

  @override
  Widget build(BuildContext context) {
    final a = apt;
    if (a == null) return const Text('Runway data is not available for this airfield.', style: TextStyle(fontSize: 12.5));
    final m = metar;
    final canWind = m != null && !m.variable && m.wdirDeg != null && (m.wspd ?? 0) > 0;
    final mv = a.magVar ?? 0;
    // Best runway end = largest headwind
    String? best;
    double bestHead = -999;
    final rows = <Widget>[];
    for (final r in a.runways) {
      final ends = r.id.split('/').map(_rwyEnd).whereType<({String ident, double hdg})>().toList();
      final len = r.lengthFt == null ? '' : '${r.lengthFt!.round()} ft (${(r.lengthFt! * .3048).round()} m)';
      final wid = r.widthFt == null ? '' : ' × ${r.widthFt!.round()} ft (${(r.widthFt! * .3048).round()} m)';
      final comps = <String>[];
      for (final e in ends) {
        if (!canWind) continue;
        final w = m!;
        final c = windComp(w.wdirDeg!, w.wspd!, e.hdg + mv);
        final hw = c.head.round();
        final g = w.wgst != null && w.wgst! > 0 ? windComp(w.wdirDeg!, w.wgst!, e.hdg + mv) : null;
        comps.add('${e.ident}: ${hw >= 0 ? 'HW $hw' : 'TW ${-hw}'}  XW ${c.cross.round()}${c.cross < 0.5 ? '' : c.right ? 'R' : 'L'}'
            '${g == null ? '' : '  (gust ${g.head.round() >= 0 ? 'HW ${g.head.round()}' : 'TW ${-g.head.round()}'} XW ${g.cross.round()})'}');
        if (c.head > bestHead) {
          bestHead = c.head;
          best = e.ident;
        }
      }
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: .6))),
              child: Text(r.id, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .8)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text([if (len.isNotEmpty) '$len$wid', if (r.surface.isNotEmpty) _surface(r.surface)].join('   |   '), style: const TextStyle(fontSize: 12.5))),
          ]),
          if (ends.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: Text(ends.map((e) => '${e.ident} heading ${e.hdg.round().toString().padLeft(3, '0')}° M').join('   |   '), style: const TextStyle(fontSize: 11.5)),
            ),
          for (final c in comps) Padding(padding: const EdgeInsets.only(left: 2, top: 2), child: Text(c, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Kv('AIRFIELD', [a.name, if (a.iata.isNotEmpty) a.iata, [a.state, a.country].where((x) => x.isNotEmpty).join(', ')].where((x) => x.isNotEmpty).join('  |  ')),
      _Kv('ELEVATION', a.elevM == null ? '' : '${(a.elevM! * 3.28084).round()} ft  (${a.elevM!.round()} m)'),
      _Kv('POSITION', a.lat == null || a.lon == null ? '' : '${a.lat!.toStringAsFixed(4)}, ${a.lon!.toStringAsFixed(4)}'),
      _Kv('MAG VARIATION', a.magVarText),
      _Kv('TYPE', a.type),
      _Kv('FREQUENCIES', a.freqs.split(RegExp(r'[;\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).join('\n')),
      const SizedBox(height: 4),
      if (a.runways.isEmpty) const Text('No runway data for this airfield.', style: TextStyle(fontSize: 12.5)),
      ...rows,
      if (canWind && best != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Best runway for the reported wind: $best (headwind ${bestHead.round()} kt)', style: const TextStyle(color: C.green, fontWeight: FontWeight.w800, fontSize: 13)),
        )
      else if (m != null && m.variable)
        const Text('Wind is variable, so runway components cannot be worked out.', style: TextStyle(fontSize: 12, color: C.amber))
      else if (m != null && (m.wspd ?? 0) == 0)
        const Text('Wind is calm.', style: TextStyle(fontSize: 12)),
      if (canWind) const Padding(padding: EdgeInsets.only(top: 4), child: Text('HW = headwind, TW = tailwind, XW = crosswind from the left (L) or right (R). METAR wind is true; runway headings are corrected by the airfield magnetic variation when it is known. For planning only.', style: TextStyle(fontSize: 11))),
    ]);
  }
}

// ------------------------------------------------------------------ station card (what the pilot asked for)

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  final Color color;
  const _Section(this.title, this.child, this.color);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 4, height: 16, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 8),
            Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 12.5)),
          ]),
          const SizedBox(height: 6),
          child,
        ]),
      );
}

class WxStationCard extends StatefulWidget {
  final WxStation s;
  final WxOptions o;
  final bool compact; // inside the bottom sheet: no map button
  const WxStationCard(this.s, this.o, {super.key, this.compact = false});
  @override
  State<WxStationCard> createState() => _WxStationCardState();
}

class _WxStationCardState extends State<WxStationCard> {
  bool busy = false, nearestDone = false, wxDone = false;
  Metar? near;
  double nearNm = 0, nearBrg = 0;
  Map<String, dynamic>? cur;
  String? note;
  bool showHist = false;

  Future<void> _nearest() async {
    final s = widget.s;
    if (s.lat == null || s.lon == null) return;
    setState(() => busy = true);
    final r = await nearestMetar(s.lat!, s.lon!);
    if (!mounted) return;
    setState(() {
      busy = false;
      nearestDone = true;
      if (r == null) {
        note = 'Could not reach the weather server or no station was found nearby.';
      } else {
        near = r.$1;
        nearNm = r.$2;
        nearBrg = r.$3;
        note = null;
      }
    });
  }

  Future<void> _current() async {
    final s = widget.s;
    if (s.lat == null || s.lon == null) return;
    setState(() => busy = true);
    final r = await currentWeatherAt(s.lat!, s.lon!);
    if (!mounted) return;
    setState(() {
      busy = false;
      wxDone = true;
      cur = r;
      note = r == null
          ? (lastNetError ?? 'Request failed; no further details available.')
          : null;
    });
  }

  Widget _noMetar() {
    final s = widget.s;
    final hasPos = s.lat != null && s.lon != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('No METAR is available for ${s.code} right now. Many airfields do not issue one.', style: const TextStyle(fontSize: 13)),
      if (hasPos) ...[
        const SizedBox(height: 6),
        const Text('Would you like to see the weather from somewhere close instead?', style: TextStyle(fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          OutlinedButton.icon(onPressed: busy ? null : _nearest, icon: const Icon(Icons.near_me, size: 18), label: const Text('Nearest airport METAR')),
          OutlinedButton.icon(onPressed: busy ? null : _current, icon: const Icon(Icons.cloud_queue, size: 18), label: const Text('Current weather here')),
        ]),
      ] else
        const Text('The position of this airfield is unknown, so nearby weather cannot be found.', style: TextStyle(fontSize: 12, color: C.amber)),
      if (busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
      if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note!, style: const TextStyle(color: C.amber, fontSize: 12))),
      if (near != null) ...[
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: C.amber.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
          child: Text(
              'Nearest METAR: ${near!.icao}${near!.name.isEmpty ? '' : '  ${near!.name}'}\n${nearNm.round()} NM ${compass(nearBrg)} of ${s.code} (bearing ${nearBrg.round()}°). It may differ from the weather at ${s.code}.',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 6),
        MetarView(near!),
      ],
      if (wxDone && cur == null) const Text('Could not get the current weather for this place.', style: TextStyle(color: C.amber, fontSize: 12)),
      if (cur != null) _currentView(cur!),
    ]);
  }

  Widget _currentView(Map<String, dynamic> j) {
    final c = j['current'];
    if (c is! Map) return const SizedBox.shrink();
    String f(String k, String u, {int d = 0}) => c[k] is num ? '${(c[k] as num).toStringAsFixed(d)} $u' : '—';
    final vis = c['visibility'] is num ? (c['visibility'] as num) / 1000 : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('MODEL WEATHER AT THIS POSITION (not an airport report)', style: TextStyle(color: C.amber, fontWeight: FontWeight.w800, fontSize: 11.5)),
        _Kv('TIME', '${_s(c['time']).replaceFirst('T', ' ')} UTC'),
        _Kv('WIND', c['wind_speed_10m'] is num ? windText(c['wind_direction_10m'], (c['wind_speed_10m'] as num).toDouble(), (c['wind_gusts_10m'] as num?)?.toDouble()) : ''),
        _Kv('VISIBILITY', vis == null ? '' : '${vis.toStringAsFixed(1)} km'),
        _Kv('CLOUD COVER', f('cloud_cover', '%')),
        _Kv('TEMPERATURE', '${f('temperature_2m', '°C', d: 1)}   |   dew point ${f('dew_point_2m', '°C', d: 1)}   |   RH ${f('relative_humidity_2m', '%')}'),
        _Kv('PRESSURE', f('pressure_msl', 'hPa')),
        _Kv('RAIN', f('precipitation', 'mm', d: 1)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, o = widget.o;
    final m = s.metar;
    final cat = m?.category ?? '';
    final accent = cat.isEmpty ? C.cyan : catColor(cat);
    return Panel(
      accent: accent,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: accent.withValues(alpha: .7)), color: accent.withValues(alpha: .12)),
            child: Text(s.code, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: accent)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(s.name.isEmpty ? 'Airfield ${s.code}' : s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          _CatChip(cat),
        ]),
        if (!widget.compact && s.lat != null && s.lon != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Show on weather map'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WxMapScreen(center: LatLng(s.lat!, s.lon!), zoom: 8))),
            ),
          ),
        if (o.metar)
          _Section(
            'METAR',
            m == null ? _noMetar() : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MetarView(m, apt: s.apt),
              if (s.history.length > 1)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextButton.icon(
                    onPressed: () => setState(() => showHist = !showHist),
                    icon: Icon(showHist ? Icons.expand_less : Icons.history),
                    label: Text(showHist ? 'Hide earlier reports' : 'Earlier reports (${s.history.length - 1})'),
                  ),
                  if (showHist)
                    for (final h in s.history.skip(1))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text(h.obs == null ? '' : '${zTime(h.obs!)}  |  ${istTime(h.obs!)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            _CatChip(h.category),
                          ]),
                          _Raw(h.raw),
                        ]),
                      ),
                ]),
            ]),
            C.cyan,
          ),
        if (o.taf)
          _Section(
            'TAF',
            s.taf == null ? const Text('No TAF is issued for this airfield (or none is current).', style: TextStyle(fontSize: 13)) : TafView(s.taf!),
            C.violet,
          ),
        if (o.runways) _Section('RUNWAYS AND WIND', RunwayView(apt: s.apt, metar: m ?? near), C.green),
      ]),
    );
  }
}

// ------------------------------------------------------------------ METAR / TAF screen

class AirportWxScreen extends StatefulWidget {
  final String initialCodes;
  final bool metar, taf, runways;
  const AirportWxScreen({super.key, this.initialCodes = '', this.metar = true, this.taf = true, this.runways = true});
  @override
  State<AirportWxScreen> createState() => _AirportWxScreenState();
}

class _AirportWxScreenState extends State<AirportWxScreen> {
  final ctl = TextEditingController();
  late WxOptions o = WxOptions(metar: widget.metar, taf: widget.taf, runways: widget.runways, hours: 0);
  List<String> recent = [];
  WxResult? res;
  List<String> asked = [];
  bool loading = false;
  String? msg;
  final key = GlobalKey();

  static const _hours = {0: 'Latest', 3: '3 h', 6: '6 h', 12: '12 h', 24: '24 h'};

  @override
  void initState() {
    super.initState();
    ctl.text = widget.initialCodes;
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => recent = p.getStringList('wx_recent') ?? []);
    });
    if (widget.initialCodes.trim().isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  void _add(String code) {
    final cur = ctl.text.trim();
    if (cur.toUpperCase().split(RegExp(r'[^A-Z0-9]+')).contains(code)) return;
    ctl.text = cur.isEmpty ? code : '$cur $code';
    ctl.selection = TextSelection.collapsed(offset: ctl.text.length);
    setState(() {});
  }

  Future<void> _mine() async {
    final rows = await Db.i.sorties(sim: false, withOpening: false, withDrafts: false);
    final n = <String, int>{};
    for (final s in rows) {
      for (final c in [s.toIcao, s.ldgIcao]) {
        final k = c.trim().toUpperCase();
        if (k.length == 4) n[k] = (n[k] ?? 0) + 1;
      }
    }
    final top = n.keys.toList()..sort((a, b) => n[b]!.compareTo(n[a]!));
    if (!mounted) return;
    if (top.isEmpty) {
      snack(context, 'No airfields in your flying logbook yet');
      return;
    }
    ctl.text = top.take(8).join(' ');
    setState(() {});
  }

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    final codes = await parseCodes(ctl.text);
    if (!mounted) return;
    if (codes.isEmpty) {
      setState(() => msg = 'Type one or more ICAO codes, for example  VIDP VIAG VABB');
      return;
    }
    if (!o.metar && !o.taf && !o.runways) {
      setState(() => msg = 'Choose at least one of METAR, TAF or Runways');
      return;
    }
    setState(() {
      loading = true;
      msg = null;
      asked = codes;
    });
    final r = await fetchWx(codes, o);
    final p = await SharedPreferences.getInstance();
    final rec = [...codes, ...recent.where((x) => !codes.contains(x))].take(14).toList();
    await p.setStringList('wx_recent', rec);
    if (!mounted) return;
    setState(() {
      res = r;
      recent = rec;
      loading = false;
      msg = r.netFail ? 'Could not reach the weather server. Check your internet and try again.' : null;
    });
  }

  Widget _overview(WxResult r) {
    final rows = <Widget>[];
    for (final c in asked) {
      final m = r.stations[c]?.metar;
      final cat = m?.category ?? '';
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: cat.isEmpty ? Colors.grey : catColor(cat))),
          const SizedBox(width: 8),
          SizedBox(width: 50, child: Text(c, style: const TextStyle(fontWeight: FontWeight.w800))),
          Expanded(
            child: Text(
              m == null
                  ? 'no METAR'
                  : '${windText(m.wdir, m.wspd, m.wgst).replaceAll(RegExp(r' \(.*?\)'), '')}  |  ${m.visSm == null ? '' : visText(m.visSm, m.visText).split('(').last.replaceAll(')', '')}  |  ${m.temp?.round() ?? '-'}/${m.dew?.round() ?? '-'}°  |  ${m.qnh?.round() ?? '-'} hPa  |  ${m.obs == null ? '' : '${_two(m.obs!.toUtc().hour)}${_two(m.obs!.toUtc().minute)}Z'}',
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ]),
      ));
    }
    return Panel(accent: C.cyan, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Caps('SUMMARY'), const SizedBox(height: 4), ...rows]));
  }

  @override
  Widget build(BuildContext context) {
    final r = res;
    return HudPage(
      appBar: AppBar(
        title: const Text('METAR / TAF'),
        actions: [
          IconButton(tooltip: 'Weather map', icon: const Icon(Icons.map), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WxMapScreen()))),
          if (asked.isNotEmpty) IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: loading ? null : _go),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        Panel(
          accent: C.cyan,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: ctl,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              enableSuggestions: false,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _go(),
              decoration: dec('Airport ICAO codes', hint: 'VIDP VIAG VABB (space or comma between codes)', suffix: IconButton(icon: const Icon(Icons.search), onPressed: _go)),
            ),
            const SizedBox(height: 8),
            const Caps('WHAT TO SHOW'),
            Wrap(spacing: 8, children: [
              FilterChip(label: const Text('METAR'), selected: o.metar, onSelected: (v) => setState(() => o.metar = v)),
              FilterChip(label: const Text('TAF'), selected: o.taf, onSelected: (v) => setState(() => o.taf = v)),
              FilterChip(label: const Text('Runways'), selected: o.runways, onSelected: (v) => setState(() => o.runways = v)),
            ]),
            if (o.metar) ...[
              const SizedBox(height: 4),
              const Caps('METAR HISTORY'),
              Wrap(spacing: 8, children: [
                for (final e in _hours.entries) ChoiceChip(label: Text(e.value), selected: o.hours == e.key, onSelected: (_) => setState(() => o.hours = e.key)),
              ]),
            ],
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              ActionChip(avatar: const Icon(Icons.flight_land, size: 16), label: const Text('My airfields'), onPressed: _mine),
              for (final c in recent.take(10)) ActionChip(label: Text(c), onPressed: () => _add(c)),
              if (recent.isNotEmpty)
                ActionChip(
                  avatar: const Icon(Icons.close, size: 16),
                  label: const Text('Clear list'),
                  onPressed: () async {
                    (await SharedPreferences.getInstance()).remove('wx_recent');
                    if (mounted) setState(() => recent = []);
                  },
                ),
            ]),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: loading ? null : _go, icon: const Icon(Icons.cloud_download), label: const Text('GET WEATHER'))),
          ]),
        ),
        if (loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (msg != null) Panel(accent: C.amber, child: Text(msg!, style: const TextStyle(fontSize: 13))),
        if (!loading && r != null && !r.netFail) ...[
          if (asked.length > 1 && o.metar) _overview(r),
          for (final c in asked) if (r.stations[c] != null) WxStationCard(r.stations[c]!, o),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Source: NOAA Aviation Weather Center (aviationweather.gov). Times are UTC with IST beside them. For awareness only; use the official briefing for flight planning.', style: TextStyle(fontSize: 11)),
          ),
        ],
        if (r == null && !loading)
          const Panel(
            child: Text('Type the ICAO code of any airfield (or several together) and tap GET WEATHER to see the decoded METAR, the TAF and the runway details with live wind components. You can also open the weather map and tap any station.', style: TextStyle(fontSize: 12.5)),
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ bottom sheet from any map or list

/// Opens METAR, TAF and runway information for one airfield (used by the maps).
Future<void> showAirportWx(BuildContext context, String icao) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _WxSheet(icao.trim().toUpperCase()),
    );

class _WxSheet extends StatefulWidget {
  final String icao;
  const _WxSheet(this.icao);
  @override
  State<_WxSheet> createState() => _WxSheetState();
}

class _WxSheetState extends State<_WxSheet> {
  final o = WxOptions(hours: 3);
  WxResult? res;

  @override
  void initState() {
    super.initState();
    fetchWx([widget.icao], o).then((r) {
      if (mounted) setState(() => res = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = res;
    final s = r?.stations[widget.icao];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .78,
      minChildSize: .4,
      maxChildSize: .95,
      builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        if (r == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (r != null && r.netFail) const Panel(accent: C.amber, child: Text('Could not reach the weather server. Check your internet.')),
        if (s != null && !r!.netFail) WxStationCard(s, o, compact: true),
        if (s != null)
          TextButton.icon(
            icon: const Icon(Icons.open_in_full),
            label: const Text('Open full METAR / TAF screen'),
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(context, MaterialPageRoute(builder: (_) => AirportWxScreen(initialCodes: widget.icao)));
            },
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ interactive METAR map

class WxMapScreen extends StatefulWidget {
  final LatLng? center;
  final double zoom;
  const WxMapScreen({super.key, this.center, this.zoom = 5.6});
  @override
  State<WxMapScreen> createState() => _WxMapScreenState();
}

class _WxMapScreenState extends State<WxMapScreen> {
  final mc = MapController();
  final search = TextEditingController();
  List<Metar> pts = [];
  Timer? deb;
  bool loading = false, failed = false;
  double zoom = 5.6;
  DateTime? updated;

  @override
  void initState() {
    super.initState();
    zoom = widget.zoom;
  }

  @override
  void dispose() {
    deb?.cancel();
    mc.dispose();
    search.dispose();
    super.dispose();
  }

  void _soon() {
    deb?.cancel();
    deb = Timer(const Duration(milliseconds: 700), _load);
  }

  Future<void> _load() async {
    final cam = mc.camera;
    zoom = cam.zoom;
    if (cam.zoom < 5) {
      if (mounted) setState(() {});
      return;
    }
    final b = cam.visibleBounds;
    setState(() {
      loading = true;
      failed = false;
    });
    final l = await fetchBox(b.south, b.west, b.north, b.east);
    if (!mounted) return;
    setState(() {
      loading = false;
      if (l == null) {
        failed = true;
      } else {
        pts = l;
        updated = DateTime.now();
      }
    });
  }

  Future<void> _find() async {
    FocusScope.of(context).unfocus();
    final codes = await parseCodes(search.text);
    if (codes.isEmpty || !mounted) return;
    final code = codes.first;
    double? lat, lon;
    final b = await Db.i.airport(code);
    if (b != null) {
      lat = (b['lat'] as num?)?.toDouble();
      lon = (b['lon'] as num?)?.toDouble();
    }
    if (lat == null) {
      final l = await _getList('$_base/airport?ids=$code&format=json');
      if (l != null && l.isNotEmpty && l.first is Map) {
        final a = AptInfo.fromJson(l.first as Map);
        lat = a.lat;
        lon = a.lon;
      }
    }
    if (!mounted) return;
    if (lat == null || lon == null) {
      snack(context, 'Airfield $code not found');
      return;
    }
    mc.move(LatLng(lat, lon), math.max(mc.camera.zoom, 8));
    _soon();
    showAirportWx(context, code);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final showLabels = zoom >= 6.8;
    return Scaffold(
      appBar: AppBar(
        title: const Text('WEATHER MAP'),
        actions: [
          IconButton(tooltip: 'METAR / TAF by code', icon: const Icon(Icons.keyboard), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AirportWxScreen()))),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: Stack(children: [
        FlutterMap(
          mapController: mc,
          options: MapOptions(
            initialCenter: widget.center ?? const LatLng(22.5, 79),
            initialZoom: widget.zoom,
            minZoom: 2,
            maxZoom: 14,
            backgroundColor: dark ? const Color(0xFF0E1621) : const Color(0xFFDCE6EE),
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onMapReady: _load,
            onPositionChanged: (cam, _) {
              final z = cam.zoom;
              if ((z >= 6.8) != showLabels || (z >= 5) != (zoom >= 5)) setState(() => zoom = z);
              zoom = z;
              _soon();
            },
          ),
          children: [
            TileLayer(
              urlTemplate: dark ? kTileDark : kTileLight,
              subdomains: const ['a', 'b', 'c', 'd'],
              userAgentPackageName: 'com.mehakdeep.elogbook',
              retinaMode: RetinaMode.isHighDensity(context),
              maxNativeZoom: 18,
            ),
            MarkerLayer(markers: [
              for (final m in pts)
                Marker(
                  point: LatLng(m.lat!, m.lon!),
                  width: 70,
                  height: 52,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => showAirportWx(context, m.icao),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: m.category.isEmpty ? Colors.grey : catColor(m.category), border: Border.all(color: Colors.white, width: 2), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)]),
                        child: m.wdirDeg != null && (m.wspd ?? 0) > 0
                            ? Transform.rotate(angle: _rad(m.wdirDeg! + 180), child: const Icon(Icons.navigation, size: 14, color: Colors.white))
                            : const Icon(Icons.circle, size: 7, color: Colors.white),
                      ),
                      if (showLabels)
                        Container(
                          margin: const EdgeInsets.only(top: 1),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(color: (dark ? Colors.black : Colors.white).withValues(alpha: .75), borderRadius: BorderRadius.circular(6)),
                          child: Text(m.icao, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: dark ? Colors.white : Colors.black87)),
                        ),
                    ]),
                  ),
                ),
            ]),
          ],
        ),
        Positioned(
          left: 10,
          right: 10,
          top: 8,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(22),
            child: TextField(
              controller: search,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _find(),
              decoration: dec('Jump to airfield (ICAO)', hint: 'VIDP', suffix: IconButton(icon: const Icon(Icons.search), onPressed: _find)).copyWith(filled: true, fillColor: Theme.of(context).colorScheme.surface),
            ),
          ),
        ),
        Positioned(
          left: 10,
          bottom: 14,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: (dark ? Colors.black : Colors.white).withValues(alpha: .8), borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final c in const ['VFR', 'MVFR', 'IFR', 'LIFR']) ...[
                Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: catColor(c))),
                const SizedBox(width: 4),
                Text(c, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: dark ? Colors.white : Colors.black87)),
                const SizedBox(width: 10),
              ],
            ]),
          ),
        ),
        Positioned(
          right: 10,
          bottom: 14,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 190),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: (dark ? Colors.black : Colors.white).withValues(alpha: .8), borderRadius: BorderRadius.circular(16)),
            child: Text(
              zoom < 5
                  ? 'Zoom in to see METAR stations'
                  : failed
                      ? 'No connection'
                      : loading
                          ? 'Loading...'
                          : '${pts.length} stations${updated == null ? '' : '  ${_two(updated!.hour)}:${_two(updated!.minute)}'}\nTap one for METAR, TAF, runways',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: dark ? Colors.white : Colors.black87),
            ),
          ),
        ),
        if (loading) const Positioned(top: 64, right: 14, child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))),
      ]),
    );
  }
}
