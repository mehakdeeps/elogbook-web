import 'package:flutter/material.dart';
import 'auth.dart';
import 'db.dart';
import 'extra.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// CAT IR categories a pilot can hold.
const kCatIr = ['W', 'CW', 'CG', 'BG', 'BMG', 'AMG', 'C', 'B', 'A', 'UNCAT'];

class RuleResult {
  final CatRule rule;
  final int done; // everything counted (own hours + credited hours)
  final int extra; // part of [done] that was credited from other hours (simulator, co-pilot ...)
  RuleResult(this.rule, this.done, [this.extra = 0]);
  bool get met => done >= rule.target;
  int get remaining => done >= rule.target ? 0 : rule.target - done;
  String fmt(int v) => rule.isCount ? '$v' : fmtHm(v);
}

class SetResult {
  final CatSet info;
  final List<RuleResult> members;
  SetResult(this.info, this.members);
  int get metCount => members.where((e) => e.met).length;
  int get need => info.need > members.length ? members.length : info.need;
  bool get met => metCount >= need;
}

class CatReport {
  final String cat;
  final List<RuleResult> results;
  final List<SetResult> sets;
  CatReport(this.cat, this.results, this.sets);
  bool get hasRules => results.isNotEmpty;

  Set<String> get _inSets => {for (final s in sets) ...s.info.ruleIds};
  List<RuleResult> get required => results.where((e) => e.rule.mode == 'must' && !_inSets.contains(e.rule.id)).toList();
  List<RuleResult> get optional => results.where((e) => e.rule.mode == 'opt' && !_inSets.contains(e.rule.id)).toList();

  /// Every required item met and every "any N of" set satisfied. Optional items never block.
  bool get met {
    final req = required;
    if (req.isEmpty && sets.isEmpty) return false;
    for (final r in req) {
      if (!r.met) return false;
    }
    for (final s in sets) {
      if (!s.met) return false;
    }
    return true;
  }
}

int _val(String m, Sortie s, Map<String, Map<String, int>> xv) {
  if (m.startsWith('x:')) return s.opening ? 0 : (xv[s.id]?[m.substring(2)] ?? 0);
  switch (m) {
    case 'total':
      return s.total;
    case 'pilot':
      return s.v[2] + s.v[3] + s.v[4] + s.v[5];
    case 'pilot_day':
      return s.v[2] + s.v[4];
    case 'pilot_night':
      return s.v[3] + s.v[5];
    case 'copilot':
      return s.v[6] + s.v[7];
    case 'copilot_day':
      return s.v[6];
    case 'copilot_night':
      return s.v[7];
    case 'dual':
      return s.v[0] + s.v[1];
    case 'dual_day':
      return s.v[0];
    case 'dual_night':
      return s.v[1];
    case 'day':
      return s.day;
    case 'night':
      return s.night;
    case 'actual_instr':
      return s.actInstr;
    case 'sim_instr':
      return s.simInstr;
    case 'route':
      return s.routeCaptain;
    case 'ils':
      return s.ils;
    case 'iap':
      return s.iap;
    case 'sorties':
      return s.opening ? 0 : 1;
  }
  return 0;
}

