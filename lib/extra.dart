import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'db.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// User-named hour columns (e.g. NVG), stored in each pilot's own database.
/// They are SEPARATE hours: they never add to the flying or simulator totals.
class ExtraCol {
  final String id, name, currencyId;

  /// Previous hours that are not tied to an aircraft (flying / simulator).
  final int openAct, openSim;
  const ExtraCol(this.id, this.name, this.currencyId, this.openAct, this.openSim);
  String get metric => 'x:$id';
}

Future<List<ExtraCol>> extraCols() async => [
      for (final r in await Db.i.db.query('extra_cols', orderBy: 'name COLLATE NOCASE'))
        ExtraCol(r['id'] as String, (r['name'] as String?) ?? '', (r['currency_id'] as String?) ?? '', (r['open_act'] as int?) ?? 0, (r['open_sim'] as int?) ?? 0)
    ];

/// sortie id -> column id -> minutes
Future<Map<String, Map<String, int>>> extraValues() async {
  final out = <String, Map<String, int>>{};
  for (final r in await Db.i.db.query('extra_vals')) {
    (out[r['sortie_id'] as String] ??= {})[r['col_id'] as String] = (r['minutes'] as int?) ?? 0;
  }
  return out;
}

Future<void> saveExtraValues(String sortieId, Map<String, int> v) => Db.i.db.transaction((t) async {
      await t.delete('extra_vals', where: 'sortie_id = ?', whereArgs: [sortieId]);
      for (final e in v.entries) {
        if (e.value > 0) await t.insert('extra_vals', {'sortie_id': sortieId, 'col_id': e.key, 'minutes': e.value});
      }
    });

/// "2:30" or "2" -> minutes; null if not understood
int? parseHm(String s) {
  if (s.trim().isEmpty) return 0;
  final m = RegExp(r'^(\d{1,5})(?::([0-5]?\d))?$').firstMatch(s.trim());
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2] ?? '0');
}

/// Everything about the custom columns, loaded once: the columns, the hours of every sortie
/// and the previous hours (brought forward) of each column, per aircraft and not tied to an aircraft.
class ExtraBook {
  final List<ExtraCol> cols;
  final Map<String, Map<String, int>> vals;
  final Map<String, int> _open; // 'colId|aircraftId|sim' -> minutes
  ExtraBook._(this.cols, this.vals, this._open);

  static Future<ExtraBook> load() async {
    final open = <String, int>{};
    for (final r in await Db.i.db.query('extra_open')) {
      open['${r['col_id']}|${r['aircraft_id']}|${(r['sim'] as int?) ?? 0}'] = (r['minutes'] as int?) ?? 0;
    }
    return ExtraBook._(await extraCols(), await extraValues(), open);
  }

