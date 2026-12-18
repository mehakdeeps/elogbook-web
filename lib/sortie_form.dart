import 'package:flutter/material.dart';
import 'aircraft.dart';
import 'db.dart';
import 'extra.dart';
import 'fatigue.dart';
import 'fatigue_engine.dart';
import 'logxl.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

class SortieForm extends StatefulWidget {
  final bool sim;
  final Sortie? existing;
  const SortieForm({super.key, required this.sim, this.existing});
  @override
  State<SortieForm> createState() => _SortieFormState();
}

class _SortieFormState extends State<SortieForm> with WidgetsBindingObserver {
  late final String sid = widget.existing?.id ?? uuid.v4();
  DateTime date = DateTime.now();
  List<Aircraft> fleet = [];
  List<Currency> currencies = [];
  List<String> names = [], tails = [];
  Set<String> picked = {};
  Map<String, String> levels = {};
  String? acId;
  List<int> v = List.filled(8, 0);
  int rc = 0, ai = 0, si = 0;
  String to = '', ldg = '', clearQ = '', ownName = '';
  bool ready = false, saved = false;
  // duty and flight times, as minutes after local midnight; they feed the fatigue meter
  int? mDs, mTo, mLdg, mDe;
  int tzA = 0, tzB = 0, role = 0, augP = 0, augC = 0, gapMode = 0;
  int? post;
  bool intl = false, inflight = false, extAuth = false, authPost = false, tzDiff = false, intlTouched = false, tzTouched = false;
  List<Sortie> others = [];
  FatigueStore store = FatigueStore();
  FatigueReport? _rep;
  String _repSig = '';
  final number = TextEditingController(),
      first = TextEditingController(),
      second = TextEditingController(),
      profile = TextEditingController(),
      approach = TextEditingController(),
      ils = TextEditingController(),
      iap = TextEditingController(),
      runway = TextEditingController(),
      notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
    _loadExtra();
  }

  List<ExtraCol> cols = [];
  final extra = <String, int>{};
  final badCols = <String>{};

  Future<void> _loadExtra() async {
    final c = await extraCols();
    final v = (await extraValues())[sid];
    if (!mounted) return;
    setState(() {
      cols = c;
      if (v != null && extra.isEmpty) extra.addAll(v);
      extra.removeWhere((k, _) => !c.any((x) => x.id == k));
      badCols.removeWhere((k) => !c.any((x) => x.id == k));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && ready && !saved) _autoSave();
  }

  Future<void> _init() async {
    fleet = await Db.i.aircraft();
    currencies = await Db.i.currencies();
    levels = await Db.i.clearances();
    names = await Db.i.pilotNames();
    ownName = ((await Db.i.profile())['name'] as String?) ?? '';
    tzA = tzB = deviceTz(DateTime.now().millisecondsSinceEpoch);
    if (!widget.sim) {
      store = await FatigueStore.load();
      others = await Db.i.sorties(sim: false, withDrafts: false, withOpening: false);
    }
    final e = widget.existing;
    if (e != null) {
      _loadTimes(e);
      date = e.date;
      acId = e.aircraftId.isEmpty ? null : e.aircraftId;
      number.text = e.aircraftNumber;
      first.text = e.firstPilot;
      second.text = e.secondPilot;
      profile.text = e.profile;
      v = List.of(e.v);
      rc = e.routeCaptain;
      ai = e.actInstr;
      si = e.simInstr;
      approach.text = e.approaches;
      ils.text = e.ils == 0 ? '' : '${e.ils}';
      iap.text = e.iap == 0 ? '' : '${e.iap}';
      runway.text = e.runway;
      to = e.toIcao;
      ldg = e.ldgIcao;
      notes.text = e.notes;
      picked = await Db.i.creditsForSortie(e.id);
      if (acId != null) tails = await Db.i.tails(acId!);
    } else {
      first.text = ownName;
      final act = await Db.i.activeAircraftId();
      if (act != null && fleet.any((a) => a.id == act && a.active)) {
        acId = act;
        tails = await Db.i.tails(act);
      }
    }
    if (mounted) setState(() => ready = true);
  }

  Aircraft? get ac {
    for (final a in fleet) {
      if (a.id == acId) return a;
    }
    return null;
  }

  bool show(String key) => !widget.sim || (ac?.simCols.contains(key) ?? true);

  int get total => v.fold<int>(0, (x, y) => x + y);

  List<Currency> get eligible => currencies
      .where((x) => !hiddenLevel(levels[x.id]))
      .where((x) => !cols.any((c) => c.currencyId == x.id))
      .where((x) => (x.source == 'either' || (x.source == 'simulator') == widget.sim) && (x.category.isEmpty || x.category == ac?.category))
      .toList();

  Future<void> _pickAircraft(String? id) async {
    final t = id == null ? <String>[] : await Db.i.tails(id);
    if (!mounted) return;
    setState(() {
      acId = id;
      tails = t;
      final a = ac;
      if (a == null || !AcInfo.of(a.name).canAugment) {
        augP = 0;
        augC = 0;
      }
      if (a != null) {
        if (a.multi) {
          v[2] = 0;
          v[3] = 0;
        } else {
          for (var i = 4; i < 8; i++) {
            v[i] = 0;
          }
        }
      }
      picked.clear();
    });
  }

  Future<void> _invalid(String msg) => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          icon: const Icon(Icons.error_outline, color: C.red, size: 36),
          title: const Text('Invalid hours entry'),
          content: Text(msg),
          actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
        ),
      );

  /// Returns a message when the extra entries break the rules, otherwise null.
  String? _check() {
    final t = total;
    if (rc > t) return 'Route captain hours (${fmtHm(rc)}) cannot be more than the sortie duration (${fmtHm(t)}).';
    if (ai + si > t) {
      return 'Actual instrument (${fmtHm(ai)}) plus simulated instrument (${fmtHm(si)}) = ${fmtHm(ai + si)} cannot be more than the sortie duration (${fmtHm(t)}).';
    }
    return null;
  }

  Future<void> _setExtra(int kind, int x) async {
    final old = kind == 0 ? rc : (kind == 1 ? si : ai);
    setState(() {
      if (kind == 0) rc = x;
      if (kind == 1) si = x;
      if (kind == 2) ai = x;
    });
    if (total > 0) {
      final m = _check();
      if (m != null) {
        setState(() {
          if (kind == 0) rc = old;
          if (kind == 1) si = old;
          if (kind == 2) ai = old;
        });
        await _invalid(m);
      }
    }
  }

  Sortie _build() {
    final a = ac;
    final t = widget.sim ? <int?>[null, null, null, null] : _abs();
    return Sortie(
      id: sid,
      sim: widget.sim,
      date: date,
      aircraftId: a?.id ?? '',
      aircraftName: a?.name ?? '',
      multi: a?.multi ?? false,
      v: List.of(v),
      aircraftNumber: number.text.trim(),
      firstPilot: first.text.trim(),
      secondPilot: second.text.trim(),
      profile: profile.text.trim(),
      routeCaptain: rc,
      actInstr: ai,
      simInstr: si,
      ils: int.tryParse(ils.text.trim()) ?? 0,
      iap: int.tryParse(iap.text.trim()) ?? 0,
      approaches: approach.text.trim(),
      runway: runway.text.trim().toUpperCase(),
      toIcao: to,
      ldgIcao: ldg,
      notes: notes.text.trim(),
      dutyStart: t[0],
      takeoffAt: t[1],
      landingAt: t[2],
      dutyEnd: t[3],
      tzA: t[1] == null ? null : tzA,
      tzB: t[1] == null ? null : tzB,
      postFlight: (!widget.sim && intl) ? post : null,
      intl: !widget.sim && intl,
      inflightRest: !widget.sim && inflight,
      extAuth: !widget.sim && extAuth,
      authPost: !widget.sim && authPost,
      dutyRole: widget.sim ? 0 : role,
      augPilots: widget.sim ? 0 : augP,
      augCso: widget.sim ? 0 : augC,
      gapMode: widget.sim ? 0 : gapMode,
    );
  }

  /// Leaving the form half-way keeps what was entered as a draft (it can be edited later).
  Future<void> _autoSave() async {
    final e = widget.existing;
    if (e != null && !e.draft) return;
    if (acId == null && total == 0 && rc + ai + si == 0 && number.text.trim().isEmpty) return;
    await Db.i.saveDraft(_build());
    await saveExtraValues(sid, extra);
  }

  Future<void> _save() async {
    final a = ac;
    if (a == null) return snack(context, 'Select an aircraft first');
    if (show('first') && first.text.trim().isEmpty) return snack(context, 'Enter the first pilot');
    if (total == 0) return snack(context, 'Enter the flight time in the counters');
    final m = _check();
    if (m != null) return _invalid(m);
    if (!widget.sim && ((mTo == null) != (mLdg == null))) return snack(context, 'Enter both the takeoff and landing times, or leave both empty.');
    final s = _build();
    if (badCols.isNotEmpty) return snack(context, 'Check the extra hours (HH:MM)');
    if (extra.values.any((v) => v > total)) return snack(context, 'Extra hours cannot exceed the sortie time');
    // a column's own currency is renewed only when that column has hours
    final ids = eligible.where((x) => picked.contains(x.id)).map((x) => x.id).toSet();
    final fresh = await extraCols();
    final known = {for (final c in await Db.i.currencies()) c.id};
    for (final c in fresh) {
      if (c.currencyId.isEmpty) continue;
      ids.remove(c.currencyId);
      if ((extra[c.id] ?? 0) > 0 && known.contains(c.currencyId)) ids.add(c.currencyId);
    }
    // hours typed for a column that has since been deleted are dropped
    extra.removeWhere((k, _) => !fresh.any((c) => c.id == k));
    await Db.i.saveSortie(s, ids.toList());
    await saveExtraValues(sid, extra);
    await Db.i.addTailIfNew(a.id, s.aircraftNumber);
    saved = true;
    if (mounted) Navigator.pop(context, true);
  }

  // ------------------------------------------------------------ duty and flight times

  static const _min = 60000, _day = 86400000;

  int _modOf(int ms, int tz) => (ms ~/ _min + tz) % 1440;

  void _loadTimes(Sortie e) {
    intl = e.intl;
    role = e.dutyRole;
    augP = e.augPilots;
    augC = e.augCso;
    inflight = e.inflightRest;
    extAuth = e.extAuth;
    authPost = e.authPost;
    gapMode = e.gapMode;
    post = e.postFlight;
    final to = e.takeoffAt;
    if (to == null) return;
    tzA = e.tzA ?? deviceTz(to);
    tzB = e.tzB ?? tzA;
    tzDiff = tzA != tzB;
    tzTouched = true;
    intlTouched = true;
    mTo = _modOf(to, tzA);
    if (e.dutyStart != null) mDs = _modOf(e.dutyStart!, tzA);
    if (e.landingAt != null) mLdg = _modOf(e.landingAt!, tzB);
    if (e.dutyEnd != null) mDe = _modOf(e.dutyEnd!, tzB);
  }

  /// The four clock entries as instants (ms, UTC): [duty start, takeoff, landing, duty end].
  /// Takeoff is on the sortie date. Duty start is the latest matching time before takeoff,
  /// landing and duty end are the next matching times after it.
  List<int?> _abs() {
    final mo = mTo;
    if (mo == null) return [null, null, null, null];
    final base = DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;
    int after(int mod, int tz, int notBefore) {
      var t = base - 2 * _day + mod * _min - tz * _min;
      while (t < notBefore) {
        t += _day;
      }
      return t;
    }

    int before(int mod, int tz, int notAfter) {
      var t = base + 2 * _day + mod * _min - tz * _min;
      while (t > notAfter) {
        t -= _day;
      }
      return t;
    }

    final to = base + mo * _min - tzA * _min;
    final ds = mDs == null ? null : before(mDs!, tzA, to);
    final ldg = mLdg == null ? null : after(mLdg!, tzB, to);
    final de = mDe == null ? null : after(mDe!, tzB, ldg ?? to);
    return [ds, to, ldg, de];
  }

  String _dayTag(int? abs, int tz) {
    if (abs == null) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(abs + tz * _min, isUtc: true);
    final diff = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
    return diff == 0 ? '' : (diff > 0 ? '+$diff day' : '$diff day');
  }

  Future<void> _pickTime(int which) async {
    final cur = [mDs, mTo, mLdg, mDe][which];
    final guess = cur ?? (which == 0 ? 480 : (which == 1 ? ((mDs ?? 450) + 90) : (which == 2 ? ((mTo ?? 600) + 60) : ((mLdg ?? 660) + 30)))) % 1440;
    final t = await showTimePicker(
      context: context,
      helpText: const ['DUTY START', 'TAKEOFF', 'LANDING', 'DUTY END'][which],
      initialTime: TimeOfDay(hour: guess ~/ 60, minute: guess % 60),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
    );
    if (t == null) return;
    final v = t.hour * 60 + t.minute;
    setState(() {
      if (which == 0) mDs = v;
      if (which == 1) mTo = v;
      if (which == 2) mLdg = v;
      if (which == 3) mDe = v;
    });
  }

  void _clearTime(int which) => setState(() {
        if (which == 0) mDs = null;
        if (which == 1) mTo = null;
        if (which == 2) mLdg = null;
        if (which == 3) mDe = null;
      });

  /// Takeoff and landing fields: also suggest international / time zone from the airfield.
  Future<void> _icaoChanged(bool landing, String c) async {
    setState(() {
      if (landing) {
        ldg = c;
      } else {
        to = c;
      }
    });
    if (widget.sim || c.length < 4) return;
    final a = await Db.i.airport(c);
    if (a == null || !mounted) return;
    final inIndia = (a['country'] as String?) == 'IN';
    final lon = (a['lon'] as num?)?.toDouble() ?? 0;
    final z = inIndia ? 330 : (lon / 15 * 2).round() * 30;
    setState(() {
      if (!intlTouched && !inIndia) intl = true;
      if (!tzTouched) {
        if (landing) {
          tzB = z;
        } else {
          tzA = z;
          if (ldg.isEmpty) tzB = z;
        }
        tzDiff = tzA != tzB;
      }
    });
  }

  /// Latest sortie flown on the previous day or the sortie date: for "same duty as before".
  Sortie? get _prevLeg {
    if (widget.existing != null) return null;
    final cut = DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch - _day;
    Sortie? best;
    for (final o in others) {
      if (!o.hasTimes || o.id == sid) continue;
      final t = o.takeoffAt!;
      if (t < cut - 15 * 3600000 || t > cut + 3 * _day) continue;
      if (best == null || t > best.takeoffAt!) best = o;
    }
    return best;
  }

  void _samePrev(Sortie p) => setState(() {
        tzA = p.tzB ?? p.tzA ?? tzA;
        tzB = tzA;
        tzDiff = false;
        tzTouched = true;
        intl = p.intl;
        intlTouched = true;
        role = p.dutyRole;
        augP = p.augPilots;
        augC = p.augCso;
        inflight = p.inflightRest;
        extAuth = p.extAuth;
        authPost = p.authPost;
        post = p.postFlight;
        mDs = _modOf(p.dutyStart ?? (p.takeoffAt! - (p.intl ? 180 : 90) * _min), tzA);
      });

  /// Minutes between the end of the previous duty and the start of this one (null = overlapping or far apart).
  int? _gapMin() {
    final a = _abs();
    final to = a[1];
    if (to == null) return null;
    final ds = a[0] ?? to - (intl ? 180 : 90) * _min;
    int? best;
    for (final o in others) {
      if (o.id == sid || !o.hasTimes || o.takeoffAt! >= to) continue;
      final e = o.dutyEnd ?? (o.landingAt! + (o.intl ? 0 : 3600000));
      if (best == null || e > best) best = e;
    }
    if (best == null) return null;
    final g = (ds - best) ~/ _min;
    return (g < 0 || g > 1440) ? null : g;
  }

  /// Runs the fatigue rules over the saved sorties plus this one.
  FatigueReport? _checkFatigue() {
    if (widget.sim) return null;
    final a = _abs();
    if (a[1] == null || a[2] == null) return null;
    final sig = '${ymd(date)}|${a.join(',')}|$tzA|$tzB|$intl|$role|$augP|$augC|$inflight|$extAuth|$authPost|$gapMode|$post|$acId|$total|${store.travel}';
    if (sig == _repSig && _rep != null) return _rep;
    final list = [...others.where((o) => o.id != sid), _build()];
    _rep = FatigueEngine(travelMin: store.travel).evaluate(list, store.duties, since: a[1]! - 400 * _day);
    _repSig = sig;
    return _rep;
  }

  Widget _timeTile(int which, String label, int? val, String tag) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _pickTime(which),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(border: Border.all(color: (val == null ? Colors.grey : C.cyan).withValues(alpha: .7)), borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label.toUpperCase(), style: const TextStyle(fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
              Row(children: [
                Text(val == null ? '--:--' : fmtHm(val), style: bigStyle(context, size: 26, color: val == null ? Colors.grey : Theme.of(context).colorScheme.primary)),
                const Spacer(),
                if (val != null) InkResponse(onTap: () => _clearTime(which), radius: 16, child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 16))),
              ]),
              if (tag.isNotEmpty) Text(tag, style: const TextStyle(fontSize: 11, color: C.amber, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );

  Widget _tzDrop(String label, int value, ValueChanged<int> on) {
    final all = <int>{for (var m = -720; m <= 840; m += 30) m, value}.toList()..sort();
    return DropdownButtonFormField<int>(
      value: value,
      isExpanded: true,
      decoration: dec(label),
      items: [for (final m in all) DropdownMenuItem(value: m, child: Text(fmtTz(m)))],
      onChanged: (x) {
        if (x != null) on(x);
      },
    );
  }

  Widget _dutyDetails() {
    final a = ac;
    final info = a == null ? null : AcInfo.of(a.name);
    final g = _gapMin();
    final d = _checkFatigue()?.dutyOf(sid);
    final showGap = g != null &&
        (g < 720 || gapMode != 0 || (d != null && d.prevRestGotMin != null && d.prevRestReqMin != null && d.prevRestGotMin! < d.prevRestReqMin!));
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: const Text('More duty details'),
      subtitle: const Text('International, mission type, extra crew, approvals, time zone', style: TextStyle(fontSize: 11.5)),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('International sortie (outside India)'),
          value: intl,
          onChanged: (x) => setState(() {
            intl = x;
            intlTouched = true;
          }),
        ),
        DropdownButtonFormField<int>(
          value: role,
          isExpanded: true,
          decoration: dec('Mission type'),
          items: [for (var i = 0; i < kDutyRoles.length; i++) DropdownMenuItem(value: i, child: Text(kDutyRoles[i]))],
          onChanged: (x) => setState(() => role = x ?? 0),
        ),
        if (info != null && info.canAugment && role == 0) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: augP,
                decoration: dec('Extra pilots carried'),
                items: [for (var i = 0; i <= 2; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                onChanged: (x) => setState(() => augP = x ?? 0),
              ),
            ),
            if (info.isC130) ...[
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: augC,
                  decoration: dec('Extra CSO carried'),
                  items: [for (var i = 0; i <= 1; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                  onChanged: (x) => setState(() => augC = x ?? 0),
                ),
              ),
            ],
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('In-flight rest of 2 h or more taken'),
            value: inflight,
            onChanged: (x) => setState(() => inflight = x),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Extension beyond the duty limit was approved'),
          value: extAuth,
          onChanged: (x) => setState(() => extAuth = x),
        ),
        if (!intl)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Post-flight work beyond 1 h was authorised'),
            value: authPost,
            onChanged: (x) => setState(() => authPost = x),
          ),
        if (intl)
          Row(children: [
            const Expanded(child: Text('Post-flight time (3 h or more)')),
            TimeCounter(label: '', minutes: post ?? 180, onChanged: (x) => setState(() => post = x < 180 ? 180 : x)),
          ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: _tzDrop(tzDiff ? 'Takeoff time zone' : 'Time zone of these times', tzA, (x) {
              setState(() {
                tzA = x;
                if (!tzDiff) tzB = x;
                tzTouched = true;
              });
            }),
          ),
          if (tzDiff) ...[
            const SizedBox(width: 10),
            Expanded(
              child: _tzDrop('Landing time zone', tzB, (x) => setState(() {
                    tzB = x;
                    tzTouched = true;
                  })),
            ),
          ],
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Landing in a different time zone'),
          value: tzDiff,
          onChanged: (x) => setState(() {
            tzDiff = x;
            tzTouched = true;
            if (!x) tzB = tzA;
          }),
        ),
        if (showGap) ...[
          const SizedBox(height: 4),
          Text('Time since the previous duty ended: ${fmtHm(g ?? 0)}', style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            value: gapMode,
            isExpanded: true,
            decoration: dec('How was this short gap handled?'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Normal rest')),
              DropdownMenuItem(value: 1, child: Text('Split duty (rest area, 4 h or more)')),
              DropdownMenuItem(value: 2, child: Text('Reduced rest, authorised (10 h minimum)')),
            ],
            onChanged: (x) => setState(() => gapMode = x ?? 0),
          ),
        ],
      ],
    );
  }

  Widget _timesPanel() {
    final t = _abs();
    final prev = _prevLeg;
    final fly = (t[1] != null && t[2] != null) ? (t[2]! - t[1]!) ~/ _min : null;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Caps('Duty and flight times'),
          const Spacer(),
          Text('24 h, local time', style: const TextStyle(fontSize: 11.5)),
        ]),
        const SizedBox(height: 4),
        const Text('These go straight into the fatigue meter. Takeoff and landing are needed; duty start and end are optional.', style: TextStyle(fontSize: 11.5)),
        if (prev != null && mDs == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _samePrev(prev),
              icon: const Icon(Icons.link, size: 18),
              label: Text('Same duty as the previous sortie (started ${fmtClock(prev.dutyStart ?? (prev.takeoffAt! - (prev.intl ? 180 : 90) * _min), prev.tzA ?? deviceTz(prev.takeoffAt!))})'),
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          _timeTile(0, 'Duty start', mDs, _dayTag(t[0], tzA)),
          const SizedBox(width: 10),
          _timeTile(1, 'Takeoff', mTo, ''),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _timeTile(2, 'Landing', mLdg, _dayTag(t[2], tzB)),
          const SizedBox(width: 10),
          _timeTile(3, intl ? 'Duty end (engines off)' : 'Duty end', mDe, _dayTag(t[3], tzB)),
        ]),
        if (fly != null && total > 0 && (fly - total).abs() > 10)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Takeoff to landing is ${fmtHm(fly)}, but the flight time counters add up to ${fmtHm(total)}.', style: const TextStyle(fontSize: 12, color: C.amber)),
          ),
        if (mTo != null && mLdg != null && (mDs == null || mDe == null))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Empty duty times are estimated: ${intl ? '3:00' : '1:30'} before takeoff${intl ? '' : ' and 1:00 after landing'}.', style: const TextStyle(fontSize: 11.5)),
          ),
        const SizedBox(height: 4),
        _dutyDetails(),
      ]),
    );
  }

  Widget _fatiguePanel() {
    final r = _checkFatigue();
    final d = r?.dutyOf(sid);
    if (r == null || d == null) return const SizedBox.shrink();
    final bad = d.has(Sev.bad), warn = d.has(Sev.warn);
    final col = bad ? C.red : (warn ? C.amber : C.green);
    return Panel(
      accent: col,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Caps('Fatigue check'),
          const Spacer(),
          FatChip(bad ? 'Over limit' : (warn ? 'Check' : 'Within limits'), col),
        ]),
        const SizedBox(height: 8),
        Text('Duty ${fmtHm(d.dutyMin)} of ${fmtHm(d.limitMin)} allowed${d.legs > 1 ? '  (${d.legs} sorties)' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        HBar(d.dutyMin / d.limitMin, col),
        const SizedBox(height: 8),
        Text('Rest needed after this duty: ${fmtHm(d.restReqMin)}'),
        Text('Next reporting not before ${fmtStamp(d.earliestNext, d.tzEnd)}'),
        if (d.prevRestGotMin != null && d.prevRestReqMin != null) Text('Rest before this duty: ${fmtHm(d.prevRestGotMin! < 0 ? 0 : d.prevRestGotMin!)} (${fmtHm(d.prevRestReqMin!)} needed)'),
        Text('Flying: 30 days ${fmtHm(d.fly30)} of ${fmtHm(FRules.fly30)}  |  12 months ${fmtHm(d.fly365)} of ${fmtHm(FRules.fly365)}', style: const TextStyle(fontSize: 12.5)),
        for (final f in d.findings) FindingRow(f),
      ]),
    );
  }

  Widget _extra(String label, int val, int kind) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [Expanded(child: Text(label)), TimeCounter(label: '', minutes: val, onChanged: (x) => _setExtra(kind, x))]),
      );

  @override
  Widget build(BuildContext context) {
    final a = ac;
    final active = fleet.where((x) => x.active || x.id == acId).toList();
    final elig = eligible.where((c) => c.name.toLowerCase().contains(clearQ.toLowerCase())).toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!saved) await _autoSave();
        if (context.mounted) Navigator.pop(context, true);
      },
      child: HudPage(
        appBar: AppBar(title: Text(widget.existing == null ? (widget.sim ? 'NEW SIMULATOR SORTIE' : 'NEW SORTIE') : 'EDIT SORTIE')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: ready ? _save : null, icon: const Icon(Icons.check), label: const Text('Save sortie')),
          ),
        ),
        body: !ready
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
                // ---- 1. like the paper logbook: date, aircraft, number, pilots
                Panel(
                  child: Column(children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event),
                      title: const Text('Sortie date'),
                      subtitle: Text(dmy(date)),
                      onTap: () async {
                        final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(1950), lastDate: DateTime.now().add(const Duration(days: 1)));
                        if (d != null) setState(() => date = d);
                      },
                    ),
                    if (active.isEmpty)
                      Row(children: [
                        const Expanded(child: Text('No aircraft yet. Add one first.')),
                        FilledButton(
                          onPressed: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => const AircraftForm()));
                            fleet = await Db.i.aircraft();
                            if (mounted) setState(() {});
                          },
                          child: const Text('Add aircraft'),
                        ),
                      ])
                    else
                      DropdownButtonFormField<String>(
                        value: acId,
                        isExpanded: true,
                        decoration: dec('Aircraft type'),
                        items: [for (final x in active) DropdownMenuItem(value: x.id, child: Text('${x.name}  -  ${x.engineLabel}'))],
                        onChanged: _pickAircraft,
                      ),
                    if (show('tail')) ...[
                      const SizedBox(height: 10),
                      SuggestField(label: 'Aircraft number / tail number', controller: number, options: tails, caps: TextCapitalization.characters, hint: 'pick from the list or search'),
                    ],
                    if (show('first')) ...[
                      const SizedBox(height: 10),
                      SuggestField(label: 'First pilot', controller: first, options: names),
                    ],
                    if (show('second')) ...[
                      const SizedBox(height: 10),
                      SuggestField(label: 'Second pilot', controller: second, options: names),
                    ],
                  ]),
                ),
                // ---- 2. exercise, approach, take-off and landing (the EXERCISE column)
                if (show('profile') || show('approach') || show('runway') || show('airfield') || show('notes'))
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Caps('Exercise'),
                      const SizedBox(height: 8),
                      if (show('profile')) ...[
                        TextField(controller: profile, onChanged: (_) => setState(() {}), decoration: dec('Name of exercise', hint: 'Type the exercise / profile name')),
                        const SizedBox(height: 10),
                      ],
                      if (show('approach')) ...[
                        TextField(controller: approach, onChanged: (_) => setState(() {}), decoration: dec('Type of approach', hint: 'e.g. ILS, VOR')),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: TextField(controller: ils, keyboardType: TextInputType.number, decoration: dec('ILS approaches (no.)'))),
                          const SizedBox(width: 10),
                          Expanded(child: TextField(controller: iap, keyboardType: TextInputType.number, decoration: dec('Other IAP (no.)'))),
                        ]),
                        const SizedBox(height: 10),
                      ],
                      if (show('runway')) ...[
                        TextField(controller: runway, onChanged: (_) => setState(() {}), textCapitalization: TextCapitalization.characters, decoration: dec('Runway', hint: 'e.g. 20')),
                        const SizedBox(height: 10),
                      ],
                      if (show('airfield')) ...[
                        AirportField(label: 'Takeoff airfield', initial: to, onChanged: (c) => _icaoChanged(false, c)),
                        const SizedBox(height: 10),
                        AirportField(label: 'Landing airfield', initial: ldg, onChanged: (c) => _icaoChanged(true, c)),
                        const SizedBox(height: 10),
                      ],
                      if (show('notes')) TextField(controller: notes, onChanged: (_) => setState(() {}), maxLines: 2, decoration: dec('Note (optional)')),
                      Builder(builder: (_) {
                        final ex = exerciseText(_build(), show: widget.sim ? <String>{...(a?.simCols ?? kSimDefault)} : null);
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(ex.isEmpty ? 'Logbook entry: EX(T/O-LDG)APP RWY,NOTE' : 'Logbook entry:  $ex', style: const TextStyle(fontSize: 12, color: C.violet)),
                        );
                      }),
                    ]),
                  ),
                // ---- duty and flight times (feed the fatigue meter)
                if (!widget.sim)
                  Fold(title: 'Duty times and fatigue', icon: Icons.bedtime, color: C.violet, child: Column(children: [_timesPanel(), _fatiguePanel()])),
                // ---- 3. the hour counters
                Fold(
                  title: 'Extra hours (NVG and more)',
                  icon: Icons.tune,
                  color: C.pink,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Separate hours such as NVG. They are not added to the sortie duration or to the totals.', style: TextStyle(fontSize: 11.5)),
                    for (final c in cols) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        key: ValueKey(c.id),
                        initialValue: extra[c.id] == null || extra[c.id] == 0 ? '' : fmtHm(extra[c.id]!),
                        keyboardType: TextInputType.datetime,
                        decoration: dec(c.currencyId.isEmpty ? c.name : '${c.name}  (renews its currency)', hint: 'HH:MM'),
                        autovalidateMode: AutovalidateMode.always,
                        validator: (t) => parseHm(t ?? '') == null ? 'Use HH:MM' : null,
                        onChanged: (t) {
                          final m = parseHm(t);
                          if (m == null) {
                            badCols.add(c.id);
                          } else {
                            badCols.remove(c.id);
                            extra[c.id] = m;
                          }
                        },
                      ),
                    ],
                    Row(children: [
                      TextButton(
                        onPressed: () async {
                          await addExtraCol(context);
                          await _loadExtra();
                        },
                        child: const Text('+ Add column'),
                      ),
                      if (cols.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => const ExtraColsScreen()));
                            await _loadExtra();
                          },
                          child: const Text('Manage columns'),
                        ),
                    ]),
                  ]),
                ),
                Panel(
                  child: a == null
                      ? const Text('Select an aircraft to see its flight-time counters.')
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const Caps('Flight time (HH:MM)'),
                            const Spacer(),
                            Text(a.engineLabel, style: const TextStyle(fontSize: 12)),
                          ]),
                          const SizedBox(height: 8),
                          RoleCounters(multi: a.multi, v: v, onChanged: () => setState(() {})),
                          const Divider(),
                          Row(children: [
                            const Caps('Sortie duration'),
                            const Spacer(),
                            Text(fmtHm(total), style: bigStyle(context, size: 30, color: Theme.of(context).colorScheme.primary)),
                          ]),
                          Text(a.multi ? 'Sum of the 6 counters above' : 'Sum of the 4 counters above', style: const TextStyle(fontSize: 11.5)),
                        ]),
                ),
                if (show('route') || show('instr'))
                  Fold(
                    title: 'Route and instrument hours',
                    icon: Icons.alt_route,
                    color: C.teal,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Route hours and instrument hours cannot be more than the sortie duration.', style: TextStyle(fontSize: 11.5)),
                      const SizedBox(height: 8),
                      if (show('route')) _extra('Route captain', rc, 0),
                      if (show('instr')) ...[
                        _extra('Simulated instrument', si, 1),
                        _extra('Actual instrument', ai, 2),
                      ],
                    ]),
                  ),
                if (show('clearance'))
                  Fold(
                    title: 'Clearance and currency update',
                    icon: Icons.verified,
                    color: C.green,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      TextField(decoration: dec('Search clearance', suffix: const Icon(Icons.search)), onChanged: (t) => setState(() => clearQ = t)),
                      if (eligible.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('No matching currencies for this aircraft and sortie type.')),
                      for (final c in elig)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: picked.contains(c.id),
                          title: Text(c.name),
                          subtitle: Text('${c.sourceLabel}  -  ${c.required} sortie(s) every ${c.validityDays} days'),
                          onChanged: (x) => setState(() => x == true ? picked.add(c.id) : picked.remove(c.id)),
                        ),
                    ]),
                  ),
              ]),
      ),
    );
  }
}
