import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'db.dart';
import 'logxl.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'platform/fsx.dart';

Widget aircraftAvatar(Aircraft a, {double r = 24}) => CircleAvatar(
      radius: r,
      backgroundImage: fsImage(a.photo),
      child: a.photo == null ? const Icon(Icons.flight) : null,
    );

class AircraftScreen extends StatefulWidget {
  const AircraftScreen({super.key});
  @override
  State<AircraftScreen> createState() => _AircraftScreenState();
}

class _AircraftScreenState extends State<AircraftScreen> {
  List<Aircraft> fleet = [];
  Map<String, Stats> stats = {};
  String? activeId;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, 'aircraft'));
  }

  Future<void> _load() async {
    final f = await Db.i.aircraft();
    final all = await Db.i.sorties();
    final act = await Db.i.activeAircraftId();
    if (!mounted) return;
    setState(() {
      activeId = f.any((a) => a.id == act) ? act : null;
      fleet = f;
      stats = {for (final a in f) a.id: Stats.of(all.where((s) => s.aircraftId == a.id))};
    });
  }

  Future<void> _open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...fleet]..sort((a, b) => stats[b.id]!.actual.compareTo(stats[a.id]!.actual));
    final top = sorted.isEmpty ? 1 : (stats[sorted.first.id]!.actual == 0 ? 1 : stats[sorted.first.id]!.actual);
    return HudPage(
      appBar: AppBar(title: const Text('AIRCRAFT'), actions: [
        IconButton(icon: const Icon(Icons.compare_arrows), onPressed: fleet.length < 2 ? null : () => _open(const AircraftCompare())),
      ]),
      fab: FloatingActionButton.extended(onPressed: () => _open(const AircraftForm()), icon: const Icon(Icons.add), label: const Text('Add aircraft')),
      body: fleet.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No aircraft yet. Tap Add aircraft.')))
          : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 90), children: [
              Panel(
                accent: C.green,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Caps('Active aircraft', color: C.green),
                  const SizedBox(height: 4),
                  const Text('The aircraft you are flying now. It is used for the monthly and progressive hours at the bottom of every Excel logbook page, and is pre-selected in new sorties.',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: activeId,
                    isExpanded: true,
                    decoration: dec('Which aircraft are you flying now?'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Not selected')),
                      for (final a in fleet) DropdownMenuItem<String?>(value: a.id, child: Text(a.name)),
                    ],
                    onChanged: (v) async {
                      await Db.i.setActiveAircraft(v);
                      if (mounted) setState(() => activeId = v);
                    },
                  ),
                ]),
              ),
              for (final a in sorted)
                Panel(
                  onTap: () => _open(AircraftDetail(aircraft: a)),
                  child: Column(children: [
                    Row(children: [
                      aircraftAvatar(a),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          Text('${a.engineLabel}${a.category.isEmpty ? '' : '  -  ${a.category}'}${a.active ? '' : '  -  inactive'}${a.id == activeId ? '  -  ACTIVE' : ''}', style: TextStyle(fontSize: 12, color: a.id == activeId ? C.green : null, fontWeight: a.id == activeId ? FontWeight.w700 : null)),
                        ]),
                      ),
                      Text(fmtHm(stats[a.id]!.actual), style: bigStyle(context, size: 26, color: Theme.of(context).colorScheme.primary)),
                    ]),
                    const SizedBox(height: 8),
                    HBar(stats[a.id]!.actual / top, C.cyan),
                    const SizedBox(height: 4),
                    Row(children: [
                      Text('${stats[a.id]!.nActual} sorties', style: const TextStyle(fontSize: 12)),
                      const Spacer(),
                      Text('Sim ${fmtHm(stats[a.id]!.sim)}', style: const TextStyle(fontSize: 12)),
                    ]),
                  ]),
                ),
            ]),
    );
  }
}

class AircraftForm extends StatefulWidget {
  final Aircraft? existing;
  const AircraftForm({super.key, this.existing});
  @override
  State<AircraftForm> createState() => _AircraftFormState();
}

