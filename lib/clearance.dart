import 'package:flutter/material.dart';
import 'catir.dart';
import 'db.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

class ClearancePage extends StatelessWidget {
  const ClearancePage({super.key});
  @override
  Widget build(BuildContext context) => HudPage(appBar: AppBar(title: const Text('CLEARANCES')), body: const ClearanceBody());
}

/// Every currency is also a clearance. The pilot says what he is cleared for (captain / copilot / eligible);
/// the clearance is valid only while its currency is valid.
class ClearanceBody extends StatefulWidget {
  const ClearanceBody({super.key});
  @override
  State<ClearanceBody> createState() => _ClearanceBodyState();
}

class _ClearanceBodyState extends State<ClearanceBody> {
  List<Currency> all = [];
  Map<String, CurrencyState> st = {};
  Map<String, String> level = {};
  String cat = '';
  CatReport? rep;
  String q = '', filter = 'All';

  @override
  void initState() {
    super.initState();
    _load(true);
  }

  Future<void> _load([bool first = false]) async {
    final c = await Db.i.currencies();
    final credits = await Db.i.allCredits();
    final lv = await Db.i.clearances();
    if (first) {
      final pr = await Db.i.profile();
      cat = (pr['cat_ir'] as String?) ?? '';
    }
    final r = cat.isEmpty ? null : await evalCat(cat);
    if (!mounted) return;
    setState(() {
      all = c;
      level = lv;
      st = {for (final x in c) x.id: evalCurrency(x, credits[x.id] ?? [])};
      rep = r;
    });
  }

  Future<void> _setLevel(Currency c) async {
    final cur = level[c.id] ?? 'none';
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (d) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(14), child: Caps(c.name)),
          for (final e in kLevels.entries)
            ListTile(
              leading: Icon(e.key == cur ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              title: Text(e.value),
              subtitle: e.key == 'none' ? const Text('Remove this clearance') : (e.key == 'noteligible' ? const Text('Hides this currency everywhere in the app') : null),
              onTap: () => Navigator.pop(d, e.key),
            ),
        ]),
      ),
    );
    if (r == null) return;
    await Db.i.setClearance(c.id, r);
    _load();
  }

  Color _col(String s) => StatusChip.colorOf(s);

  @override
  Widget build(BuildContext context) {
    final list = all.where((c) {
      final lv = level[c.id] ?? 'none';
      final s = clearanceStatus(lv, st[c.id]!);
      if (filter != 'Not eligible' && hiddenLevel(lv)) return false;
      final okF = filter == 'All' ||
          (filter == 'Not eligible' && hiddenLevel(lv)) ||
          (filter == 'Captain' && lv == 'captain') ||
          (filter == 'Copilot' && lv == 'copilot') ||
          (filter == 'Eligible' && lv == 'eligible') ||
          (filter == 'Expired' && s == 'Expired');
      return okF && c.name.toLowerCase().contains(q.toLowerCase());
    }).toList();
    final r = rep;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 40), children: [
        Panel(
          accent: r != null && r.hasRules ? (r.met ? C.green : C.amber) : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Caps('CAT IR progress'),
              const Spacer(),
              DropdownButton<String>(
                value: cat.isEmpty ? null : cat,
                hint: const Text('Category'),
                underline: const SizedBox.shrink(),
                items: [for (final c in kCatIr) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) {
                  cat = v ?? '';
                  _load();
                },
              ),
            ]),
            if (cat.isEmpty) const Text('Pick a category - or set your CAT IR in the pilot profile - to see how many hours you still need.', style: TextStyle(fontSize: 12.5)),
            if (r != null && r.hasRules)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(r.met ? 'All requirements of $cat are met' : 'Requirements of $cat not yet complete',
                    style: TextStyle(fontWeight: FontWeight.w700, color: r.met ? C.green : C.amber)),
              ),
            if (r != null) CatProgress(r),
          ]),
        ),
        TextField(decoration: dec('Search clearance', suffix: const Icon(Icons.search)), onChanged: (v) => setState(() => q = v)),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in const ['All', 'Captain', 'Copilot', 'Eligible', 'Expired', 'Not eligible'])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(f), selected: filter == f, onSelected: (_) => setState(() => filter = f)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        if (all.isEmpty) const Panel(child: Text('No currencies yet. Every currency you create appears here as a clearance.')),
        for (final c in list)
          Builder(builder: (_) {
            final lv = level[c.id] ?? 'none';
            final s = clearanceStatus(lv, st[c.id]!);
            final ex = st[c.id]!.expires;
            return Panel(
              accent: _col(s),
              onTap: () => _setLevel(c),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(kLevels[lv] ?? '', style: const TextStyle(fontSize: 12.5)),
                    if (lv != 'none' && !hiddenLevel(lv) && ex != null) Text(s == 'Expired' ? 'Expired on ${dmy(ex)}' : 'Valid until ${dmy(ex)}', style: const TextStyle(fontSize: 12)),
                    if (lv != 'none' && !hiddenLevel(lv) && ex == null) const Text('Currency never renewed', style: TextStyle(fontSize: 12)),
                  ]),
                ),
                StatusChip(s),
                const Icon(Icons.expand_more),
              ]),
            );
          }),
      ]),
    );
  }
}