/// Works out how much of every requirement of one category the pilot has done.
Future<CatReport> evalCat(String cat) async {
  final rules = await Db.i.catRules(cat);
  final sets = await Db.i.catSets(cat);
  final fleet = await Db.i.aircraft();
  final catOf = {for (final a in fleet) a.id: a.category};
  final all = await Db.i.sorties(withDrafts: false);
  final now = DateTime.now();
  await refreshExtraMetrics();
  final xb = await ExtraBook.load();

  // previous hours of a custom column (not part of any sortie): only when the requirement is not limited to the last N months
  int openingOf(CatRule r, String metric, String src) {
    final c = metric.startsWith('x:') ? xb.col(metric.substring(2)) : null;
    if (c == null) return 0;
    var t = 0;
    for (final sim in [false, true]) {
      if (src == 'actual' && sim) continue;
      if (src == 'sim' && !sim) continue;
      if (r.aircraftId.isNotEmpty) {
        t += xb.openFor(c, sim, r.aircraftId);
      } else if (r.aircraftCat.isNotEmpty) {
        for (final a in fleet) {
          if (a.category == r.aircraftCat) t += xb.openFor(c, sim, a.id);
        }
      } else {
        t += xb.openAll(c, sim);
      }
    }
    return t;
  }

  int sum(CatRule r, String metric, String src, DateTime? from) {
    var t = 0;
    for (final s in all) {
      if (from != null && s.date.isBefore(from)) continue;
      if (src == 'actual' && s.sim) continue;
      if (src == 'sim' && !s.sim) continue;
      if (r.aircraftId.isNotEmpty && s.aircraftId != r.aircraftId) continue;
      if (r.aircraftCat.isNotEmpty && catOf[s.aircraftId] != r.aircraftCat) continue;
      t += _val(metric, s, xb.vals);
    }
    if (from == null) t += openingOf(r, metric, src);
    return t;
  }

  final out = <RuleResult>[];
  for (final r in rules) {
    final from = r.months > 0 ? DateTime(now.year, now.month - r.months, now.day) : null;
    final base = sum(r, r.metric, r.source, from);
    var extra = 0;
    if (!r.isCount) {
      for (final c in r.credits) {
        final raw = sum(r, c.metric, c.src, from);
        var cr = (raw * c.pct / 100).round();
        if (c.cap > 0) {
          final lim = c.capPct ? (r.target * c.cap / 100).round() : c.cap;
          if (cr > lim) cr = lim;
        }
        extra += cr;
      }
    }
    out.add(RuleResult(r, base + extra, extra));
  }
  final byId = {for (final r in out) r.rule.id: r};
  final sr = <SetResult>[];
  for (final s in sets) {
    final m = [for (final id in s.ruleIds) if (byId.containsKey(id)) byId[id]!];
    if (m.isNotEmpty) sr.add(SetResult(s, m));
  }
  return CatReport(cat, out, sr);
}

String _acScope(CatRule r, Map<String, String> names) {
  if (r.aircraftId.isNotEmpty) return 'on ${names[r.aircraftId] ?? 'selected aircraft'}';
  if (r.aircraftCat.isNotEmpty) return 'on ${r.aircraftCat} aircraft';
  return 'on any aircraft';
}

String creditText(CatCredit c) {
  final what = metricInfo(c.metric)?.label ?? c.metric;
  final cap = c.cap <= 0 ? 'no limit' : (c.capPct ? 'max ${c.cap}% of the requirement' : 'max ${fmtHm(c.cap)} h');
  return '${c.pct}% of ${kSources[c.src] ?? c.src} - $what ($cap)';
}

/// Short plain-language description of one requirement.
String ruleText(CatRule r, [Map<String, String> names = const {}]) {
  final what = metricInfo(r.metric)?.label ?? r.metric;
  final amount = r.isCount ? '${r.target}' : '${fmtHm(r.target)} h';
  final win = r.months == 0 ? 'in total' : 'in the last ${r.months} months';
  final name = r.title.isEmpty ? what : r.title;
  final src = r.source == 'actual' ? '' : ' (${kSources[r.source]})';
  return '$name$src: $amount - ${_acScope(r, names)}, $win';
}

/// Progress list for one category: used on the Clearance page.
class CatProgress extends StatelessWidget {
  final CatReport rep;
  const CatProgress(this.rep, {super.key});