class _AircraftFormState extends State<AircraftForm> {
  final name = TextEditingController(), cat = TextEditingController(), tailC = TextEditingController(), simType = TextEditingController();
  bool multi = false, active = true;
  String? photo;
  List<String> cats = [];
  List<String> tails = [];
  Set<String> simCols = {...kSimDefault};

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      name.text = e.name;
      cat.text = e.category;
      multi = e.multi;
      active = e.active;
      photo = e.photo;
      simType.text = e.simType;
      simCols = {...e.simCols};
      Db.i.tails(e.id).then((t) => mounted ? setState(() => tails = t) : null);
    }
    Db.i.categories().then((c) => mounted ? setState(() => cats = c) : null);
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 85);
    if (x == null) return;
    final path = await savePickedPhoto(x);
    if (mounted) setState(() => photo = path);
  }

  void _addTail() {
    final t = tailC.text.trim();
    if (t.isEmpty) return;
    if (!tails.any((x) => x.toLowerCase() == t.toLowerCase())) setState(() => tails.add(t));
    tailC.clear();
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) return snack(context, 'Enter the aircraft name / type');
    _addTail();
    final id = widget.existing?.id ?? uuid.v4();
    await Db.i.saveAircraft(Aircraft(
      id: id,
      name: name.text.trim(),
      category: cat.text.trim(),
      multi: multi,
      photo: photo,
      active: active,
      simType: simType.text.trim(),
      simCols: simCols.toList(),
    ));
    await Db.i.setTails(id, tails);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: Text(widget.existing == null ? 'NEW AIRCRAFT' : 'EDIT AIRCRAFT')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Save aircraft')),
          ),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
          Panel(
            child: Column(children: [
              Center(
                child: GestureDetector(
                  onTap: _photo,
                  child: Stack(alignment: Alignment.bottomRight, children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundImage: fsImage(photo),
                      child: photo == null ? const Icon(Icons.flight, size: 40) : null,
                    ),
                    const CircleAvatar(radius: 14, child: Icon(Icons.photo_camera, size: 16)),
                  ]),
                ),
              ),
              const SizedBox(height: 14),
              TextField(controller: name, decoration: dec('Aircraft name / type', hint: 'e.g. C-130')),
              const SizedBox(height: 10),
              TextField(controller: cat, decoration: dec('Category', hint: 'e.g. Transport')),
              if (cats.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 6, children: [for (final c in cats) ActionChip(label: Text(c), onPressed: () => setState(() => cat.text = c))]),
                ),
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Caps('Engine configuration'),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Single-engine'), icon: Icon(Icons.looks_one_outlined)),
                  ButtonSegment(value: true, label: Text('Multi-engine'), icon: Icon(Icons.looks_two_outlined)),
                ],
                selected: {multi},
                onSelectionChanged: (s) => setState(() => multi = s.first),
              ),
              const SizedBox(height: 6),
              Text(multi ? 'Sortie form: Dual, First pilot and Second pilot (day and night) = 6 counters.' : 'Sortie form: Dual and Solo (day and night) = 4 counters.',
                  style: const TextStyle(fontSize: 12)),
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Caps('Tail / serial numbers'),
              const SizedBox(height: 4),
              const Text('Add every airframe of this type. In the logbook you pick the number from a list or search it.', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: tailC, textCapitalization: TextCapitalization.characters, decoration: dec('Tail number'), onSubmitted: (_) => _addTail())),
                const SizedBox(width: 8),
                IconButton.filled(onPressed: _addTail, icon: const Icon(Icons.add)),
              ]),
              if (tails.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final t in tails) InputChip(label: Text(t), onDeleted: () => setState(() => tails.remove(t))),
                  ]),
                ),
            ]),
          ),
          Fold(
            title: 'Simulator logbook for this aircraft',
            icon: Icons.view_in_ar,
            color: C.violet,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: simType, decoration: dec('Simulator type', hint: 'e.g. C-130J full flight simulator')),
              const SizedBox(height: 8),
              const Text('Choose which entries of the flying logbook you want in the simulator logbook of this aircraft. The flight-time counters are always included.',
                  style: TextStyle(fontSize: 12)),
              for (final e in kSimFields.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(e.value),
                  value: simCols.contains(e.key),
                  onChanged: (v) => setState(() => v == true ? simCols.add(e.key) : simCols.remove(e.key)),
                ),
            ]),
          ),
          Panel(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
              subtitle: const Text('Inactive aircraft are hidden from new sortie entry; old sorties stay.'),
              value: active,
              onChanged: (v) => setState(() => active = v),
            ),
          ),
        ]),
      );
}

class AircraftDetail extends StatefulWidget {
  final Aircraft aircraft;
  const AircraftDetail({super.key, required this.aircraft});
  @override
  State<AircraftDetail> createState() => _AircraftDetailState();
}

