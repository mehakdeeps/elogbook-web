import 'dart:convert';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'db.dart';
import 'util.dart';

const int _mn = 60000, _hr = 3600000, _dy = 86400000;

enum Sev { info, warn, bad }

class Finding {
  final Sev sev;
  final String text;
  const Finding(this.sev, this.text);
}

/// Fixed numbers used by the meter. All times are minutes unless noted.
class FRules {
  static const reportDomestic = 90, reportIntl = 180; // earliest sensible reporting before take-off
  static const dutyStd = 960, dutyShort = 720; // normal duty limit: 16 h, or 12 h for restricted roles / small types
  static const baseRest = 720, minRest = 600; // normal rest 12 h, reduced rest 10 h
  static const postDomesticCap = 60; // post-flight counted in a domestic duty
  static const postIntlMin = 180; // post-flight allowance after an international sortie
  static const splitMin = 240, splitMaxCredit = 360; // break of 4 h or more, credit up to 6 h
  static const woclFrom = 120, woclTo = 360; // 02:00 - 06:00 local
  static const nightFrom = 1320, nightTo = 1800; // local night 22:00 - 06:00
  static const nightRunRest = 1440; // 24 h after the third night beyond midnight
  static const fly30 = 6000, fly365 = 51000; // 100 h in 30 days, 850 h in 12 months
  static const duty72Big = 2640, duty72Small = 1920; // 44 h / 32 h in 72 h
}

/// What the engine can tell from an aircraft's name.
class AcInfo {
  final bool shortType, bigType, noBunk;
  final String _k;
  AcInfo._(this.shortType, this.bigType, this.noBunk, this._k);

  factory AcInfo.of(String name) {
    final k = name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    bool has(List<String> l) => l.any((e) => k.contains(e));
    final short = has(['AN32', 'DO228', 'AVRO']);
    final big = has(['C17', 'IL76', 'IL78', 'AWACS', 'BBJ', 'EMB', 'A321', 'AIRBUS321', 'BOEING']) || RegExp(r'^B?7[0-9]7').hasMatch(k);
    final noBunk = short || has(['IL76', 'IL78', 'AWACS']);
    return AcInfo._(short, big, noBunk, k);
  }

  bool get isC130 => _k.contains('C130');

  /// Minimum crew for a long range flight (one leg of 10 h or more), or null when the type is not listed.
  String? get lroCrew {
    if (_k.contains('777')) return '2 pilots';
    if (_k.contains('C17')) return '2 pilots and 2 loadmasters';
    if (isC130) return '2 pilots, 2 CSOs and 2 loadmasters';
    if (_k.contains('C295')) return '2 pilots and 2 loadmasters';
    return null;
  }
  bool get canAugment => !noBunk && (_k.contains('C17') || _k.contains('777') || isC130 || _k.contains('EMB') || _k.contains('BBJ') || _k.contains('A321') || _k.contains('AIRBUS321'));

  /// Extra duty minutes allowed when extra crew with rest facilities is carried.
  int augMin(int pilots, int cso) {
    if (noBunk) return 0;
    if (_k.contains('C17') || _k.contains('777')) return pilots >= 2 ? 360 : (pilots == 1 ? 240 : 0);
    if (isC130) return (pilots >= 1 && cso >= 1) ? 120 : 0;
    if (_k.contains('EMB') || _k.contains('BBJ') || _k.contains('A321') || _k.contains('AIRBUS321')) return pilots >= 2 ? 240 : (pilots == 1 ? 120 : 0);
    return 0;
  }
}

/// Mission types that carry the shorter 12 h duty limit (index = Sortie.dutyRole).
const kDutyRoles = <String>['Standard / transport', 'Night vision operations', 'Forward area (drops and landings)', 'Tactical (low level, formation, airdrop)', 'Training or test flying'];

int _baseOf(Sortie s) => (AcInfo.of(s.aircraftName).shortType || s.dutyRole != 0) ? FRules.dutyShort : FRules.dutyStd;

// ------------------------------------------------------------------ clock helpers