  Widget _row(BuildContext c, RuleResult r) {
    final col = r.met ? C.green : C.amber;
    final what = r.rule.title.isEmpty ? (metricInfo(r.rule.metric)?.label ?? '') : r.rule.title;
    final ac = r.rule.aircraftId.isNotEmpty ? 'selected aircraft' : (r.rule.aircraftCat.isEmpty ? 'any aircraft' : r.rule.aircraftCat);
    final win = r.rule.months == 0 ? 'total' : 'last ${r.rule.months} months';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(what, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(r.met ? 'COMPLETE' : '${r.fmt(r.remaining)} left', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: col)),
        ]),
        const SizedBox(height: 4),
        HBar(r.rule.target == 0 ? 1 : r.done / r.rule.target, col),
        const SizedBox(height: 2),
        Text('${r.fmt(r.done)} of ${r.fmt(r.rule.target)}  -  $ac, $win', style: const TextStyle(fontSize: 11.5)),
        if (r.extra > 0) Text('includes ${fmtHm(r.extra)} credited from other hours', style: const TextStyle(fontSize: 11, color: C.violet)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!rep.hasRules) {
      return const Text('No requirements defined for this category yet. Add them in Settings > CAT IR requirements.', style: TextStyle(fontSize: 12.5));
    }
    final must = rep.required, opt = rep.optional;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (must.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.only(top: 4), child: Caps('Required - all of these')),
        for (final r in must) _row(context, r),
      ],
      for (final s in rep.sets) ...[
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Caps('Any ${s.need} of ${s.members.length}${s.info.title.isEmpty ? '' : '  -  ${s.info.title}'}  (${s.metCount} done)', color: C.violet),
        ),
        for (final r in s.members) _row(context, r),
      ],
      if (opt.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.only(top: 10), child: Caps('Optional - does not block', color: Colors.grey)),
        for (final r in opt) _row(context, r),
      ],
    ]);
  }
}

// ----------------------------------------------------------------- settings editor

class CatIrScreen extends StatefulWidget {
  const CatIrScreen({super.key});
  @override
  State<CatIrScreen> createState() => _CatIrScreenState();
}

