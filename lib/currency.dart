import 'package:flutter/material.dart';
import 'db.dart';
import 'auth.dart';
import 'clearance.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// Currency tab: the list of currencies and, beside it, the matching clearances.
class CurrencyScreen extends StatefulWidget {
  const CurrencyScreen({super.key});
  @override
  State<CurrencyScreen> createState() => _CurrencyScreenState();
}

class _CurrencyScreenState extends State<CurrencyScreen> with SingleTickerProviderStateMixin {
  late final TabController tc = TabController(length: 2, vsync: this);
  int tick = 0, last = 0;

  @override
  void initState() {
    super.initState();
    tc.addListener(() {
      if (!tc.indexIsChanging && tc.index != last) {
        last = tc.index;
        setState(() => tick++);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, 'currency'));
  }

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(
          title: const Text('CURRENCY'),
          bottom: TabBar(controller: tc, tabs: const [Tab(text: 'CURRENCY'), Tab(text: 'CLEARANCE')]),
        ),
        body: TabBarView(controller: tc, children: [
          CurrencyList(key: ValueKey('c$tick')),
          ClearanceBody(key: ValueKey('k$tick')),
        ]),
      );
}

class CurrencyList extends StatefulWidget {
  const CurrencyList({super.key});
  @override
  State<CurrencyList> createState() => _CurrencyListState();
}

class _CurrencyListState extends State<CurrencyList> {
  List<Currency> all = [];
  Map<String, CurrencyState> st = {};
  Map<String, String> level = {};
  String q = '', filter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Db.i.currencies();
    final credits = await Db.i.allCredits();
    final lv = await Db.i.clearances();
    if (mounted) setState(() {
      all = c;
      level = lv;
      st = {for (final x in c) x.id: evalCurrency(x, credits[x.id] ?? [])};
    });
  }

  Future<void> _open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    _load();
  }

  Future<void> _export() async {
    final prof = await Db.i.profile();
    if (!mounted) return;
    await exportFlow(context,
        fileBase: 'currency_status',
        title: 'E-LOGBOOK - Currency and clearance status',
        meta: [
          'Pilot: ${prof['name'] ?? ''}',
          'CAT IR: ${prof['cat_ir'] ?? ''}',
          'Report generated: ${dmy(DateTime.now())}',
        ],
        headers: ['Currency', 'Status', 'Clearance', 'Clearance status', 'Last renewed', 'Expires', 'Days left', 'Progress to next renewal', 'Validity (days)', 'Counts from', 'Aircraft category'],
        rows: [
          for (final c in all.where((x) => !hiddenLevel(level[x.id])))
            [
              c.name,
              st[c.id]!.status,
              kLevels[level[c.id] ?? 'none'] ?? '',
              clearanceStatus(level[c.id] ?? 'none', st[c.id]!),
              st[c.id]!.lastRenewed == null ? '-' : dmy(st[c.id]!.lastRenewed!),
              st[c.id]!.expires == null ? '-' : dmy(st[c.id]!.expires!),
              st[c.id]!.daysLeft?.toString() ?? '-',
              '${st[c.id]!.progress}/${c.required}',
              '${c.validityDays}',
              c.sourceLabel,
              c.category.isEmpty ? 'All' : c.category,
            ]
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final list = all.where((c) {
      if (hiddenLevel(level[c.id])) return false;
      final s = st[c.id]!.status;
      final okF = filter == 'All' || s == filter || (filter == 'Expired' && s == 'Not renewed');
      return okF && c.name.toLowerCase().contains(q.toLowerCase());
    }).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _open(const CurrencyForm()), icon: const Icon(Icons.add), label: const Text('New currency')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: Column(children: [
            Row(children: [
              Expanded(child: TextField(decoration: dec('Search currency', suffix: const Icon(Icons.search)), onChanged: (v) => setState(() => q = v))),
              IconButton(icon: const Icon(Icons.ios_share), onPressed: all.isEmpty ? null : _export),
            ]),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final f in const ['All', 'Active', 'Expiring Soon', 'Expired'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(f), selected: filter == f, onSelected: (_) => setState(() => filter = f)),
                  ),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No currencies yet. Tap New currency to create your own.', textAlign: TextAlign.center)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final c = list[i];
                    final s = st[c.id]!;
                    return Panel(
                      accent: StatusChip.colorOf(s.status),
                      onTap: () => _open(CurrencyDetail(currency: c)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                          StatusChip(s.status),
                        ]),
                        const SizedBox(height: 4),
                        Text(s.expires == null ? 'Not renewed yet' : 'Valid until ${dmy(s.expires!)}  (${s.daysLeft} days)', style: const TextStyle(fontSize: 12.5)),
                        Text('${c.sourceLabel}  -  next renewal ${s.progress}/${c.required} sorties', style: const TextStyle(fontSize: 12)),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

class CurrencyDetail extends StatefulWidget {
  final Currency currency;
  const CurrencyDetail({super.key, required this.currency});
  @override
  State<CurrencyDetail> createState() => _CurrencyDetailState();
}

class _CurrencyDetailState extends State<CurrencyDetail> {
  late Currency c = widget.currency;
  List<Map<String, Object?>> rows = [];
  CurrencyState? s;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.i.creditRows(c.id);
    if (mounted) setState(() {
      rows = r;
      s = evalCurrency(c, r);
    });
  }

  Future<void> _manual() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 365)), helpText: 'Manual renewal date');
    if (d == null) return;
    await Db.i.addManualRenewal(c.id, d, 'Manual renewal');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final st = s;
    return HudPage(
      appBar: AppBar(title: Text(c.name.toUpperCase()), actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => CurrencyForm(existing: c)));
            final all = await Db.i.currencies();
            c = all.firstWhere((x) => x.id == c.id, orElse: () => c);
            _load();
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            if (await confirmDelete(context, 'the currency "${c.name}" and its renewal history')) {
              await Db.i.deleteCurrency(c.id);
              if (mounted) Navigator.pop(context);
            }
          },
        ),
      ]),
      body: st == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
              Panel(
                accent: StatusChip.colorOf(st.status),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  StatusChip(st.status),
                  const SizedBox(height: 8),
                  Text(st.expires == null ? 'Not renewed yet' : 'Valid until ${dmy(st.expires!)}', style: bigStyle(context, size: 24)),
                  if (st.daysLeft != null) Text(st.daysLeft! < 0 ? 'Expired ${-st.daysLeft!} days ago' : '${st.daysLeft} days left'),
                  const SizedBox(height: 8),
                  Text('Counts from: ${c.sourceLabel}'),
                  Text('Aircraft category: ${c.category.isEmpty ? 'All' : c.category}'),
                  Text('Needs ${c.required} sortie(s) - valid ${c.validityDays} days - reminder ${c.remindDays} days before at ${c.remindTime}'),
                  Text('Progress to next renewal: ${st.progress}/${c.required}'),
                ]),
              ),
              OutlinedButton.icon(onPressed: _manual, icon: const Icon(Icons.event_available), label: const Text('Renew manually on a date')),
              Fold(title: 'Renewal history', icon: Icons.history, color: C.cyan, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (st.renewals.isEmpty) const Text('No renewals yet.'),
              for (final d in st.renewals.reversed) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('Renewed on ${dmy(d)}')),
              ])),
              Fold(title: 'Credit log', icon: Icons.list_alt, color: C.violet, child: Column(children: [
              for (final r in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon((r['manual'] as int?) == 1 ? Icons.edit_calendar_outlined : Icons.flight_takeoff),
                  title: Text(dmy(DateTime.parse(r['date'] as String))),
                  subtitle: Text((r['manual'] as int?) == 1 ? 'Manual renewal' : 'Sortie counted'),
                  trailing: (r['manual'] as int?) == 1
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await confirmDelete(context, 'this manual renewal')) {
                              await Db.i.deleteCreditRow(r['id'] as int);
                              _load();
                            }
                          },
                        )
                      : null,
                ),
              ])),
            ]),
    );
  }
}