String _p2(int n) => n.toString().padLeft(2, '0');
const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// HH:MM of an instant in a zone given as minutes from UTC.
String fmtClock(int ms, int tz) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms + tz * _mn, isUtc: true);
  return '${_p2(d.hour)}:${_p2(d.minute)}';
}

String fmtStamp(int ms, int tz) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms + tz * _mn, isUtc: true);
  return '${_p2(d.day)} ${_mon[d.month - 1]} ${_p2(d.hour)}:${_p2(d.minute)}';
}

String fmtTz(int tz) => 'UTC${tz < 0 ? '-' : '+'}${_p2(tz.abs() ~/ 60)}:${_p2(tz.abs() % 60)}';

int deviceTz(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).timeZoneOffset.inMinutes;

/// Minutes of [a, b] (ms) that fall inside the daily local window [from, to) (minutes after local midnight;
/// to may be above 1440 for a window past midnight).
int _ovl(int a, int b, int tz, int from, int to) {
  if (b <= a) return 0;
  final off = tz * _mn;
  final la = a + off, lb = b + off;
  var day = la ~/ _dy - 1;
  var tot = 0;
  while (true) {
    final ws = day * _dy + from * _mn;
    if (ws >= lb) break;
    final we = day * _dy + to * _mn;
    tot += math.max(0, math.min(we, lb) - math.max(ws, la));
    day++;
  }
  return tot ~/ _mn;
}

/// Index of the "night" (the evening it began) in which [a, b] touches 00:00 - 06:00 local, else null.
int? _nightKey(int a, int b, int tz) {
  if (b <= a) return null;
  final off = tz * _mn;
  final la = a + off, lb = b + off;
  var day = la ~/ _dy - 1;
  while (true) {
    final ws = day * _dy;
    if (ws >= lb) return null;
    final we = ws + 360 * _mn;
    if (math.min(we, lb) > math.max(ws, la)) return day - 1;
    day++;
  }
}

/// End (ms) of the first complete local night (22:00 - 06:00) that starts at or after [from].
int _nightEnd(int from, int tz) {
  final off = tz * _mn;
  var day = (from + off) ~/ _dy - 1;
  while (true) {
    final ws = day * _dy + FRules.nightFrom * _mn - off;
    if (ws >= from) return ws + 8 * _hr;
    day++;
  }
}

