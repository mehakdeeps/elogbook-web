import 'package:flutter/material.dart';
import 'calculator.dart';
import 'currency.dart';
import 'db.dart';
import 'home.dart';
import 'learn.dart';
import 'setup.dart';
import 'sortie_list.dart';
import 'theme.dart';

/// Five primary sections on a floating rounded bottom bar.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pr = await Db.i.profile();
      if (((pr['setup_done'] as int?) ?? 0) == 0 && mounted) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const SetupHub(first: true)));
        if (mounted) setState(() => i = 0);
      }
      // daily lesson pop-up (once a day); tomorrow's lesson is downloaded in the background
      if (mounted) await Learn.maybeShow(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomeScreen(onGo: (n) => setState(() => i = n)),
      const SortieListScreen(sim: false),
      const CalculatorScreen(),
      const SortieListScreen(sim: true),
      const CurrencyScreen(),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: KeyedSubtree(key: ValueKey(i), child: pages[i]),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF162052) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 14, offset: Offset(0, -3))],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Row(children: [
              for (var n = 0; n < _items.length; n++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => i = n),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: n == i ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_items[n].$3, _items[n].$3.withValues(alpha: .75)]) : null,
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(n == i ? _items[n].$2 : _items[n].$1, size: 28, color: n == i ? Colors.white : (dark ? Colors.white54 : Colors.black45)),
                        const SizedBox(height: 2),
                        Text(_items[n].$4, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: n == i ? Colors.white : (dark ? Colors.white54 : Colors.black45))),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  static const _items = <(IconData, IconData, Color, String)>[
    (Icons.home_outlined, Icons.home, Color(0xFF1E9BFF), 'HOME'),
    (Icons.menu_book_outlined, Icons.menu_book, Color(0xFFFF8A3D), 'LOGBOOK'),
    (Icons.calculate_outlined, Icons.calculate, Color(0xFF38C172), 'CALC'),
    (Icons.flight_outlined, Icons.flight, Color(0xFFB07CFF), 'SIM'),
    (Icons.verified_outlined, Icons.verified, Color(0xFFFF5CA8), 'CURRENCY'),
  ];
}