class CurrencyForm extends StatefulWidget {
  final Currency? existing;
  const CurrencyForm({super.key, this.existing});
  @override
  State<CurrencyForm> createState() => _CurrencyFormState();
}

class _CurrencyFormState extends State<CurrencyForm> {
  final name = TextEditingController(), validity = TextEditingController(text: '90'), need = TextEditingController(text: '1'), remind = TextEditingController(text: '5');
  String source = 'either', category = '', time = '09:00';
  List<String> cats = [];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      name.text = e.name;
      validity.text = '${e.validityDays}';
      need.text = '${e.required}';
      remind.text = '${e.remindDays}';
      source = e.source;
      category = e.category;
      time = e.remindTime;
    }
    Db.i.categories().then((c) {
      if (!mounted) return;
      setState(() => cats = {...c, if (category.isNotEmpty) category}.toList());
    });
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) return snack(context, 'Enter a currency name');
    final c = Currency(
      id: widget.existing?.id ?? uuid.v4(),
      name: name.text.trim(),
      validityDays: int.tryParse(validity.text) ?? 90,
      required: int.tryParse(need.text) ?? 1,
      source: source,
      category: category,
      remindDays: int.tryParse(remind.text) ?? 5,
      remindTime: time,
    );
    await Db.i.saveCurrency(c);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: Text(widget.existing == null ? 'NEW CURRENCY' : 'EDIT CURRENCY')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Save currency')),
          ),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
          Panel(
            child: Column(children: [
              TextField(controller: name, decoration: dec('Currency name')),
              const SizedBox(height: 10),
              TextField(controller: validity, keyboardType: TextInputType.number, decoration: dec('Validity (days)')),
              const SizedBox(height: 10),
              TextField(controller: need, keyboardType: TextInputType.number, decoration: dec('Sorties required to renew')),
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Caps('Can be fulfilled by'),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'actual', label: Text('Actual')),
                  ButtonSegment(value: 'simulator', label: Text('Simulator')),
                  ButtonSegment(value: 'either', label: Text('Either')),
                ],
                selected: {source},
                onSelectionChanged: (s) => setState(() => source = s.first),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: category,
                decoration: dec('Aircraft category'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('All aircraft')),
                  for (final c in cats) DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => setState(() => category = v ?? ''),
              ),
            ]),
          ),
          Panel(
            child: Column(children: [
              TextField(controller: remind, keyboardType: TextInputType.number, decoration: dec('Remind before expiry (days)')),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.alarm),
                title: const Text('Reminder time'),
                subtitle: Text(time),
                onTap: () async {
                  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.tryParse(time.split(':')[0]) ?? 9, minute: int.tryParse(time.split(':')[1]) ?? 0));
                  if (t != null) setState(() => time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
                },
              ),
            ]),
          ),
        ]),
      );
}
