import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'db.dart';
import 'theme.dart';
import 'util.dart';

/// Digital HH:MM counter. Hours move by 1, minutes by 5 (00, 05 ... 55). Tap a number to type / pick it.
class TimeCounter extends StatelessWidget {
  final String label;
  final IconData? icon;
  final int minutes;
  final ValueChanged<int> onChanged;
  const TimeCounter({super.key, required this.label, required this.minutes, required this.onChanged, this.icon});

  int get _h => minutes ~/ 60;
  int get _m => minutes % 60;
  void _set(int v) => onChanged(v < 0 ? 0 : (v > 99999 ? 99999 : v));

  Future<void> _editHours(BuildContext c) async {
    final ctl = TextEditingController(text: _h.toString());
    final r = await showDialog<int>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('Hours'),
        content: TextField(controller: ctl, autofocus: true, keyboardType: TextInputType.number, decoration: dec('HH')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, int.tryParse(ctl.text) ?? 0), child: const Text('Set')),
        ],
      ),
    );
    if (r != null) _set(r * 60 + _m);
  }

  Future<void> _editMinutes(BuildContext c) async {
    final r = await showDialog<int>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('Minutes'),
        content: Wrap(spacing: 8, runSpacing: 8, children: [
          for (var m = 0; m < 60; m += 5)
            ChoiceChip(
              label: Text(m.toString().padLeft(2, '0')),
              selected: m == _m,
              onSelected: (_) => Navigator.pop(d, m),
            ),
        ]),
      ),
    );
    if (r != null) _set(_h * 60 + r);
  }

  Widget _arrow(BuildContext c, IconData i, VoidCallback f) => InkResponse(
        onTap: f,
        radius: 22,
        child: Padding(padding: const EdgeInsets.all(2), child: Icon(i, size: 24, color: Theme.of(c).colorScheme.primary)),
      );

  Widget _cell(BuildContext c, String t, VoidCallback up, VoidCallback down, VoidCallback tap) {
    final pr = Theme.of(c).colorScheme.primary;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _arrow(c, Icons.keyboard_arrow_up, up),
      GestureDetector(
        onTap: tap,
        child: Container(
          width: 50,
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pr.withValues(alpha: .08),
            border: Border.all(color: pr.withValues(alpha: .45)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(t,
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w300,
                  color: pr,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ),
      _arrow(c, Icons.keyboard_arrow_down, down),
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) Icon(icon, size: 14),
          if (icon != null) const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _cell(context, _h.toString().padLeft(2, '0'), () => _set(minutes + 60), () => _set(minutes - 60), () => _editHours(context)),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 3), child: Text(':', style: TextStyle(fontSize: 24))),
          _cell(context, _m.toString().padLeft(2, '0'), () => _set(minutes + 5), () => _set(minutes - 5), () => _editMinutes(context)),
        ]),
      ]);
}

/// ICAO field with offline lookup against the bundled airport list.
class AirportField extends StatefulWidget {
  final String label, initial;
  final ValueChanged<String> onChanged;
  const AirportField({super.key, required this.label, required this.initial, required this.onChanged});
  @override
  State<AirportField> createState() => _AirportFieldState();
}

class _AirportFieldState extends State<AirportField> {
  String code = '';
  Map<String, Object?>? hit;

  @override
  void initState() {
    super.initState();
    code = widget.initial;
    _look();
  }

  Future<void> _look() async {
    final h = code.length == 4 ? await Db.i.airport(code) : null;
    if (mounted) setState(() => hit = h);
  }

  @override
  Widget build(BuildContext context) {
    final h = hit;
    final info = h != null
        ? '${h['name']} - ${h['country']}  (${(h['lat'] as num).toStringAsFixed(3)}, ${(h['lon'] as num).toStringAsFixed(3)})'
        : (code.length == 4 ? 'Not in the airport list - saved as typed' : '');
    return LayoutBuilder(
      builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Autocomplete<Map<String, Object?>>(
          initialValue: TextEditingValue(text: widget.initial),
          displayStringForOption: (o) => o['icao'] as String,
          optionsBuilder: (v) => Db.i.searchAirports(v.text),
          onSelected: (o) {
            code = o['icao'] as String;
            widget.onChanged(code);
            _look();
          },
          fieldViewBuilder: (c, ctl, focus, _) => TextField(
            controller: ctl,
            focusNode: focus,
            textCapitalization: TextCapitalization.characters,
            decoration: dec(widget.label, hint: 'ICAO code, e.g. VIAG'),
            onChanged: (v) {
              code = v.trim().toUpperCase();
              widget.onChanged(code);
              _look();
            },
          ),
          optionsViewBuilder: (c, onSel, opts) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 260, maxWidth: box.maxWidth),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final o in opts)
                      ListTile(
                        dense: true,
                        title: Text('${o['icao']}${(o['iata'] as String).isEmpty ? '' : '  |  ${o['iata']}'}'),
                        subtitle: Text('${o['name']} - ${o['country']}'),
                        onTap: () => onSel(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (info.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(info, style: TextStyle(fontSize: 11.5, color: h != null ? C.green : C.amber)),
          ),
      ]),
    );
  }
}

class Period {
  final String key;
  final DateTime? from, to;
  const Period(this.key, [this.from, this.to]);
  static Period preset(String k) {
    final n = DateTime.now();
    switch (k) {
      case '30d':
        return Period(k, n.subtract(const Duration(days: 30)));
      case '90d':
        return Period(k, n.subtract(const Duration(days: 90)));
      case '6m':
        return Period(k, DateTime(n.year, n.month - 6, n.day));
      case '1y':
        return Period(k, DateTime(n.year - 1, n.month, n.day));
      default:
        return const Period('all');
    }
  }

