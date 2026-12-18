import 'package:flutter/material.dart';
import 'aircraft.dart';
import 'clearance.dart';
import 'currency.dart';
import 'db.dart';
import 'profile.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// Initial set-up: bring the paper logbook, simulator hours and current currency status into the app.
class SetupHub extends StatefulWidget {
  final bool first;
  const SetupHub({super.key, this.first = false});
  @override
  State<SetupHub> createState() => _SetupHubState();
}

class _SetupHubState extends State<SetupHub> {
  bool profileOk = false, aircraftOk = false, flyOk = false, simOk = false, curOk = false, clrOk = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pr = await Db.i.profile();
    final fleet = await Db.i.aircraft();
    final all = await Db.i.sorties(withDrafts: false);
    final cur = await Db.i.currencies();
    final clr = await Db.i.clearances();
    if (!mounted) return;
    setState(() {
      profileOk = ((pr['name'] as String?) ?? '').isNotEmpty && ((pr['cat_ir'] as String?) ?? '').isNotEmpty;
      aircraftOk = fleet.isNotEmpty;
      flyOk = all.any((s) => s.opening && !s.sim);
      simOk = all.any((s) => s.opening && s.sim);
      curOk = cur.isNotEmpty;
      clrOk = clr.isNotEmpty;
    });
  }

  Future<void> _go(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _load();
  }

  Future<void> _finish() async {
    await Db.i.saveProfile({'setup_done': 1});
    if (mounted) Navigator.pop(context);
  }

  Widget _step(int n, String title, String sub, bool done, Widget Function() page) => Panel(
        accent: done ? C.green : null,
        onTap: () => _go(page()),
        child: Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: done ? C.green : Theme.of(context).colorScheme.primary.withValues(alpha: .2),
            child: done ? const Icon(Icons.check, size: 20, color: Colors.black) : Text('$n'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              Text(sub, style: const TextStyle(fontSize: 12)),
            ]),
          ),
          const Icon(Icons.chevron_right),
        ]),
      );

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('INITIAL SETUP'), automaticallyImplyLeading: !widget.first),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: _finish, icon: const Icon(Icons.flight_takeoff), label: Text(widget.first ? 'Finish and start using the app' : 'Done')),
          ),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
          const Panel(
            child: Text(
                'Bring your existing logbook into the app so you can start straight away. '
                'Fill the steps below in order - you can skip any step now and come back later from Settings > Initial setup.',
                style: TextStyle(fontSize: 13)),
          ),
          _step(1, 'Pilot profile', 'Name, rank, CAT IR, medical and AEB dates', profileOk, () => const ProfileScreen()),
          _step(2, 'Aircraft and tail numbers', 'Add each aircraft type, its tail numbers and simulator type', aircraftOk, () => const AircraftScreen()),
          _step(3, 'Flying hours so far', 'Hours from your paper logbook, per aircraft', flyOk, () => const OpeningHoursScreen(sim: false)),
          _step(4, 'Simulator hours so far', 'Simulator hours from your paper logbook, per aircraft', simOk, () => const OpeningHoursScreen(sim: true)),
          _step(5, 'Currencies - current status', 'Create your currencies and enter the date each was last renewed', curOk, () => const CurrencySetupScreen()),
          _step(6, 'Clearances', 'Mark what you are cleared for: captain, copilot or eligible', clrOk, () => const ClearancePage()),
        ]),
      );
}

/// Hours brought forward from the paper logbook, entered once per aircraft.
class OpeningHoursScreen extends StatefulWidget {
  final bool sim;
  const OpeningHoursScreen({super.key, required this.sim});
  @override
  State<OpeningHoursScreen> createState() => _OpeningHoursScreenState();
}

