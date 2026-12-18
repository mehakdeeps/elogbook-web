import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'auth.dart';
import 'catir.dart';
import 'db.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'platform/fsx.dart';

String serviceDuration(DateTime j, DateTime n) {
  var y = n.year - j.year, m = n.month - j.month, d = n.day - j.day;
  if (d < 0) {
    m--;
    d += DateTime(n.year, n.month, 0).day;
  }
  if (m < 0) {
    y--;
    m += 12;
  }
  return '$y years, $m months, $d days';
}

class DateAlert {
  final String label;
  final DateTime expires;
  final int days;
  DateAlert(this.label, this.expires, this.days);
}

/// Annual medical and AEB exam are valid for one year. Returns the ones expired or expiring within [within] days.
List<DateAlert> profileAlerts(Map<String, Object?> p, {int within = 30}) {
  final out = <DateAlert>[];
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  for (final e in const {'med_date': 'Annual medical', 'aeb_exam_date': 'AEB exam'}.entries) {
    final s = p[e.key] as String?;
    if (s == null || s.isEmpty) continue;
    final d = DateTime.tryParse(s);
    if (d == null) continue;
    final exp = DateTime(d.year + 1, d.month, d.day);
    final left = exp.difference(today).inDays;
    if (left <= within) out.add(DateAlert(e.value, exp, left));
  }
  return out;
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final name = TextEditingController(), rank = TextEditingController();
  String oldRank = '', catIr = '';
  DateTime? join;
  String? photo;
  final dates = <String, DateTime?>{'med_date': null, 'aeb_exam_date': null, 'aeb_date': null, 'optram_date': null, 'crm_date': null};
  List<Map<String, Object?>> hist = [];
  List<String> cats = [];
  Stats st = Stats.of([]);
  Map<String, int> byAircraft = {};

  static const labels = <String, String>{
    'med_date': 'Annual medical (last date)',
    'aeb_exam_date': 'Last AEB exam',
    'aeb_date': 'Last AEB',
    'optram_date': 'Last OPTRAM',
    'crm_date': 'Last CRM',
  };

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, 'profile'));
  }

  DateTime? _d(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

  Future<void> _load() async {
    final p = await Db.i.profile();
    final h = await Db.i.rankHistory();
    final c = await Db.i.categories();
    final all = await Db.i.sorties();
    if (!mounted) return;
    setState(() {
      name.text = (p['name'] as String?) ?? '';
      rank.text = (p['rank'] as String?) ?? '';
      oldRank = rank.text;
      final ci = (p['cat_ir'] as String?) ?? '';
      catIr = kCatIr.contains(ci) ? ci : '';
      join = _d(p['join_date']);
      for (final k in dates.keys) {
        dates[k] = _d(p[k]);
      }
      photo = p['photo'] as String?;
      hist = h;
      cats = c;
      st = Stats.of(all);
      byAircraft = {};
      for (final s in all.where((s) => !s.sim && !s.draft)) {
        byAircraft[s.aircraftName] = (byAircraft[s.aircraftName] ?? 0) + s.total;
      }
    });
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
    if (x == null) return;
    final path = await savePickedPhoto(x);
    if (mounted) setState(() => photo = path);
  }

  Future<void> _save() async {
    final newRank = rank.text.trim();
    if (newRank.isNotEmpty && newRank != oldRank) {
      final d = await showDatePicker(
          context: context, initialDate: DateTime.now(), firstDate: DateTime(1950), lastDate: DateTime.now().add(const Duration(days: 365)), helpText: 'Effective date of rank');
      if (d == null) return;
      await Db.i.addRank(newRank, d);
    }
    await Db.i.saveProfile({
      'name': name.text.trim(),
      'rank': newRank,
      'cat_ir': catIr,
      'join_date': join == null ? '' : ymd(join!),
      for (final e in dates.entries) e.key: e.value == null ? '' : ymd(e.value!),
      'photo': photo,
    });
    if (!mounted) return;
    snack(context, 'Profile saved');
    _load();
  }

  Widget _dateTile(String key) {
    final d = dates[key];
    final valid = key == 'med_date' || key == 'aeb_exam_date';
    String? sub;
    Color? col;
    if (d != null && valid) {
      final exp = DateTime(d.year + 1, d.month, d.day);
      final now = DateTime.now();
      final left = exp.difference(DateTime(now.year, now.month, now.day)).inDays;
      sub = left < 0 ? 'Expired ${-left} days ago (valid until ${dmy(exp)})' : 'Valid until ${dmy(exp)}  -  $left days left';
      col = left < 0 ? C.red : (left <= 30 ? C.amber : C.green);
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event_note_outlined),
      title: Text(labels[key]!),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(d == null ? 'Tap to set' : dmy(d)),
        if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: col)),
      ]),
      trailing: d == null ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => dates[key] = null)),
      onTap: () async {
        final n = await showDatePicker(context: context, initialDate: d ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 30)));
        if (n != null) setState(() => dates[key] = n);
      },
    );
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('PILOT PROFILE')),
        bottom: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Save profile')),
          ),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 20), children: [
          Panel(
            child: Column(children: [
              GestureDetector(
                onTap: _photo,
                child: Stack(alignment: Alignment.bottomRight, children: [
                  CircleAvatar(
                    radius: 54,
                    backgroundImage: fsImage(photo),
                    child: photo == null ? const Icon(Icons.person, size: 50) : null,
                  ),
                  const CircleAvatar(radius: 15, child: Icon(Icons.photo_camera, size: 16)),
                ]),
              ),
              const SizedBox(height: 14),
              TextField(controller: name, decoration: dec('Pilot name')),
              const SizedBox(height: 10),
              TextField(controller: rank, decoration: dec('Current rank')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: catIr.isEmpty ? null : catIr,
                isExpanded: true,
                decoration: dec('CAT IR'),
                items: [for (final c in kCatIr) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() => catIr = v ?? ''),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: const Text('Date of commissioning / joining'),
                subtitle: Text(join == null ? 'Tap to set' : dmy(join!)),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: join ?? DateTime.now(), firstDate: DateTime(1950), lastDate: DateTime.now());
                  if (d != null) setState(() => join = d);
                },
              ),
              if (join != null) Align(alignment: Alignment.centerLeft, child: Text('Service: ${serviceDuration(join!, DateTime.now())}', style: const TextStyle(color: C.green))),
            ]),
          ),
          Fold(
            title: 'Medical, AEB, OPTRAM, CRM',
            icon: Icons.health_and_safety,
            color: C.red,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Annual medical and AEB exam are valid for one year; you get a reminder 30 days before they expire.', style: TextStyle(fontSize: 12)),
              for (final k in dates.keys) _dateTile(k),
            ]),
          ),
          if (cats.isNotEmpty)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Caps('Aircraft categories'),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [for (final c in cats) Chip(label: Text(c))]),
              ]),
            ),
          Fold(
            title: 'Flying summary',
            icon: Icons.flight,
            color: C.cyan,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Total flying hours  ${fmtHm(st.actual)}', style: bigStyle(context, size: 26)),
              Text('Simulator ${fmtHm(st.sim)}   -   Sorties ${st.nActual} actual / ${st.nSim} sim'),
              Text('Day ${fmtHm(st.day)}   -   Night ${fmtHm(st.night)}'),
              if (byAircraft.isNotEmpty) const Divider(),
              for (final e in byAircraft.entries) Row(children: [Expanded(child: Text(e.key)), Text(fmtHm(e.value))]),
            ]),
          ),
          if (hist.isNotEmpty)
            Fold(
              title: 'Rank history',
              icon: Icons.military_tech,
              color: C.amber,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final h in hist) Row(children: [Expanded(child: Text(h['rank'] as String)), Text(dmy(DateTime.parse(h['effective'] as String)))]),
              ]),
            ),
        ]),
      );
}
