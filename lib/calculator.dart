import 'package:flutter/material.dart';
import 'theme.dart';
import 'util.dart';

/// Hours-and-minutes calculator that looks and works like a normal calculator.
/// 1:30 = 1 h 30 min. A plain number is hours (1.5 = 1:30). For x and / the second number is an ordinary multiplier.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});
  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  double? acc; // minutes
  String? op;
  String cur = '';
  String expr = '';
  bool fresh = false, error = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTutorial(context, 'calculator'));
  }

  double _mins(String s) {
    if (s.isEmpty) return 0;
    if (s.contains(':')) {
      final p = s.split(':');
      final h = double.tryParse(p[0].isEmpty ? '0' : p[0]) ?? 0;
      final m = double.tryParse(p.length > 1 && p[1].isNotEmpty ? p[1] : '0') ?? 0;
      return h * 60 + m;
    }
    return (double.tryParse(s) ?? 0) * 60;
  }

  double _num(String s) => s.contains(':') ? _mins(s) / 60 : (double.tryParse(s) ?? 0);

  String _fmt(double m) {
    final r = m.round();
    return '${r < 0 ? '-' : ''}${fmtHm(r.abs())}';
  }

  double? _apply(double a, String o, String b) {
    switch (o) {
      case '+':
        return a + _mins(b);
      case '-':
        return a - _mins(b);
      case 'x':
        return a * _num(b);
      case '/':
        final d = _num(b);
        return d == 0 ? null : a / d;
    }
    return null;
  }

  void _clear() => setState(() {
        acc = null;
        op = null;
        cur = '';
        expr = '';
        fresh = false;
        error = false;
      });

  void _digit(String d) => setState(() {
        if (fresh || error) {
          acc = null;
          op = null;
          expr = '';
          cur = '';
          fresh = false;
          error = false;
        }
        if (cur.length >= 9) return;
        if (d == ':') {
          if (cur.contains(':') || cur.contains('.')) return;
          cur = cur.isEmpty ? '0:' : '$cur:';
          return;
        }
        if (d == '.') {
          if (cur.contains(':') || cur.contains('.')) return;
          cur = cur.isEmpty ? '0.' : '$cur.';
          return;
        }
        if (cur.contains(':') && cur.split(':')[1].length >= 2) return;
        cur = (cur == '0') ? d : '$cur$d';
      });

  void _back() => setState(() {
        if (cur.isNotEmpty) cur = cur.substring(0, cur.length - 1);
      });

  void _operator(String o) => setState(() {
        if (error) return;
        fresh = false;
        if (cur.isEmpty) {
          if (acc == null) return;
          op = o;
          expr = '${_fmt(acc!)} ${_sym(o)} ';
          return;
        }
        if (acc == null || op == null) {
          acc = _mins(cur);
        } else {
          final r = _apply(acc!, op!, cur);
          if (r == null) {
            error = true;
            cur = '';
            return;
          }
          acc = r;
        }
        op = o;
        expr = '${_fmt(acc!)} ${_sym(o)} ';
        cur = '';
      });

  void _equals() => setState(() {
        if (acc == null || op == null || cur.isEmpty) return;
        final r = _apply(acc!, op!, cur);
        expr = '$expr$cur =';
        if (r == null) {
          error = true;
          cur = '';
          return;
        }
        acc = r;
        op = null;
        cur = '';
        fresh = true;
      });

  String _sym(String o) => o == 'x' ? '\u00d7' : (o == '/' ? '\u00f7' : (o == '-' ? '\u2212' : '+'));

  Widget _key(String label, VoidCallback f, {Color? bg, Color? fg, IconData? icon}) {
    final cs = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: bg ?? cs.surfaceContainerHighest.withValues(alpha: .75),
        foregroundColor: fg ?? cs.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        padding: EdgeInsets.zero,
      ),
      onPressed: f,
      child: icon != null ? Icon(icon, size: 26) : Text(label, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w300)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pr = Theme.of(context).colorScheme.primary;
    final shown = error ? 'Error' : (cur.isNotEmpty ? cur : (acc != null ? _fmt(acc!) : '0:00'));
    Widget o(String v) => _key(_sym(v), () => _operator(v), bg: pr.withValues(alpha: .22), fg: pr);
    return HudPage(
      appBar: AppBar(title: const Text('H:M CALCULATOR'), actions: [IconButton(icon: const Icon(Icons.help_outline), onPressed: () => showTutorial(context, 'calculator', force: true))]),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(children: [
          Panel(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: SizedBox(
              width: double.infinity,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(expr.isEmpty ? ' ' : expr, style: const TextStyle(fontSize: 15)),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(shown, style: bigStyle(context, size: 56, color: error ? C.red : pr)),
                ),
                Text(cur.isEmpty ? 'hours : minutes' : (cur.contains(':') ? 'hours : minutes' : 'number'), style: const TextStyle(fontSize: 11)),
              ]),
            ),
          ),
          Expanded(
            child: GridView.count(
              crossAxisCount: 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.15,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _key('C', _clear, bg: C.red.withValues(alpha: .25), fg: C.red),
                _key('', _back, icon: Icons.backspace_outlined),
                o('/'),
                o('x'),
                for (final d in const ['7', '8', '9']) _key(d, () => _digit(d)),
                o('-'),
                for (final d in const ['4', '5', '6']) _key(d, () => _digit(d)),
                o('+'),
                for (final d in const ['1', '2', '3']) _key(d, () => _digit(d)),
                _key('.', () => _digit('.')),
                _key('0', () => _digit('0')),
                _key('00', () {
                  _digit('0');
                  _digit('0');
                }),
                _key(':', () => _digit(':'), bg: C.violet.withValues(alpha: .22), fg: C.violet),
                _key('=', _equals, bg: pr, fg: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF021018) : Colors.white),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