class _OpeningHoursScreenState extends State<OpeningHoursScreen> {
  List<Aircraft> fleet = [];
  final rows = <String, Sortie>{};
  final ilsC = <String, TextEditingController>{};
  final iapC = <String, TextEditingController>{};
  DateTime asOn = DateTime.now();
  bool ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    fleet = await Db.i.aircraft();
    for (final a in fleet) {
      final o = await Db.i.opening(a.id, widget.sim);
      if (o != null) asOn = o.date;
      final s = o ??
          Sortie(id: 'open_${a.id}_${widget.sim ? 1 : 0}', sim: widget.sim, date: asOn, aircraftId: a.id, aircraftName: a.name, multi: a.multi, kind: 'opening');
      rows[a.id] = s;
      ilsC[a.id] = TextEditingController(text: s.ils == 0 ? '' : '${s.ils}');
      iapC[a.id] = TextEditingController(text: s.iap == 0 ? '' : '${s.iap}');
    }
    if (mounted) setState(() => ready = true);
  }

  Future<void> _save() async {
    for (final a in fleet) {
      final s = rows[a.id]!;
      s
        ..date = asOn
        ..aircraftName = a.name
        ..multi = a.multi
        ..ils = int.tryParse(ilsC[a.id]!.text.trim()) ?? 0
        ..iap = int.tryParse(iapC[a.id]!.text.trim()) ?? 0;
      if (!a.multi) {
        for (var i = 4; i < 8; i++) {
          s.v[i] = 0;
        }
      } else {
        s.v[2] = 0;
        s.v[3] = 0;
      }
      final empty = s.total == 0 && s.routeCaptain == 0 && s.actInstr == 0 && s.simInstr == 0 && s.ils == 0 && s.iap == 0;
      if (empty) {
        await Db.i.deleteSortie(s.id);
      } else {
        await Db.i.saveOpening(s);
      }
    }
    if (!mounted) return;
    snack(context, 'Saved');
    Navigator.pop(context);
  }

  Widget _extra(String label, int val, ValueChanged<int> f) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [Expanded(child: Text(label)), TimeCounter(label: '', minutes: val, onChanged: f)]),
      );

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: Text(widget.sim ? 'SIMULATOR HOURS SO FAR' : 'FLYING HOURS SO FAR')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: ready ? _save : null, icon: const Icon(Icons.check), label: const Text('Save')),
          ),
        ),
        body: !ready
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        widget.sim
                            ? 'Enter your simulator hours as per your simulator logbook up to the date below, aircraft by aircraft.'
                            : 'Enter your hours as per your paper logbook up to the date below, aircraft by aircraft. Sorties you log later are added on top.',
                        style: const TextStyle(fontSize: 12.5)),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event),
                      title: const Text('Hours are as on'),
                      subtitle: Text(dmy(asOn)),
                      onTap: () async {
                        final d = await showDatePicker(context: context, initialDate: asOn, firstDate: DateTime(1950), lastDate: DateTime.now());
                        if (d != null) setState(() => asOn = d);
                      },
                    ),
                  ]),
                ),
                if (fleet.isEmpty) const Panel(child: Text('No aircraft yet. Go back and add your aircraft in step 2 first.')),
                for (final a in fleet)
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(a.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
                        Text(a.engineLabel, style: const TextStyle(fontSize: 12)),
                      ]),
                      const SizedBox(height: 8),
                      RoleCounters(multi: a.multi, v: rows[a.id]!.v, onChanged: () => setState(() {})),
                      Row(children: [
                        const Caps('Total'),
                        const Spacer(),
                        Text(fmtHm(rows[a.id]!.total), style: bigStyle(context, size: 26, color: Theme.of(context).colorScheme.primary)),
                      ]),
                      if (!widget.sim) ...[
                        const Divider(),
                        _extra('Route captain', rows[a.id]!.routeCaptain, (x) => setState(() => rows[a.id]!.routeCaptain = x)),
                        _extra('Simulated instrument', rows[a.id]!.simInstr, (x) => setState(() => rows[a.id]!.simInstr = x)),
                        _extra('Actual instrument', rows[a.id]!.actInstr, (x) => setState(() => rows[a.id]!.actInstr = x)),
                      ],
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: TextField(controller: ilsC[a.id], keyboardType: TextInputType.number, decoration: dec('ILS approaches'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: iapC[a.id], keyboardType: TextInputType.number, decoration: dec('Other IAP approaches'))),
                      ]),
                    ]),
                  ),
              ]),
      );
}

/// Enter, for each currency, the date it was last renewed so that the status is right from day one.
class CurrencySetupScreen extends StatefulWidget {
  const CurrencySetupScreen({super.key});
  @override
  State<CurrencySetupScreen> createState() => _CurrencySetupScreenState();
}

class _CurrencySetupScreenState extends State<CurrencySetupScreen> {
  List<Currency> cur = [];
  Map<String, CurrencyState> st = {};
  Map<String, DateTime?> init = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Db.i.currencies();
    final credits = await Db.i.allCredits();
    final i = <String, DateTime?>{};
    for (final x in c) {
      i[x.id] = await Db.i.initialRenewal(x.id);
    }
    if (!mounted) return;
    setState(() {
      cur = c;
      init = i;
      st = {for (final x in c) x.id: evalCurrency(x, credits[x.id] ?? [])};
    });
  }

  Future<void> _pick(Currency c) async {
    final d = await showDatePicker(
        context: context,
        initialDate: init[c.id] ?? DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
        helpText: 'Last renewed on');
    if (d == null) return;
    await Db.i.setInitialRenewal(c.id, d);
    _load();
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('CURRENCIES - CURRENT STATUS')),
        fab: FloatingActionButton.extended(
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const CurrencyForm()));
            _load();
          },
          icon: const Icon(Icons.add),
          label: const Text('New currency'),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 90), children: [
          const Panel(
            child: Text('Create each currency you hold, then tap it and enter the date it was last renewed. '
                'Expiry and reminders are worked out from that date.',
                style: TextStyle(fontSize: 12.5)),
          ),
          if (cur.isEmpty) const Panel(child: Text('No currencies yet. Tap New currency.')),
          for (final c in cur)
            Panel(
              accent: StatusChip.colorOf(st[c.id]!.status),
              onTap: () => _pick(c),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(init[c.id] == null ? 'Tap to enter the last renewal date' : 'Last renewed ${dmy(init[c.id]!)}', style: const TextStyle(fontSize: 12.5)),
                    if (st[c.id]!.expires != null) Text('Valid until ${dmy(st[c.id]!.expires!)}', style: const TextStyle(fontSize: 12)),
                  ]),
                ),
                StatusChip(st[c.id]!.status),
                if (init[c.id] != null)
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      await Db.i.setInitialRenewal(c.id, null);
                      _load();
                    },
                  ),
              ]),
            ),
        ]),
      );
}