  bool get isEmpty => cols.isEmpty;
  ExtraCol? col(String id) {
    for (final c in cols) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Minutes of column [c] in one sortie.
  int of(Sortie s, ExtraCol c) => s.opening ? 0 : (vals[s.id]?[c.id] ?? 0);

  /// Previous hours of one aircraft only.
  int openFor(ExtraCol c, bool sim, String aircraftId) => _open['${c.id}|$aircraftId|${sim ? 1 : 0}'] ?? 0;

  /// Previous hours of the whole logbook: not tied to an aircraft + every aircraft.
  int openAll(ExtraCol c, bool sim) {
    var t = sim ? c.openSim : c.openAct;
    final tail = '|${sim ? 1 : 0}';
    for (final e in _open.entries) {
      if (e.key.startsWith('${c.id}|') && e.key.endsWith(tail)) t += e.value;
    }
    return t;
  }

  /// [aircraftId] null = whole logbook, otherwise only that aircraft.
  int opening(ExtraCol c, {required bool sim, String? aircraftId}) => aircraftId == null ? openAll(c, sim) : openFor(c, sim, aircraftId);

  /// All hours of [c] over [sorties] (drafts are the caller's business) plus the previous hours.
  int total(ExtraCol c, Iterable<Sortie> sorties, {required bool sim, bool withOpening = true, String? aircraftId}) {
    var t = withOpening ? opening(c, sim: sim, aircraftId: aircraftId) : 0;
    for (final s in sorties) {
      if (s.draft || s.sim != sim) continue;
      t += of(s, c);
    }
    return t;
  }
}

/// Short text such as "NVG 02:30  |  Hood 01:00" for one sortie.
String extraSummary(Sortie s, ExtraBook xb) => [
      for (final c in xb.cols)
        if (xb.of(s, c) > 0) '${c.name} ${fmtHm(xb.of(s, c))}'
    ].join('  |  ');

// ------------------------------------------------------------------ saving / deleting

/// Re-creates the automatic renewals of a column's own currency from the sorties that have hours in it.
Future<void> syncExtraCredits(String colId, String currencyId) async {
  if (currencyId.isEmpty) return;
  final db = Db.i.db;
  final rows = await db.rawQuery(
      "SELECT s.id AS id, s.date AS date FROM sorties s JOIN extra_vals v ON v.sortie_id = s.id "
      "WHERE v.col_id = ? AND v.minutes > 0 AND COALESCE(s.draft,0) = 0 AND COALESCE(s.kind,'sortie') != 'opening'",
      [colId]);
  await db.transaction((t) async {
    await t.delete('currency_credits', where: 'currency_id = ? AND COALESCE(manual,0) = 0', whereArgs: [currencyId]);
    for (final r in rows) {
      await t.insert('currency_credits', {'currency_id': currencyId, 'sortie_id': r['id'], 'date': r['date'], 'manual': 0, 'note': ''});
    }
  });
}

/// Creates or updates a column together with its previous hours and currency.
/// [days] null = no currency of its own. [perAircraft] keys are 'aircraftId|sim'.
Future<void> saveExtraCol({
  String? id,
  required String name,
  required int openAct,
  required int openSim,
  required int? days,
  required Map<String, int> perAircraft,
}) async {
  final db = Db.i.db;
  final colId = id ?? uuid.v4();
  var cur = '';
  if (id != null) {
    final r = await db.query('extra_cols', where: 'id = ?', whereArgs: [id], limit: 1);
    if (r.isNotEmpty) cur = (r.first['currency_id'] as String?) ?? '';
  }
  if (days != null) {
    Currency? existing;
    for (final c in await Db.i.currencies()) {
      if (c.id == cur) existing = c;
    }
    if (existing == null) {
      cur = uuid.v4();
      await Db.i.saveCurrency(Currency(id: cur, name: name, validityDays: days));
    } else {
      existing
        ..name = name
        ..validityDays = days;
      await Db.i.saveCurrency(existing);
    }
  } else {
    cur = ''; // the currency (if any) stays in the Currencies list, it is just no longer fed by this column
  }
  await db.transaction((t) async {
    await t.insert('extra_cols', {'id': colId, 'name': name, 'currency_id': cur, 'open_act': openAct, 'open_sim': openSim}, conflictAlgorithm: ConflictAlgorithm.replace);
    await t.delete('extra_open', where: 'col_id = ?', whereArgs: [colId]);
    for (final e in perAircraft.entries) {
      if (e.value <= 0) continue;
      final p = e.key.split('|');
      await t.insert('extra_open', {'col_id': colId, 'aircraft_id': p[0], 'sim': p[1] == '1' ? 1 : 0, 'minutes': e.value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  });
  await syncExtraCredits(colId, cur);
}

/// Deletes a column with all its hours. Requirements (CAT IR) that count it are removed too.
Future<void> deleteExtraCol(ExtraCol c, {required bool withCurrency}) async {
  final db = Db.i.db;
  await db.transaction((t) async {
    await t.delete('extra_vals', where: 'col_id = ?', whereArgs: [c.id]);
    await t.delete('extra_open', where: 'col_id = ?', whereArgs: [c.id]);
    await t.delete('extra_cols', where: 'id = ?', whereArgs: [c.id]);
  });
  for (final r in await Db.i.catRules()) {
    if (r.metric == c.metric) {
      await Db.i.deleteCatRule(r.id);
    } else if (r.credits.any((e) => e.metric == c.metric)) {
      r.credits.removeWhere((e) => e.metric == c.metric);
      await Db.i.saveCatRule(r);
    }
  }
  if (withCurrency && c.currencyId.isNotEmpty) await Db.i.deleteCurrency(c.currencyId);
}

// ------------------------------------------------------------------ screens

/// Opens the editor for a new column. Kept for the "+ Add column" button of the sortie form.
Future<void> addExtraCol(BuildContext context) => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExtraColEditor()));

/// List of all custom columns: tap to edit (rename, previous hours, currency), delete from here too.
class ExtraColsScreen extends StatefulWidget {
  const ExtraColsScreen({super.key});
  @override
  State<ExtraColsScreen> createState() => _ExtraColsScreenState();
}

class _ExtraColsScreenState extends State<ExtraColsScreen> {
  ExtraBook? xb;
  Map<String, Currency> cur = {};
  List<Sortie> flown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await ExtraBook.load();
    final c = {for (final x in await Db.i.currencies()) x.id: x};
    final s = await Db.i.sorties(withOpening: false, withDrafts: false);
    if (mounted) {
      setState(() {
        xb = b;
        cur = c;
        flown = s;
      });
    }
  }

  Future<void> _open([ExtraCol? c]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ExtraColEditor(existing: c)));
    _load();
  }

  Future<void> _delete(ExtraCol c) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.delete_outline, color: C.red, size: 36),
        title: Text('Delete "${c.name}"?'),
        content: Text('All its hours in your sorties and its previous hours are removed. Requirements that count "${c.name}" are removed too. The flying and simulator totals do not change. This cannot be undone.'
            '${c.currencyId.isEmpty ? '' : '\n\nIt has its own currency. Keep or delete that currency?'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          if (c.currencyId.isNotEmpty) TextButton(onPressed: () => Navigator.pop(d, 'keep'), child: const Text('Delete, keep currency')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.red),
              onPressed: () => Navigator.pop(d, c.currencyId.isEmpty ? 'keep' : 'both'),
              child: Text(c.currencyId.isEmpty ? 'Delete' : 'Delete both')),
        ],
      ),
    );
    if (choice == null) return;
    await deleteExtraCol(c, withCurrency: choice == 'both');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final b = xb;
    return HudPage(
      appBar: AppBar(title: const Text('EXTRA HOURS COLUMNS')),
      fab: FloatingActionButton.extended(onPressed: () => _open(), icon: const Icon(Icons.add), label: const Text('Add column')),
      body: b == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 90), children: [
              const Panel(
                child: Text(
                    'Separate hours such as NVG. They appear to the right of the instrument columns in your logbook pages and in Statistics, '
                    'and are never added to the flying or simulator totals. A column can have a currency of its own.',
                    style: TextStyle(fontSize: 12.5)),
              ),
              if (b.cols.isEmpty) const Panel(child: Text('No columns yet. Tap Add column.')),
              for (final c in b.cols)
                Panel(
                  onTap: () => _open(c),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        Text('Flying ${fmtHm(b.total(c, flown, sim: false))}   |   Simulator ${fmtHm(b.total(c, flown, sim: true))}', style: const TextStyle(fontSize: 12.5)),
                        Text(cur[c.currencyId] == null ? 'No currency of its own' : 'Currency: renews for ${cur[c.currencyId]!.validityDays} days', style: const TextStyle(fontSize: 12)),
                      ]),
                    ),
                    IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(c)),
                  ]),
                ),
            ]),
    );
  }
}