int _dayNum(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ _dy;

int _back12(int dn) {
  final d = DateTime.fromMillisecondsSinceEpoch(dn * _dy, isUtc: true);
  return DateTime.utc(d.year - 1, d.month, d.day).millisecondsSinceEpoch ~/ _dy;
}

// ------------------------------------------------------------------ internal building blocks

class _Leg {
  final Sortie? s;
  final int start, end, rawEnd, tzA, tzB;
  final int? to, ldg;
  final bool est;
  _Leg(this.s, this.start, this.end, this.rawEnd, this.to, this.ldg, this.tzA, this.tzB, this.est);
}

class _G {
  final legs = <_Leg>[];
  late int start, end, rawEnd;
  int breaks = 0;
  _G(_Leg l) {
    legs.add(l);
    start = l.start;
    end = l.end;
    rawEnd = l.rawEnd;
  }
  void add(_Leg l, {int brk = 0}) {
    legs.add(l);
    start = math.min(start, l.start);
    end = math.max(end, l.end);
    rawEnd = math.max(rawEnd, l.rawEnd);
    breaks += brk;
  }
}

class _Seg {
  final int a, b, tz;
  _Seg(this.a, this.b, this.tz);
}

/// The zone changes at the middle of each flight.
List<_Seg> _segments(_G g) {
  final cuts = <List<int>>[];
  for (final l in g.legs) {
    if (l.to != null && l.ldg != null) cuts.add([(l.to! + l.ldg!) ~/ 2, l.tzB]);
  }
  cuts.sort((x, y) => x[0].compareTo(y[0]));
  final out = <_Seg>[];
  var cur = g.start, tz = g.legs.first.tzA;
  for (final c in cuts) {
    if (c[0] > cur && c[0] < g.end) {
      out.add(_Seg(cur, c[0], tz));
      cur = c[0];
    }
    tz = c[1];
  }
  out.add(_Seg(cur, g.end, tz));
  return out;
}

// ------------------------------------------------------------------ results

/// One duty period: all the sorties flown between one reporting and one release.
class Duty {
  final int start, end, rawEnd; // ms; end = counted end of the duty, rawEnd = when the crew left
  final List<Sortie> sorties;
  final bool intl, manual, estimated;
  final int tz, tzEnd; // clock zones for showing times
  int dutyMin = 0, baseMin = 960, augMin = 0, splitMin = 0, limitMin = 960;
  int woclMin = 0, flyMin = 0, postMin = 0, breakMin = 0;
  int restFrom = 0, restReqMin = 720, earliestNext = 0;
  bool needsNight = false;
  int? nextStart, restGotMin, prevRestGotMin, prevRestReqMin;
  int nightStreak = 0;
  int duty72Min = 0, limit72Min = FRules.duty72Small;
  int fly30 = 0, fly365 = 0;
  final findings = <Finding>[];
  Duty(this.start, this.end, this.rawEnd, this.sorties, {required this.intl, required this.manual, required this.estimated, required this.tz, required this.tzEnd});

  /// The parts that make up the rest needed after this duty, for display.
  List<String> restParts(int travelMin) {
    final beyond = math.max(0, dutyMin - baseMin);
    final out = ['Normal rest ${fmtHm(FRules.baseRest)}'];
    if (beyond > 0) out.add('+ ${fmtHm(beyond ~/ 2)} for ${fmtHm(beyond)} of duty past ${fmtHm(baseMin)}');
    if (woclMin > 0) out.add('+ ${fmtHm(woclMin ~/ 2)} for ${fmtHm(woclMin)} inside the night low');
    if (intl) out.add('+ ${fmtHm(postMin ~/ 2)} for ${fmtHm(postMin)} of post-flight work');
    if (!intl && travelMin > 30) out.add('+ ${fmtHm(2 * (travelMin - 30))} for extra travel time');
    if (nightStreak >= 3) out.add('At least ${fmtHm(FRules.nightRunRest)} after a third night past midnight');
    if (needsNight) out.add('Must include one complete local night');
    return out;
  }

  bool has(Sev s) => findings.any((f) => f.sev == s);
  Sev? get worst => has(Sev.bad) ? Sev.bad : (has(Sev.warn) ? Sev.warn : null);
  int get legs => sorties.length;
}

class FatigueReport {
  final List<Duty> duties; // oldest first
  final int now;
  final Duty? current, last;
  final int? restElapsedMin, restReqMin, earliestNext;
  final int fly30, fly365, duty72, limit72, nightStreak;
  final Map<String, double> loads;
  final String limiter;
  final double index; // 0 - 100+ (100 = at a limit)
  FatigueReport(this.duties, this.now, this.current, this.last, this.restElapsedMin, this.restReqMin, this.earliestNext, this.fly30, this.fly365, this.duty72, this.limit72,
      this.nightStreak, this.loads, this.limiter, this.index);

  /// The duty period that holds the given sortie.
  Duty? dutyOf(String sortieId) {
    for (final d in duties) {
      if (d.sorties.any((s) => s.id == sortieId)) return d;
    }
    return null;
  }

  String get band => index > 100 ? 'Limit exceeded' : (index >= 80 ? 'High' : (index >= 50 ? 'Moderate' : 'Low'));
}

// ------------------------------------------------------------------ the engine

class FatigueEngine {
  final int travelMin; // one way, home to place of work
  const FatigueEngine({this.travelMin = 30});

  _Leg? _leg(Sortie s) {
    final to = s.takeoffAt, ldg = s.landingAt;
    if (to == null || ldg == null || ldg < to) return null;
    final tzA = s.tzA ?? deviceTz(to);
    final tzB = s.tzB ?? tzA;
    var est = false;
    var st = s.dutyStart;
    if (st == null || st > to) {
      st = to - (s.intl ? FRules.reportIntl : FRules.reportDomestic) * _mn;
      est = true;
    }
    var raw = s.dutyEnd;
    if (raw == null || raw < ldg) {
      raw = ldg + (s.intl ? 0 : FRules.postDomesticCap * _mn);
      est = true;
    }
    var end = raw;
    // a domestic duty counts at most one hour after landing unless longer post-flight work is authorised
    if (!s.intl && !s.authPost) end = math.min(raw, ldg + FRules.postDomesticCap * _mn);
    return _Leg(s, st, end, raw, to, ldg, tzA, tzB, est);
  }

  /// [all] = every logged sortie (simulator rows and unfinished drafts are ignored), [manual] = other duties as [start, end] in ms.
  FatigueReport evaluate(List<Sortie> all, List<List<int>> manual, {int? now, int? since}) {
    now ??= DateTime.now().millisecondsSinceEpoch;
    final flown = [for (final s in all) if (!s.sim && !s.draft && !s.opening) s];

    final legs = <_Leg>[];
    for (final s in flown) {
      final l = _leg(s);
      if (l != null && (since == null || l.rawEnd >= since)) legs.add(l);
    }
    for (final m in manual) {
      if (m.length < 2 || m[1] <= m[0] || (since != null && m[1] < since)) continue;
      legs.add(_Leg(null, m[0], m[1], m[1], null, null, deviceTz(m[0]), deviceTz(m[0]), false));
    }
    legs.sort((a, b) => a.start.compareTo(b.start));

    // ---- 1. legs -> duty periods
    final groups = <_G>[];
    for (final l in legs) {
      if (groups.isNotEmpty) {
        final g = groups.last;
        if (l.start <= g.end) {
          g.add(l);
          continue;
        }
        final gap = (l.start - g.rawEnd) ~/ _mn;
        if (gap < FRules.splitMin) {
          g.add(l); // under 4 h: still the same duty
          continue;
        }
        if (l.s?.gapMode == 1 && gap < FRules.baseRest) {
          g.add(l, brk: gap); // split duty: the break counts as duty but earns extra duty time
          continue;
        }
      }
      groups.add(_G(l));
    }

    // ---- 2. each duty period on its own
    final duties = [for (final g in groups) _duty(g)];

    // ---- 3. consecutive nights flown beyond midnight
    int? lastKey;
    var run = 0;
    for (var i = 0; i < duties.length; i++) {
      int? key;
      for (final l in groups[i].legs) {
        if (l.to == null || l.ldg == null) continue;
        final mid = (l.to! + l.ldg!) ~/ 2;
        key = _nightKey(l.to!, mid, l.tzA) ?? _nightKey(mid, l.ldg!, l.tzB);
        if (key != null) break;
      }
      if (key == null) {
        duties[i].nightStreak = 0;
        continue;
      }
      if (lastKey != null && key == lastKey + 1) {
        run++;
      } else if (lastKey == null || key != lastKey) {
        run = 1;
      }
      lastKey = key;
      duties[i].nightStreak = run;
    }

    // ---- 4. rest needed after each duty, and the rest actually taken
    for (var i = 0; i < duties.length; i++) {
      final d = duties[i];
      d.restFrom = d.intl ? d.end + d.postMin * _mn : d.rawEnd;
      final beyond = math.max(0, d.dutyMin - d.baseMin);
      final travel = d.intl ? 0 : 2 * math.max(0, travelMin - 30);
      var req = FRules.baseRest + beyond ~/ 2 + d.woclMin ~/ 2 + (d.intl ? d.postMin ~/ 2 : 0) + travel;
      if (d.nightStreak >= 3) {
        req = math.max(req, FRules.nightRunRest);
        d.findings.add(const Finding(Sev.info, 'Third night in a row flown past midnight: a complete 24 h rest is needed.'));
      }
      d.restReqMin = req.toInt();
      var earliest = d.restFrom + req * _mn;
      if (d.intl && d.dutyMin > FRules.dutyStd) {
        d.needsNight = true;
        earliest = math.max(earliest, _nightEnd(d.restFrom, d.tzEnd));
      }
      d.earliestNext = earliest.toInt();
      if (i + 1 < duties.length) {
        final n = duties[i + 1];
        d.nextStart = n.start;
        final got = (n.start - d.restFrom) ~/ _mn;
        d.restGotMin = got;
        var needEnd = earliest;
        var reduced = false;
        if (groups[i + 1].legs.first.s?.gapMode == 2 && d.dutyMin <= d.baseMin && d.nightStreak < 3) {
          final r = FRules.minRest + (d.intl ? 0 : 2 * travelMin);
          if (r < req) {
            needEnd = d.restFrom + r * _mn;
            reduced = true;
          }
        }
        final needMin = (needEnd - d.restFrom) ~/ _mn;
        n.prevRestGotMin = got;
        n.prevRestReqMin = needMin;
        if (n.start < needEnd) {
          final short = (needEnd - n.start) ~/ _mn;
          final nightOnly = !reduced && d.needsNight && n.start >= d.restFrom + req * _mn;
          n.findings.add(Finding(Sev.bad,
              nightOnly ? 'The rest before this duty does not include one complete local night (22:00 to 06:00).' : 'Rest before this duty is ${fmtHm(math.max(0, got))}; ${fmtHm(needMin)} is needed (short by ${fmtHm(short)}).'));
        } else if (reduced) {
          n.findings.add(const Finding(Sev.info, 'Rest cut to the 10 h minimum. This needs approval from the authorising officer.'));
        }
      }
    }

    // ---- 5. duty in 72 hours, and a second extended duty inside 72 hours
    var lastBig = false;
    for (var i = 0; i < duties.length; i++) {
      final d = duties[i];
      if (d.sorties.isNotEmpty) lastBig = AcInfo.of(d.sorties.last.aircraftName).bigType;
      d.limit72Min = lastBig ? FRules.duty72Big : FRules.duty72Small;
      final ws = d.end - 72 * _hr;
      var sum = 0;
      for (var j = i; j >= 0 && duties[j].end > ws; j--) {
        sum += math.max(0, math.min(duties[j].end, d.end) - math.max(duties[j].start, ws));
      }
      d.duty72Min = sum ~/ _mn;
      if (d.duty72Min > d.limit72Min) {
        d.findings.add(Finding(Sev.bad, 'Duty in 72 h is ${fmtHm(d.duty72Min)}; the limit is ${fmtHm(d.limit72Min)}.'));
      }
      if (d.dutyMin > FRules.dutyStd) {
        for (var j = i - 1; j >= 0 && duties[j].end > ws; j--) {
          if (duties[j].dutyMin > FRules.dutyStd) {
            d.findings.add(const Finding(Sev.bad, 'A duty beyond 16 h cannot follow another one within 72 h.'));
            break;
          }
        }
      }
    }

    // ---- 6. flying hours at the time of each duty
    final fl = [for (final s in flown) [_dayNum(s.date), s.total]];
    for (final d in duties) {
      if (d.sorties.isEmpty) continue;
      var dn = 0;
      for (final s in d.sorties) {
        dn = math.max(dn, _dayNum(s.date));
      }
      final b12 = _back12(dn);
      var a = 0, b = 0;
      for (final f in fl) {
        if (f[0] <= dn && f[0] > dn - 30) a += f[1];
        if (f[0] <= dn && f[0] > b12) b += f[1];
      }
      d.fly30 = a;
      d.fly365 = b;
      if (a > FRules.fly30) {
        d.findings.add(Finding(Sev.bad, 'Flying in 30 days is ${fmtHm(a)}; the limit is ${fmtHm(FRules.fly30)}.'));
      } else if (a >= FRules.fly30 * .9) {
        d.findings.add(Finding(Sev.warn, 'Flying in 30 days is ${fmtHm(a)} of ${fmtHm(FRules.fly30)}.'));
      }
      if (b > FRules.fly365) {
        d.findings.add(Finding(Sev.bad, 'Flying in 12 months is ${fmtHm(b)}; the limit is ${fmtHm(FRules.fly365)}.'));
      } else if (b >= FRules.fly365 * .9) {
        d.findings.add(Finding(Sev.warn, 'Flying in 12 months is ${fmtHm(b)} of ${fmtHm(FRules.fly365)}.'));
      }
    }

    return _report(duties, flown, now);
  }

  Duty _duty(_G g) {
    final ss = [for (final l in g.legs) if (l.s != null) l.s!];
    final intl = ss.any((s) => s.intl);
    final lastLeg = g.legs.reduce((a, b) => b.end >= a.end ? b : a);
    final d = Duty(g.start, g.end, g.rawEnd, ss,
        intl: intl, manual: ss.isEmpty, estimated: g.legs.any((l) => l.est), tz: g.legs.first.tzA, tzEnd: lastLeg.tzB);
    d.dutyMin = (g.end - g.start) ~/ _mn;
    d.breakMin = g.breaks;
    var base = FRules.dutyStd;
    for (final s in ss) {
      base = math.min(base, _baseOf(s));
    }
    d.baseMin = base;
    var aug = 0;
    if (base == FRules.dutyStd) {
      for (final s in ss) {
        aug = math.max(aug, AcInfo.of(s.aircraftName).augMin(s.augPilots, s.augCso));
      }
    }
    d.augMin = aug;
    d.splitMin = math.min(FRules.splitMaxCredit, g.breaks ~/ 2);
    d.limitMin = base + aug + d.splitMin;
    d.woclMin = _segments(g).fold<int>(0, (a, s) => a + _ovl(s.a, s.b, s.tz, FRules.woclFrom, FRules.woclTo));
    for (final l in g.legs) {
      if (l.to != null && l.ldg != null) d.flyMin += (l.ldg! - l.to!) ~/ _mn;
    }
    if (intl) {
      d.postMin = FRules.postIntlMin;
      for (final s in ss) {
        if (s.postFlight != null) d.postMin = math.max(d.postMin, s.postFlight!);
      }
    }

    final ext = ss.any((s) => s.extAuth);
    final rest2 = ss.any((s) => s.inflightRest);
    final over = d.dutyMin - d.limitMin;
    if (over > 0) {
      d.findings.add(ext
          ? Finding(Sev.warn, 'Duty is ${fmtHm(over)} over the normal limit of ${fmtHm(d.limitMin)}. Marked as approved.')
          : Finding(Sev.bad, 'Duty of ${fmtHm(d.dutyMin)} is over the limit of ${fmtHm(d.limitMin)} by ${fmtHm(over)}.'));
    }
    if (d.dutyMin > FRules.dutyStd && aug > 0 && over <= 0 && !rest2) {
      d.findings.add(const Finding(Sev.bad, 'A duty beyond 16 h with extra crew needs an in-flight rest of at least 2 h. Tick it in the sortie if it was taken.'));
    }
    if (aug > 0 && d.dutyMin > FRules.dutyStd && over <= 0) {
      d.findings.add(Finding(Sev.info, 'Extended with extra crew (+${fmtHm(aug)} allowed).'));
    }
    if (d.splitMin > 0 && d.dutyMin > d.baseMin + aug) {
      d.findings.add(Finding(Sev.info, 'Split duty: a ${fmtHm(g.breaks)} break adds ${fmtHm(d.splitMin)} to the limit. The rest must be taken in a proper rest area.'));
    }
    // a single leg of 10 h or more is a long range flight: minimum crew applies
    final lroDone = <String>{};
    for (final l in g.legs) {
      final sx = l.s;
      if (sx == null || l.to == null || l.ldg == null || (l.ldg! - l.to!) < 600 * _mn) continue;
      final crew = AcInfo.of(sx.aircraftName).lroCrew;
      if (!lroDone.add(sx.aircraftName)) continue;
      d.findings.add(Finding(Sev.info,
          crew == null ? 'Long range flight (${fmtHm((l.ldg! - l.to!) ~/ _mn)} in one leg). Check the minimum crew for this type.' : 'Long range flight (${fmtHm((l.ldg! - l.to!) ~/ _mn)} in one leg). Minimum crew for this type: $crew.'));
    }
    if (d.woclMin > 0) {
      d.findings.add(Finding(Sev.info, '${fmtHm(d.woclMin)} of this duty is inside the night low (02:00 to 06:00): +${fmtHm(d.woclMin ~/ 2)} rest.'));
    }
    if (!intl && g.legs.any((l) => l.s != null && !l.s!.authPost && l.rawEnd > l.end)) {
      d.findings.add(const Finding(Sev.info, 'Only one hour after landing is counted as duty unless longer post-flight work is authorised.'));
    }
    if (g.legs.first.s != null && !g.legs.first.est) {
      final f = g.legs.first;
      final need = intl ? FRules.reportIntl : FRules.reportDomestic;
      if (f.to != null && (f.to! - f.start) < need * _mn) {
        d.findings.add(Finding(Sev.info, 'Reporting is normally at least ${fmtHm(need)} before take-off.'));
      }
    }
    if (d.estimated) {
      d.findings.add(const Finding(Sev.info, 'Some duty times were estimated from take-off and landing. Enter them for an exact result.'));
    }
    return d;
  }

  FatigueReport _report(List<Duty> duties, List<Sortie> flown, int now) {
    Duty? cur, last;
    for (final d in duties) {
      if (d.start > now) break;
      if (now < d.restFrom) {
        cur = d;
      } else {
        last = d;
      }
    }
    // the 72 h window ending now
    var d72 = 0;
    var big = false;
    final ws = now - 72 * _hr;
    for (final d in duties) {
      if (d.start >= now) break;
      if (d.sorties.isNotEmpty) big = AcInfo.of(d.sorties.last.aircraftName).bigType;
      d72 += math.max(0, math.min(d.end, now) - math.max(d.start, ws));
    }
    d72 ~/= _mn;
    final lim72 = big ? FRules.duty72Big : FRules.duty72Small;

    final today = _dayNum(DateTime.now());
    final b12 = _back12(today);
    var f30 = 0, f365 = 0;
    for (final s in flown) {
      final dn = _dayNum(s.date);
      if (dn <= today && dn > today - 30) f30 += s.total;
      if (dn <= today && dn > b12) f365 += s.total;
    }

    int? elapsed, req, earliest;
    if (cur == null && last != null) {
      elapsed = (now - last.restFrom) ~/ _mn;
      req = last.restReqMin;
      earliest = last.earliestNext;
    }
    final streak = (last != null && now - last.end < 36 * _hr) ? last.nightStreak : (cur?.nightStreak ?? 0);

    final loads = <String, double>{};
    if (cur != null) {
      loads['Duty now'] = math.max(0, now - cur.start) / _mn / math.max(1, cur.limitMin);
    }
    if (elapsed != null && req != null && last != null && now - last.restFrom < 7 * 24 * _hr) {
      final left = earliest! > now ? (earliest - now) / _mn / math.max(1, (earliest - last.restFrom) / _mn) : 0.0;
      loads['Rest still to take'] = left.clamp(0.0, 1.0) * .9;
    }
    loads['Duty in 72 h'] = d72 / lim72;
    loads['Flying in 30 days'] = f30 / FRules.fly30;
    loads['Flying in 12 months'] = f365 / FRules.fly365;
    if (streak > 0) loads['Nights past midnight'] = streak / 3 * .9;
    var lim = 'Rested';
    var top = 0.0;
    loads.forEach((k, v) {
      if (v > top) {
        top = v;
        lim = k;
      }
    });
    return FatigueReport(duties, now, cur, last, elapsed, req, earliest, f30, f365, d72, lim72, streak, loads, lim, top * 100);
  }
}

/// Settings and "other duties" (ground duty, standby ...) of the open pilot account, kept on this phone.
class FatigueStore {
  List<List<int>> duties = []; // [start, end] in ms
  int travel = 30; // one way, minutes

  static String get _key => 'fatigue_${Db.i.uid}';

  static Future<FatigueStore> load() async {
    final st = FatigueStore();
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        st.duties = [for (final d in (m['duties'] as List? ?? const [])) List<int>.from(d as List)];
        st.travel = (m['travel'] as num?)?.toInt() ?? 30;
      }
    } catch (_) {}
    return st;
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_key, jsonEncode({'duties': duties, 'travel': travel}));
}
