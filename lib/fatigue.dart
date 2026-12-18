import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'db.dart';
import 'fatigue_engine.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';

/// One finding line (also used by the sortie form).
class FindingRow extends StatelessWidget {
  final Finding f;
  const FindingRow(this.f, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = f.sev == Sev.bad ? C.red : (f.sev == Sev.warn ? C.amber : C.cyan);
    final i = f.sev == Sev.bad ? Icons.error_outline : (f.sev == Sev.warn ? Icons.warning_amber_rounded : Icons.info_outline);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(i, size: 16, color: c),
        const SizedBox(width: 6),
        Expanded(child: Text(f.text, style: const TextStyle(fontSize: 12.5))),
      ]),
    );
  }
}

class FatChip extends StatelessWidget {
  final String text;
  final Color color;
  const FatChip(this.text, this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .15), border: Border.all(color: color), borderRadius: BorderRadius.circular(20)),
        child: Text(text.toUpperCase(), style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700, color: color)),
      );
}

Color fatColor(double ratio) => ratio >= 1 ? C.red : (ratio >= .8 ? C.orange : (ratio >= .5 ? C.amber : C.green));

class _GaugePainter extends CustomPainter {
  final double frac;
  final Color color, track;
  _GaugePainter(this.frac, this.color, this.track);
  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2 - 14, size.height - 14);
    final c = Offset(size.width / 2, size.height - 8);
    final rect = Rect.fromCircle(center: c, radius: r);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, math.pi, math.pi, false, base..color = track);
    canvas.drawArc(rect, math.pi, math.pi * frac.clamp(0.0, 1.0), false, base..color = color);
    final tick = Paint()
      ..color = track.withValues(alpha: 1)
      ..strokeWidth = 2;
    for (final f in const [.5, .8]) {
      final a = math.pi + math.pi * f;
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * (r - 14), c + Offset(math.cos(a), math.sin(a)) * (r + 14), tick);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.frac != frac || o.color != color;
}

/// Fatigue meter: works from the duty and flight times typed in each sortie.
class FatigueScreen extends StatefulWidget {
  const FatigueScreen({super.key});
  @override
  State<FatigueScreen> createState() => _FatigueState();
}