/// Add or edit one column: name, currency validity and the previous hours (whole logbook and per aircraft).
class ExtraColEditor extends StatefulWidget {
  final ExtraCol? existing;
  const ExtraColEditor({super.key, this.existing});
  @override
  State<ExtraColEditor> createState() => _ExtraColEditorState();
}

class _ExtraColEditorState extends State<ExtraColEditor> {
  final name = TextEditingController(), days = TextEditingController(), act = TextEditingController(), sim = TextEditingController();
  final per = <String, TextEditingController>{}; // 'aircraftId|sim'
  List<Aircraft> fleet = [];
  bool ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final e = widget.existing;
    fleet = await Db.i.aircraft();
    final xb = await ExtraBook.load();
    final cur = {for (final c in await Db.i.currencies()) c.id: c};
    if (e != null) {
      name.text = e.name;
      act.text = e.openAct == 0 ? '' : fmtHm(e.openAct);
      sim.text = e.openSim == 0 ? '' : fmtHm(e.openSim);
      final cc = cur[e.currencyId];
      if (cc != null) days.text = '${cc.validityDays}';
    }
    for (final a in fleet) {
      for (final s in [false, true]) {
        final m = e == null ? 0 : xb.openFor(e, s, a.id);
        per['${a.id}|${s ? 1 : 0}'] = TextEditingController(text: m == 0 ? '' : fmtHm(m));
      }
    }
    if (mounted) setState(() => ready = true);
  }

  Future<void> _save() async {
    final n = name.text.trim();
    if (n.isEmpty) return snack(context, 'Enter a name');
    final others = (await extraCols()).where((c) => c.id != widget.existing?.id);
    if (others.any((c) => c.name.toLowerCase() == n.toLowerCase())) return snack(context, 'A column called "$n" already exists');
    final a = parseHm(act.text), s = parseHm(sim.text);
    if (a == null || s == null) return snack(context, 'Previous hours: use HH:MM');
    final dTxt = days.text.trim();
    final d = int.tryParse(dTxt);
    if (dTxt.isNotEmpty && (d == null || d <= 0)) return snack(context, 'Currency validity: enter whole days, or leave blank');
    final pm = <String, int>{};
    for (final e in per.entries) {
      final m = parseHm(e.value.text);
      if (m == null) return snack(context, 'Previous hours per aircraft: use HH:MM');
      pm[e.key] = m;
    }
    await saveExtraCol(id: widget.existing?.id, name: n, openAct: a, openSim: s, days: d, perAircraft: pm);
    if (mounted) Navigator.pop(context, true);
  }

  Widget _hm(String label, TextEditingController c) => TextField(controller: c, keyboardType: TextInputType.datetime, decoration: dec(label, hint: 'HH:MM'));

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: Text(widget.existing == null ? 'NEW HOURS COLUMN' : 'EDIT HOURS COLUMN')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: ready ? _save : null, icon: const Icon(Icons.check), label: const Text('Save column')),
          ),
        ),
        body: !ready
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: dec('Name (e.g. NVG)')),
                    const SizedBox(height: 10),
                    TextField(controller: days, keyboardType: TextInputType.number, decoration: dec('Currency validity in days', hint: 'blank = no currency of its own')),
                    const SizedBox(height: 6),
                    const Text('With a validity, saving a sortie that has hours in this column renews that currency.', style: TextStyle(fontSize: 11.5)),
                  ]),
                ),
                Fold(
                  title: 'Previous hours (whole logbook)',
                  icon: Icons.history,
                  color: C.cyan,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Counted in the whole logbook only.', style: TextStyle(fontSize: 11.5)),
                    const SizedBox(height: 8),
                    Row(children: [Expanded(child: _hm('Flying', act)), const SizedBox(width: 10), Expanded(child: _hm('Simulator', sim))]),
                  ]),
                ),
                if (fleet.isNotEmpty)
                  Fold(
                    title: 'Previous hours (by aircraft)',
                    icon: Icons.flight,
                    color: C.teal,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Counted in the whole logbook, in that aircraft\'s own logbook and in the active-aircraft rows.', style: TextStyle(fontSize: 11.5)),
                      for (final a in fleet) ...[
                        const SizedBox(height: 10),
                        Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(child: _hm('Flying', per['${a.id}|0']!)),
                          const SizedBox(width: 10),
                          Expanded(child: _hm('Simulator', per['${a.id}|1']!)),
                        ]),
                      ],
                    ]),
                  ),
              ]),
      );
}