  String? get f => from == null ? null : ymd(from!);
  String? get t => to == null ? null : ymd(to!);
}

class PeriodBar extends StatelessWidget {
  final Period value;
  final ValueChanged<Period> onChanged;
  const PeriodBar({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final e in const {'all': 'All time', '30d': '30 days', '90d': '90 days', '6m': '6 months', '1y': '1 year'}.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text(e.value), selected: value.key == e.key, onSelected: (_) => onChanged(Period.preset(e.key))),
            ),
          ChoiceChip(
            label: Text(value.key == 'custom' ? '${dmy(value.from!)} - ${dmy(value.to!)}' : 'Custom range'),
            selected: value.key == 'custom',
            onSelected: (_) async {
              final r = await showDateRangePicker(
                  context: context, firstDate: DateTime(1950), lastDate: DateTime.now().add(const Duration(days: 1)));
              if (r != null) onChanged(Period('custom', r.start, r.end));
            },
          ),
        ]),
      );
}

class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});
  static Color colorOf(String s) => s == 'Active' ? C.green : (s == 'Expiring Soon' ? C.amber : ((s == 'Not set' || s == 'Not eligible') ? Colors.grey : C.red));
  @override
  Widget build(BuildContext context) {
    final c = colorOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .15), border: Border.all(color: c), borderRadius: BorderRadius.circular(20)),
      child: Text(status.toUpperCase(), style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700, color: c)),
    );
  }
}

class HBar extends StatelessWidget {
  final double frac;
  final Color color;
  const HBar(this.frac, this.color, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
            value: frac.isNaN ? 0 : frac.clamp(0.0, 1.0).toDouble(), minHeight: 6, color: color, backgroundColor: color.withValues(alpha: .15)),
      );
}

void snack(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

/// The day / night counters of one sortie (or opening balance), depending on the engine type.
/// [v] is changed in place; [onChanged] is called afterwards so the caller can rebuild.
class RoleCounters extends StatelessWidget {
  final bool multi;
  final List<int> v;
  final VoidCallback onChanged;
  const RoleCounters({super.key, required this.multi, required this.v, required this.onChanged});

  Widget _role(String role, int day, int night) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Caps(role),
          Row(children: [
            Expanded(
              child: TimeCounter(
                  label: 'Day',
                  icon: Icons.wb_sunny_outlined,
                  minutes: v[day],
                  onChanged: (x) {
                    v[day] = x;
                    onChanged();
                  }),
            ),
            Expanded(
              child: TimeCounter(
                  label: 'Night',
                  icon: Icons.nightlight_outlined,
                  minutes: v[night],
                  onChanged: (x) {
                    v[night] = x;
                    onChanged();
                  }),
            ),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _role('Dual', 0, 1),
        if (multi) ...[_role('First pilot', 4, 5), _role('Second pilot', 6, 7)] else _role('Solo', 2, 3),
      ]);
}

/// Bottom sheet with a search box; returns the chosen entry.
Future<String?> pickFromList(BuildContext context, String title, List<String> options) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (d) => _PickSheet(title, options),
    );

class _PickSheet extends StatefulWidget {
  final String title;
  final List<String> options;
  const _PickSheet(this.title, this.options);
  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final list = widget.options.where((o) => o.toLowerCase().contains(q.toLowerCase())).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Caps(widget.title)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(decoration: dec('Search', suffix: const Icon(Icons.search)), onChanged: (v) => setState(() => q = v)),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Nothing found'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => ListTile(title: Text(list[i]), onTap: () => Navigator.pop(context, list[i])),
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Text field that suggests earlier entries while typing and also has a pop-up list (arrow) to pick from.
/// Anything new that is typed is simply kept as typed.
class SuggestField extends StatefulWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final List<String> options;
  final TextCapitalization caps;
  final ValueChanged<String>? onChanged;
  const SuggestField({
    super.key,
    required this.label,
    required this.controller,
    required this.options,
    this.hint,
    this.caps = TextCapitalization.words,
    this.onChanged,
  });
  @override
  State<SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<SuggestField> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => RawAutocomplete<String>(
          textEditingController: widget.controller,
          focusNode: focus,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            final l = q.isEmpty ? widget.options : widget.options.where((o) => o.toLowerCase().contains(q) && o.toLowerCase() != q);
            return l.take(8);
          },
          onSelected: (s) => widget.onChanged?.call(s),
          fieldViewBuilder: (c, ctl, fn, submit) => TextField(
            controller: ctl,
            focusNode: fn,
            textCapitalization: widget.caps,
            decoration: dec(
              widget.label,
              hint: widget.hint,
              suffix: IconButton(
                icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                onPressed: widget.options.isEmpty
                    ? null
                    : () async {
                        final r = await pickFromList(context, widget.label, widget.options);
                        if (r != null) {
                          ctl.text = r;
                          widget.onChanged?.call(r);
                        }
                      },
              ),
            ),
            onChanged: widget.onChanged,
          ),
          optionsViewBuilder: (c, onSel, opts) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 240, maxWidth: box.maxWidth),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [for (final o in opts) ListTile(dense: true, title: Text(o), onTap: () => onSel(o))],
                ),
              ),
            ),
          ),
        ),
      );
}

/// Small credit line shown at the bottom of the splash and login screens (the full credit is in Settings).
class CreditFooter extends StatelessWidget {
  const CreditFooter({super.key});
  @override
  Widget build(BuildContext context) {
    final pr = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Developed by Mehakdeep Singh',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, letterSpacing: 1.6, color: pr.withValues(alpha: .75))),
        const SizedBox(height: 3),
        Text('Report bugs: 7340944427',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, letterSpacing: 1.2, color: pr.withValues(alpha: .75))),
      ]),
    );
  }
}
