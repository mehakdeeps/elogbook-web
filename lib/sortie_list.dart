import 'package:flutter/material.dart';
import 'db.dart';
import 'fatigue_engine.dart';
import 'extra.dart';
import 'auth.dart';
import 'logxl.dart';
import 'sortie_form.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// Used for both the Logbook (actual flying) and the Simulator logbook (sim = true).
class SortieListScreen extends StatefulWidget {
  final bool sim;
  const SortieListScreen({super.key, required this.sim});
  @override
  State<SortieListScreen> createState() => _SortieListScreenState();
}

class _SortieListScreenState extends State<SortieListScreen> {
  List<Sortie> rows = [];
  List<Aircraft> fleet = [];
  ExtraBook? xb;
  String? acId;
  Period per = Period.preset('all');

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, widget.sim ? 'simulator' : 'logbook'));
  }

  Future<void> _load() async {
    final f = await Db.i.aircraft();
    final r = await Db.i.sorties(sim: widget.sim, from: per.f, to: per.t, aircraftId: acId, withOpening: false);
    final b = await ExtraBook.load();
    if (mounted) setState(() {
      fleet = f;
      rows = r;
      xb = b;
    });
  }

  Future<void> _edit([Sortie? s]) async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => SortieForm(sim: widget.sim, existing: s)));
    if (ok == true) _load();
  }

  /// A saved sortie can only be changed from the three-dots menu, after a confirmation.
  Future<void> _confirmEdit(Sortie s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.edit_note, size: 36),
        title: const Text('Edit this sortie?'),
        content: Text('Confirm that you want to edit the details of the sortie of ${dmy(s.date)} (${s.aircraftName}).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Yes, edit')),
        ],
      ),
    );
    if (ok == true) await _edit(s);
  }

  Future<void> _delete(Sortie s) async {
    if (await confirmDelete(context, 'the sortie of ${dmy(s.date)} (${s.aircraftName})')) {
      await Db.i.deleteSortie(s.id);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = rows.where((s) => !s.draft).fold<int>(0, (a, s) => a + s.total);
    final title = widget.sim ? 'SIMULATOR LOGBOOK' : 'FLIGHT LOGBOOK';
    return HudPage(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(
          tooltip: 'Preview logbook pages in the app',
          icon: const Icon(Icons.visibility_outlined),
          onPressed: rows.isEmpty ? null : () => exportLogbookExcel(context, sim: widget.sim, aircraftId: acId, from: per.from, preview: true),
        ),
        IconButton(
          tooltip: 'Export to Excel (logbook pages)',
          icon: const Icon(Icons.table_view_outlined),
          onPressed: rows.isEmpty ? null : () => exportLogbookExcel(context, sim: widget.sim, aircraftId: acId, from: per.from),
        ),
        IconButton(
          tooltip: 'Generate monthly summary',
          icon: const Icon(Icons.calendar_month_outlined),
          onPressed: rows.isEmpty ? null : () => generateMonthlySummary(context, sim: widget.sim, aircraftId: acId),
        ),
      ]),
      fab: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(widget.sim ? 'Add simulator sortie' : 'Add sortie'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: Column(children: [
            PeriodBar(value: per, onChanged: (p) {
              per = p;
              _load();
            }),
            const SizedBox(height: 6),
            DropdownButtonFormField<String?>(
              value: acId,
              decoration: dec('Aircraft filter'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('All aircraft')),
                for (final a in fleet) DropdownMenuItem<String?>(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) {
                acId = v;
                _load();
              },
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Caps('${rows.length} sorties'),
            const Spacer(),
            Text('Total ${fmtHm(total)}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
        if (xb != null && xb!.cols.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Extra (separate): ${[for (final c in xb!.cols) '${c.name} ${fmtHm(xb!.total(c, rows, sim: widget.sim, withOpening: false))}'].join('   ')}',
                style: const TextStyle(fontSize: 12, color: C.violet),
              ),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(widget.sim ? 'No simulator sorties yet' : 'No sorties yet. Tap Add sortie.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final s = rows[i];
                    final extras = <String>[
                      if (s.routeCaptain > 0) 'RC ${fmtHm(s.routeCaptain)}',
                      if (s.simInstr > 0) 'Sim inst ${fmtHm(s.simInstr)}',
                      if (s.actInstr > 0) 'Act inst ${fmtHm(s.actInstr)}',
                    ];
                    final ex = xb == null ? '' : extraSummary(s, xb!);
                    return Panel(
                      onTap: s.draft ? () => _edit(s) : null,
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${dmy(s.date)}  -  ${s.aircraftName.isEmpty ? '(no aircraft)' : s.aircraftName} ${s.aircraftNumber}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (s.draft) const Text('DRAFT - unfinished, tap to complete', style: TextStyle(fontSize: 11.5, color: C.amber, fontWeight: FontWeight.w700)),
                            if (exerciseText(s).isNotEmpty) Text(exerciseText(s), style: const TextStyle(fontSize: 12)),
                            if (!widget.sim && s.hasTimes)
                              Text(
                                '${s.dutyStart == null ? '' : 'Duty ${fmtClock(s.dutyStart!, s.tzA ?? 0)}  '}T/O ${fmtClock(s.takeoffAt!, s.tzA ?? 0)}  LDG ${fmtClock(s.landingAt!, s.tzB ?? s.tzA ?? 0)}${s.dutyEnd == null ? '' : '  End ${fmtClock(s.dutyEnd!, s.tzB ?? s.tzA ?? 0)}'}',
                                style: const TextStyle(fontSize: 11.5, color: C.cyan),
                              ),
                            if (extras.isNotEmpty) Text(extras.join('  |  '), style: const TextStyle(fontSize: 11.5)),
                            if (ex.isNotEmpty) Text(ex, style: const TextStyle(fontSize: 11.5, color: C.violet)),
                          ]),
                        ),
                        Text(fmtHm(s.total), style: bigStyle(context, size: 26, color: Theme.of(context).colorScheme.primary)),
                        PopupMenuButton<String>(
                          onSelected: (v) => v == 'edit' ? _confirmEdit(s) : _delete(s),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