class _FatigueState extends State<FatigueScreen> {
  FatigueStore store = FatigueStore();
  List<Sortie> flown = [];
  FatigueReport? rep;
  bool ready = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && ready) _recompute();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showTutorial(context, 'fatigue');
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    store = await FatigueStore.load();
    flown = await Db.i.sorties(sim: false, withDrafts: false, withOpening: false);
    if (!mounted) return;
    ready = true;
    _recompute();
  }

  void _recompute() {
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() => rep = FatigueEngine(travelMin: store.travel).evaluate(flown, store.duties, now: now, since: now - 400 * 86400000));
  }

  Future<DateTime?> _pick(String help, DateTime initial) async {
    final d = await showDatePicker(context: context, helpText: help, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 2)));
    if (d == null || !mounted) return null;
    final t = await showTimePicker(
      context: context,
      helpText: help,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
    );
    return t == null ? null : DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  /// Duty that is not a sortie: ground duty, standby, a flight not logged here.
  Future<void> _addDuty() async {
    final a = await _pick('DUTY START', DateTime.now());
    if (a == null || !mounted) return;
    final b = await _pick('DUTY END', a);
    if (b == null || !mounted) return;
    final s = a.millisecondsSinceEpoch, e = b.millisecondsSinceEpoch;
    if (e <= s) return snack(context, 'The end must be after the start.');
    store.duties.add([s, e]);
    store.duties.sort((x, y) => x[0].compareTo(y[0]));
    await store.save();
    _recompute();
  }

  Future<void> _settings() async {
    var text = '${store.travel}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Travel time'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('One-way time from home to the place of work, in minutes. Anything above 30 minutes each way is added to the rest you need after a domestic duty.', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextFormField(initialValue: text, keyboardType: TextInputType.number, decoration: dec('Minutes, one way'), onChanged: (v) => text = v),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    store.travel = (int.tryParse(text.trim()) ?? 30).clamp(0, 240);
    await store.save();
    _recompute();
  }

  void _howItWorks() => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('How the meter works'),
          content: const SingleChildScrollView(
            child: Text(
              'Every sortie that has a takeoff and landing time is placed on a timeline. Sorties that overlap, or are flown back to back on one reporting, become one duty period.\n\n'
              'For each duty period the meter works out:\n'
              '- duty length against the allowed limit (it depends on the aircraft, the mission type, extra crew and split breaks)\n'
              '- the rest needed before the next duty, including time inside the night low (02:00 to 06:00), long duties, post-flight work and long travel\n'
              '- nights flown past midnight in a row\n'
              '- duty in any 72 hours, and flying in 30 days and 12 months\n\n'
              'The dial shows whichever of these is closest to its limit. Times you leave empty are estimated.\n\n'
              'This is an aid. It checks what you enter and is not a clearance to fly.',
              style: TextStyle(fontSize: 13.5),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );

  // ------------------------------------------------------------------ widgets

  Widget _gauge(FatigueReport r) {
    final ratio = r.index / 100;
    final col = fatColor(ratio);
    return Panel(
      accent: col,
      child: Column(children: [
        SizedBox(
          height: 150,
          width: double.infinity,
          child: Stack(alignment: Alignment.bottomCenter, children: [
            Positioned.fill(child: CustomPaint(painter: _GaugePainter(ratio, col, col.withValues(alpha: .18)))),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${r.index.round()}%', style: bigStyle(context, size: 44, color: col)),
                Text(r.band.toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w800, color: col)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(r.index < 1 ? 'Nothing is close to a limit.' : 'Closest limit: ${r.limiter}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
      ]),
    );
  }

  Widget _status(FatigueReport r) {
    final now = r.now;
    final cur = r.current;
    if (cur != null) {
      final el = (now - cur.start) ~/ 60000;
      final left = cur.limitMin - el;
      final col = left < 0 ? C.red : (left < 60 ? C.amber : C.cyan);
      return Panel(
        accent: col,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Caps('On duty', color: col),
          const SizedBox(height: 6),
          Text('${fmtHm(el)} so far, ${fmtHm(cur.limitMin)} allowed', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          HBar(el / math.max(1, cur.limitMin), col),
          const SizedBox(height: 6),
          Text(left >= 0 ? '${fmtHm(left)} of duty left' : 'Over the limit by ${fmtHm(-left)}', style: TextStyle(color: left < 0 ? C.red : null)),
        ]),
      );
    }
    final last = r.last;
    if (last == null) {
      return const Panel(child: Text('No duty recorded yet. Enter the duty start, takeoff, landing and duty end times while filling a sortie.'));
    }
    final earliest = r.earliestNext!;
    final done = now >= earliest;
    final span = math.max(1, earliest - last.restFrom);
    final prog = ((now - last.restFrom) / span).clamp(0.0, 1.0);
    final col = done ? C.green : C.amber;
    return Panel(
      accent: col,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Caps(done ? 'Rested' : 'Resting', color: col),
        const SizedBox(height: 6),
        Text(done ? 'The rest needed has been taken.' : 'Next reporting not before ${fmtStamp(earliest, last.tzEnd)}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        HBar(prog, col),
        const SizedBox(height: 6),
        Text('Rest taken ${fmtHm(math.max(0, r.restElapsedMin ?? 0))} of ${fmtHm(r.restReqMin ?? 0)} needed'
            '${done ? '' : '  -  ${fmtHm(((earliest - now) / 60000).ceil())} to go'}'),
      ]),
    );
  }

  Widget _limit(String title, int used, int max, {String? note}) {
    final ratio = used / math.max(1, max);
    final col = fatColor(ratio);
    return Panel(
      accent: col,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${fmtHm(used)} / ${fmtHm(max)}', style: TextStyle(fontWeight: FontWeight.w800, color: col)),
        ]),
        const SizedBox(height: 6),
        HBar(ratio, col),
        if (ratio >= 1) const Padding(padding: EdgeInsets.only(top: 4), child: Text('LIMIT REACHED', style: TextStyle(color: C.red, fontWeight: FontWeight.w800, fontSize: 11))),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, style: const TextStyle(fontSize: 11.5))),
      ]),
    );
  }

  void _detail(Duty d) {
    final lines = <Widget>[];
    Widget t(String s, {bool bold = false}) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(s, style: TextStyle(fontSize: 13.5, fontWeight: bold ? FontWeight.w700 : null)));
    lines.add(t('${fmtStamp(d.start, d.tz)}  to  ${fmtStamp(d.end, d.tzEnd)}', bold: true));
    lines.add(t('Duty ${fmtHm(d.dutyMin)} of ${fmtHm(d.limitMin)} allowed'));
    if (d.augMin > 0 || d.splitMin > 0) {
      lines.add(t('Limit: ${fmtHm(d.baseMin)} normal${d.augMin > 0 ? ' + ${fmtHm(d.augMin)} extra crew' : ''}${d.splitMin > 0 ? ' + ${fmtHm(d.splitMin)} split duty' : ''}'));
    }
    if (d.flyMin > 0) lines.add(t('Flying (takeoff to landing): ${fmtHm(d.flyMin)} in ${d.legs} sortie${d.legs == 1 ? '' : 's'}'));
    if (d.woclMin > 0) lines.add(t('Inside the night low: ${fmtHm(d.woclMin)}'));
    if (d.nightStreak > 0) lines.add(t('Nights flown past midnight in a row: ${d.nightStreak}'));
    lines.add(t('Duty in 72 h: ${fmtHm(d.duty72Min)} of ${fmtHm(d.limit72Min)}'));
    if (!d.manual) lines.add(t('Flying then: 30 days ${fmtHm(d.fly30)}, 12 months ${fmtHm(d.fly365)}'));
    lines.add(const SizedBox(height: 8));
    lines.add(const Caps('Rest needed after this duty'));
    for (final p in d.restParts(store.travel)) {
      lines.add(t(p));
    }
    lines.add(t('Total ${fmtHm(d.restReqMin)}  -  next reporting not before ${fmtStamp(d.earliestNext, d.tzEnd)}', bold: true));
    if (d.restGotMin != null) lines.add(t('Rest actually taken: ${fmtHm(math.max(0, d.restGotMin!))}'));
    for (final f in d.findings) {
      lines.add(FindingRow(f));
    }
    if (d.manual) {
      lines.add(Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete this duty'),
          onPressed: () async {
            Navigator.pop(context);
            store.duties.removeWhere((x) => x[0] == d.start && x[1] == d.end);
            await store.save();
            _recompute();
          },
        ),
      ));
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .8),
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines)),
        ),
      ),
    );
  }

  Widget _dutyRow(Duty d) {
    final bad = d.has(Sev.bad), warn = d.has(Sev.warn);
    final col = bad ? C.red : (warn ? C.amber : C.green);
    return Panel(
      accent: col,
      padding: const EdgeInsets.all(14),
      onTap: () => _detail(d),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.manual ? 'Other duty' : '${d.legs} sortie${d.legs == 1 ? '' : 's'}${d.intl ? '  -  international' : ''}', style: const TextStyle(fontSize: 11.5)),
            Text('${fmtStamp(d.start, d.tz)}  to  ${fmtClock(d.end, d.tzEnd)}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Duty ${fmtHm(d.dutyMin)} of ${fmtHm(d.limitMin)}   |   rest after ${fmtHm(d.restReqMin)}', style: const TextStyle(fontSize: 12)),
          ]),
        ),
        FatChip(bad ? 'Over' : (warn ? 'Check' : 'OK'), col),
        const Icon(Icons.chevron_right),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = rep;
    return HudPage(
      appBar: AppBar(title: const Text('FATIGUE METER'), actions: [
        IconButton(icon: const Icon(Icons.help_outline), onPressed: _howItWorks),
        IconButton(icon: const Icon(Icons.tune), onPressed: ready ? _settings : null),
      ]),
      fab: FloatingActionButton.extended(onPressed: ready ? _addDuty : null, label: const Text('Other duty'), icon: const Icon(Icons.add)),
      body: (!ready || r == null)
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 100), children: [
              _gauge(r),
              _status(r),
              Fold(title: 'Limits', icon: Icons.speed, color: C.orange, open: true, child: Column(children: [
              _limit('Duty in the last 72 hours', r.duty72, r.limit72),
              _limit('Flying, last 30 days', r.fly30, FRules.fly30),
              _limit('Flying, last 12 months', r.fly365, FRules.fly365),
              if (r.nightStreak > 0)
                Panel(
                  accent: fatColor(r.nightStreak / 3),
                  child: Text('Nights flown past midnight in a row: ${r.nightStreak} of 3${r.nightStreak >= 3 ? '  -  a complete 24 h rest is needed' : ''}'),
                ),
              ])),
              Fold(title: 'Recent duties', icon: Icons.history, color: C.cyan, child: Column(children: [
              if (r.duties.isEmpty)
                const Panel(child: Text('Nothing to show yet. In the sortie form, fill duty start, takeoff, landing and duty end. Sorties without times still count towards the flying limits.')),
              for (final d in r.duties.reversed.take(15)) _dutyRow(d),
              ])),
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Text('An aid only. It checks what you enter and is not a clearance to fly.', style: TextStyle(fontSize: 11.5)),
              ),
            ]),
    );
  }
}