class _CatIrScreenState extends State<CatIrScreen> {
  String cat = 'W';
  List<CatRule> rules = [];
  List<CatSet> sets = [];
  List<Aircraft> fleet = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final pr = await Db.i.profile();
    final mine = (pr['cat_ir'] as String?) ?? '';
    if (kCatIr.contains(mine)) cat = mine;
    await _load();
  }

  Future<void> _load() async {
    await refreshExtraMetrics();
    final r = await Db.i.catRules(cat);
    final s = await Db.i.catSets(cat);
    final f = await Db.i.aircraft();
    if (mounted) {
      setState(() {
        rules = r;
        sets = s;
        fleet = f;
      });
    }
  }

  Map<String, String> get names => {for (final a in fleet) a.id: a.name};

  Future<void> _edit([CatRule? r]) async {
    final res = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => CatRuleForm(cat: cat, existing: r, fleet: fleet)));
    if (res == true) _load();
  }

  Future<void> _editSet([CatSet? ex]) async {
    final others = sets.where((s) => s.id != ex?.id).expand((s) => s.ruleIds).toSet();
    final cand = rules.where((r) => !others.contains(r.id)).toList();
    final picked = <String>{...?ex?.ruleIds};
    picked.removeWhere((id) => !cand.any((r) => r.id == id));
    var need = ex?.need ?? 1;
    final title = TextEditingController(text: ex?.title ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (c, setS) {
        if (picked.isNotEmpty && need > picked.length) need = picked.length;
        return AlertDialog(
          title: Text(ex == null ? 'Any N of these' : 'Edit this set'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(controller: title, decoration: dec('Label (optional)', hint: 'e.g. Pilot or co-pilot hours')),
                const SizedBox(height: 10),
                const Text('Tick the requirements that are alternatives of each other:', style: TextStyle(fontSize: 12.5)),
                for (final r in cand)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: picked.contains(r.id),
                    title: Text(ruleText(r, names), style: const TextStyle(fontSize: 13)),
                    onChanged: (v) => setS(() {
                      if (v == true) {
                        picked.add(r.id);
                      } else {
                        picked.remove(r.id);
                      }
                    }),
                  ),
                const SizedBox(height: 8),
                if (picked.length >= 2)
                  DropdownButtonFormField<int>(
                    value: need.clamp(1, picked.length).toInt(),
                    decoration: dec('How many must be completed'),
                    items: [for (var i = 1; i <= picked.length; i++) DropdownMenuItem(value: i, child: Text('Any $i of ${picked.length}'))],
                    onChanged: (v) => setS(() => need = v ?? 1),
                  )
                else
                  const Text('Tick at least two requirements.', style: TextStyle(fontSize: 12, color: C.amber)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: picked.length >= 2 ? () => Navigator.pop(d, true) : null, child: const Text('Save')),
          ],
        );
      }),
    );
    if (ok != true) return;
    await Db.i.saveCatSet(CatSet(
      id: ex?.id ?? uuid.v4(),
      cat: cat,
      title: title.text.trim(),
      need: need.clamp(1, picked.length).toInt(),
      ruleIds: picked.toList(),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final inSet = {for (final s in sets) ...s.ruleIds};
    return HudPage(
      appBar: AppBar(title: const Text('CAT IR REQUIREMENTS')),
      fab: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text('Add for $cat')),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 90), children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in kCatIr)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(c),
                  selected: cat == c,
                  onSelected: (_) {
                    cat = c;
                    _load();
                  },
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        const Text(
            '1. Add every requirement of this category (each one is Required or Optional).\n'
            '2. If some of them are alternatives, tap "Any N of these" and tick them, e.g. any 1 of items 1 and 2, and any 1 of items 3 and 4.\n'
            'The Clearance page then shows what is still left.',
            style: TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        if (rules.isEmpty) const Panel(child: Text('No requirements for this category yet. Tap Add.')),
        for (final r in rules)
          Panel(
            accent: inSet.contains(r.id) ? C.violet : (r.mode == 'opt' ? Colors.grey : null),
            onTap: () => _edit(r),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ruleText(r, names), style: const TextStyle(fontWeight: FontWeight.w600)),
                  for (final c in r.credits) Text('+ ${creditText(c)}', style: const TextStyle(fontSize: 11.5, color: C.violet)),
                  Text(
                    inSet.contains(r.id) ? 'PART OF AN "ANY N OF" SET' : (r.mode == 'opt' ? 'OPTIONAL' : 'REQUIRED'),
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                        color: inSet.contains(r.id) ? C.violet : (r.mode == 'opt' ? Colors.grey : C.cyan)),
                  ),
                ]),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirmDelete(context, 'this requirement')) {
                    await Db.i.deleteCatRule(r.id);
                    _load();
                  }
                },
              ),
            ]),
          ),
        const SizedBox(height: 6),
        Row(children: [
          const Expanded(child: Caps('Any N of these (alternatives)', color: C.violet)),
          OutlinedButton.icon(
            onPressed: rules.where((r) => !inSet.contains(r.id)).length >= 2 || sets.isNotEmpty ? () => _editSet() : null,
            icon: const Icon(Icons.call_split, size: 18),
            label: const Text('Add set'),
          ),
        ]),
        const SizedBox(height: 8),
        if (sets.isEmpty) const Text('No sets yet. Create one when only some of your requirements must be completed.', style: TextStyle(fontSize: 12.5)),
        for (final s in sets)
          Panel(
            accent: C.violet,
            onTap: () => _editSet(s),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ANY ${s.need} OF ${s.ruleIds.length}${s.title.isEmpty ? '' : '  -  ${s.title}'}', style: const TextStyle(fontWeight: FontWeight.w700, color: C.violet, letterSpacing: .5)),
                  for (final id in s.ruleIds)
                    for (final r in rules.where((x) => x.id == id)) Text('-  ${ruleText(r, names)}', style: const TextStyle(fontSize: 12)),
                ]),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirmDelete(context, 'this set (the requirements stay, as Required)')) {
                    await Db.i.deleteCatSet(s.id);
                    _load();
                  }
                },
              ),
            ]),
          ),
      ]),
    );
  }
}

class CatRuleForm extends StatefulWidget {
  final String cat;
  final CatRule? existing;
  final List<Aircraft> fleet;
  const CatRuleForm({super.key, required this.cat, this.existing, required this.fleet});
  @override
  State<CatRuleForm> createState() => _CatRuleFormState();
}

class _CatRuleFormState extends State<CatRuleForm> {
  final title = TextEditingController(), target = TextEditingController(), months = TextEditingController(text: '0');
  String metric = 'total', source = 'actual', scope = 'any', mode = 'must';
  List<CatCredit> credits = [];