class _AircraftDetailState extends State<AircraftDetail> {
  late Aircraft a = widget.aircraft;
  List<Sortie> rows = [];
  Period per = Period.preset('all');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.i.sorties(from: per.f, to: per.t, aircraftId: a.id);
    if (mounted) setState(() => rows = r);
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Expanded(child: Text(k)), Text(v, style: const TextStyle(fontWeight: FontWeight.w600))]),
      );

  @override
  Widget build(BuildContext context) {
    final st = Stats.of(rows);
    return HudPage(
      appBar: AppBar(title: Text(a.name.toUpperCase()), actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => AircraftForm(existing: a)));
            final all = await Db.i.aircraft();
            a = all.firstWhere((x) => x.id == a.id, orElse: () => a);
            _load();
          },
        ),
        IconButton(
          tooltip: 'Preview logbook pages in the app',
          icon: const Icon(Icons.visibility_outlined),
          onPressed: rows.isEmpty ? null : () => exportLogbookExcel(context, sim: false, aircraftId: a.id, from: per.from, preview: true),
        ),
        IconButton(
          tooltip: 'Export to Excel (logbook pages)',
          icon: const Icon(Icons.table_view_outlined),
          onPressed: rows.isEmpty ? null : () => exportLogbookExcel(context, sim: false, aircraftId: a.id, from: per.from),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        PeriodBar(value: per, onChanged: (p) {
          per = p;
          _load();
        }),
        const SizedBox(height: 10),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [aircraftAvatar(a, r: 28), const SizedBox(width: 12), Expanded(child: Text('${a.engineLabel}${a.category.isEmpty ? '' : '  -  ${a.category}'}'))]),
            const SizedBox(height: 10),
            const Caps('Total flying hours'),
            Text(fmtHm(st.actual), style: bigStyle(context, size: 44)),
            _kv('Actual flying', fmtHm(st.actual)),
            _kv('Simulator', fmtHm(st.sim)),
            _kv('Sorties (actual / sim)', '${st.nActual} / ${st.nSim}'),
            _kv('Last sortie', st.last == null ? '-' : dmy(st.last!)),
          ]),
        ),
        Fold(
          title: 'Hours by type',
          icon: Icons.bar_chart,
          color: C.cyan,
          open: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kv('Day (all)', fmtHm(st.day)),
            _kv('Night (all)', fmtHm(st.night)),
            const Divider(),
            _kv('Dual day', fmtHm(st.v[0])),
            _kv('Dual night', fmtHm(st.v[1])),
            if (a.multi) ...[
              _kv('First pilot day', fmtHm(st.v[4])),
              _kv('First pilot night', fmtHm(st.v[5])),
              _kv('Second pilot day', fmtHm(st.v[6])),
              _kv('Second pilot night', fmtHm(st.v[7])),
            ] else ...[
              _kv('Solo day', fmtHm(st.v[2])),
              _kv('Solo night', fmtHm(st.v[3])),
            ],
            const Divider(),
            _kv('Emulated (simulated) instrument flying', fmtHm(st.simInstr)),
            _kv('Actual instrument flying', fmtHm(st.act)),
            _kv('Route captain', fmtHm(st.rc)),
          ]),
        ),
        const Caps('Sortie history'),
        const SizedBox(height: 6),
        if (rows.isEmpty) const Text('No sorties in this period.'),
        for (final s in rows)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(s.sim ? Icons.view_in_ar_outlined : Icons.flight_takeoff),
            title: Text(s.opening ? 'Brought forward - ${dmy(s.date)}' : '${dmy(s.date)}  ${s.aircraftNumber}${s.draft ? '  (draft)' : ''}'),
            subtitle: Text(s.opening ? 'Opening balance from initial setup' : s.profile),
            trailing: Text(fmtHm(s.total), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

class AircraftCompare extends StatefulWidget {
  const AircraftCompare({super.key});
  @override
  State<AircraftCompare> createState() => _AircraftCompareState();
}

class _AircraftCompareState extends State<AircraftCompare> {
  List<Aircraft> fleet = [];
  List<Sortie> sorties = [];
  Set<String> sel = {};
  String cat = '';
  Period per = Period.preset('all');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await Db.i.aircraft();
    final s = await Db.i.sorties(from: per.f, to: per.t);
    if (mounted) setState(() {
      fleet = f;
      sorties = s;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cats = {for (final a in fleet) if (a.category.isNotEmpty) a.category}.toList();
    final vis = fleet.where((a) => cat.isEmpty || a.category == cat).toList();
    final shown = vis.where((a) => sel.isEmpty || sel.contains(a.id)).toList();
    final stats = {for (final a in shown) a.id: Stats.of(sorties.where((s) => s.aircraftId == a.id))};
    final top = stats.values.fold<int>(1, (m, s) => s.actual > m ? s.actual : m);
    return HudPage(
      appBar: AppBar(title: const Text('COMPARE AIRCRAFT')),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        PeriodBar(value: per, onChanged: (p) {
          per = p;
          _load();
        }),
        const SizedBox(height: 8),
        if (cats.isNotEmpty)
          DropdownButtonFormField<String>(
            value: cat,
            decoration: dec('Aircraft category'),
            items: [const DropdownMenuItem(value: '', child: Text('All categories')), for (final c in cats) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => cat = v ?? ''),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          for (final a in vis) FilterChip(label: Text(a.name), selected: sel.contains(a.id), onSelected: (x) => setState(() => x ? sel.add(a.id) : sel.remove(a.id))),
        ]),
        const SizedBox(height: 10),
        for (final a in shown)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(a.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))), Text(fmtHm(stats[a.id]!.actual), style: bigStyle(context, size: 24, color: Theme.of(context).colorScheme.primary))]),
              const SizedBox(height: 6),
              HBar(stats[a.id]!.actual / top, C.cyan),
              const SizedBox(height: 6),
              Text('Actual ${fmtHm(stats[a.id]!.actual)}  |  Sim ${fmtHm(stats[a.id]!.sim)}  |  ${stats[a.id]!.n} sorties'),
              Text('Day ${fmtHm(stats[a.id]!.day)}  |  Night ${fmtHm(stats[a.id]!.night)}'),
              Text('Last sortie: ${stats[a.id]!.last == null ? '-' : dmy(stats[a.id]!.last!)}'),
            ]),
          ),
      ]),
    );
  }
}