  @override
  void initState() {
    super.initState();
    refreshExtraMetrics().then((_) {
      if (mounted) setState(() {});
    });
    final e = widget.existing;
    if (e != null) {
      title.text = e.title;
      metric = e.metric;
      source = e.source;
      mode = e.mode;
      months.text = '${e.months}';
      scope = e.aircraftId.isNotEmpty ? 'ac:${e.aircraftId}' : (e.aircraftCat.isNotEmpty ? 'cat:${e.aircraftCat}' : 'any');
      credits = [for (final c in e.credits) CatCredit(metric: c.metric, src: c.src, pct: c.pct, cap: c.cap, capPct: c.capPct)];
      target.text = e.isCount ? '${e.target}' : _hoursText(e.target);
    }
  }

  String _hoursText(int minutes) => minutes % 60 == 0 ? '${minutes ~/ 60}' : (minutes / 60).toStringAsFixed(2);

  bool get isCount => metricInfo(metric)?.count ?? false;

  Map<String, MetricInfo> get _metrics {
    final m = allMetrics();
    if (!m.containsKey(metric)) m[metric] = const MetricInfo('Custom column');
    return m;
  }

  List<DropdownMenuItem<String>> get _scopeItems {
    final cats = {for (final a in widget.fleet) if (a.category.isNotEmpty) a.category};
    return [
      const DropdownMenuItem(value: 'any', child: Text('Any aircraft')),
      for (final c in cats) DropdownMenuItem(value: 'cat:$c', child: Text('All $c aircraft')),
      for (final a in widget.fleet) DropdownMenuItem(value: 'ac:${a.id}', child: Text(a.name)),
    ];
  }

  Future<void> _save() async {
    final t = double.tryParse(target.text.trim().replaceAll(',', '.'));
    if (t == null || t <= 0) return snack(context, 'Enter the required amount');
    var acId = '', acCat = '';
    if (scope.startsWith('ac:')) acId = scope.substring(3);
    if (scope.startsWith('cat:')) acCat = scope.substring(4);
    final r = CatRule(
      id: widget.existing?.id ?? uuid.v4(),
      cat: widget.cat,
      title: title.text.trim(),
      metric: metric,
      source: isCount ? (source == 'both' ? 'actual' : source) : source,
      aircraftCat: acCat,
      aircraftId: acId,
      mode: mode,
      months: int.tryParse(months.text.trim()) ?? 0,
      target: isCount ? t.round() : (t * 60).round(),
      credits: isCount ? [] : credits,
    );
    await Db.i.saveCatRule(r);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _editCredit([int? idx]) async {
    final ex = idx == null ? CatCredit() : credits[idx];
    var m = ex.metric, src = ex.src, capKind = ex.cap <= 0 ? 'none' : (ex.capPct ? 'pct' : 'hrs');
    final pct = TextEditingController(text: '${ex.pct}');
    final cap = TextEditingController(text: ex.cap <= 0 ? '' : (ex.capPct ? '${ex.cap}' : _hoursText(ex.cap)));
    final hourMetrics = allMetrics().entries.where((e) => !e.value.count).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Also count these hours'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: src,
                isExpanded: true,
                decoration: dec('Taken from'),
                items: const [
                  DropdownMenuItem(value: 'actual', child: Text('Actual aircraft')),
                  DropdownMenuItem(value: 'sim', child: Text('Simulator')),
                ],
                onChanged: (v) => setS(() => src = v ?? 'sim'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: m,
                isExpanded: true,
                decoration: dec('Which hours'),
                items: [for (final e in hourMetrics) DropdownMenuItem(value: e.key, child: Text(e.value.label, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setS(() => m = v ?? 'pilot'),
              ),
              const SizedBox(height: 10),
              TextField(controller: pct, keyboardType: TextInputType.number, decoration: dec('Percentage counted', hint: '100 = full, 15 = 15 %')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: capKind,
                isExpanded: true,
                decoration: dec('Limit'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('No limit')),
                  DropdownMenuItem(value: 'pct', child: Text('Maximum % of this requirement')),
                  DropdownMenuItem(value: 'hrs', child: Text('Maximum hours')),
                ],
                onChanged: (v) => setS(() => capKind = v ?? 'none'),
              ),
              if (capKind != 'none') ...[
                const SizedBox(height: 10),
                TextField(controller: cap, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec(capKind == 'pct' ? 'Maximum (%)' : 'Maximum (hours)', hint: capKind == 'pct' ? 'e.g. 20' : 'e.g. 15')),
              ],
              const SizedBox(height: 8),
              const Text('Examples: 100 % of simulator first-pilot hours, max 20 % of the requirement; 15 % of co-pilot hours, max 15 hours.',
                  style: TextStyle(fontSize: 11.5)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final p = (int.tryParse(pct.text.trim()) ?? 100).clamp(1, 100).toInt();
    final cv = double.tryParse(cap.text.trim().replaceAll(',', '.')) ?? 0;
    final c = CatCredit(
      metric: m,
      src: src,
      pct: p,
      cap: capKind == 'none' || cv <= 0 ? 0 : (capKind == 'pct' ? cv.round() : (cv * 60).round()),
      capPct: capKind != 'hrs',
    );
    setState(() {
      if (idx == null) {
        credits.add(c);
      } else {
        credits[idx] = c;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scopes = _scopeItems;
    if (!scopes.any((e) => e.value == scope)) scope = 'any';
    return HudPage(
      appBar: AppBar(title: Text('${widget.existing == null ? 'NEW' : 'EDIT'} REQUIREMENT - ${widget.cat}')),
      bottom: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Save requirement')),
        ),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
        Panel(
          child: Column(children: [
            DropdownButtonFormField<String>(
              value: metric,
              isExpanded: true,
              decoration: dec('Type of hours'),
              items: [for (final e in _metrics.entries) DropdownMenuItem(value: e.key, child: Text(e.value.label, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => metric = v ?? 'total'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: source,
              isExpanded: true,
              decoration: dec('Flown in'),
              items: [for (final e in kSources.entries) if (!(isCount && e.key == 'both')) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => source = v ?? 'actual'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: target,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: dec(isCount ? 'Required number' : 'Required hours', hint: isCount ? 'e.g. 50' : 'e.g. 100 or 12.5'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: scope,
              isExpanded: true,
              decoration: dec('On aircraft'),
              items: scopes,
              onChanged: (v) => setState(() => scope = v ?? 'any'),
            ),
            const SizedBox(height: 10),
            TextField(controller: months, keyboardType: TextInputType.number, decoration: dec('Within last (months)', hint: '0 = all time, 12 = last twelve months')),
          ]),
        ),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Caps('Is this item'),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'must', label: Text('Required')),
                ButtonSegment(value: 'opt', label: Text('Optional')),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
            const SizedBox(height: 8),
            Text(
                mode == 'must'
                    ? 'Required: the pilot must complete this item.'
                    : 'Optional: shown on the Clearance page but it does not stop the category from being complete.',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            const Text('For "any 1 of these 2" style choices, save the items first and then use "Any N of these" on the requirements list.', style: TextStyle(fontSize: 11.5)),
          ]),
        ),
        if (!isCount)
          Fold(
            title: 'Other hours that also count',
            icon: Icons.add_circle_outline,
            color: C.violet,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('For example simulator hours or co-pilot hours that are credited towards this requirement, with a limit.', style: TextStyle(fontSize: 12)),
              for (var i = 0; i < credits.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(creditText(credits[i]), style: const TextStyle(fontSize: 13)),
                  onTap: () => _editCredit(i),
                  trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => credits.removeAt(i))),
                ),
              if (credits.length < 3)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(onPressed: () => _editCredit(), icon: const Icon(Icons.add), label: const Text('Add counted hours')),
                ),
            ]),
          ),
        Panel(child: TextField(controller: title, decoration: dec('Label (optional)', hint: 'shown on the Clearance page'))),
      ]),
    );
  }
}
