import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'platform/fsx.dart';

/// Minutes -> "HH:MM".
String fmtHm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String dmy(DateTime d) => DateFormat('dd MMM yyyy').format(d);

List<List<String>> parseCsv(String s) {
  final rows = <List<String>>[];
  var row = <String>[];
  final f = StringBuffer();
  var q = false;
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (q) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          f.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        f.write(ch);
      }
    } else if (ch == '"') {
      q = true;
    } else if (ch == ',') {
      row.add(f.toString());
      f.clear();
    } else if (ch == '\n') {
      row.add(f.toString());
      f.clear();
      rows.add(row);
      row = <String>[];
    } else if (ch != '\r') {
      f.write(ch);
    }
  }
  if (f.isNotEmpty || row.isNotEmpty) {
    row.add(f.toString());
    rows.add(row);
  }
  return rows;
}

String toCsv(List<List<String>> rows) =>
    rows.map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(',')).join('\n');

Future<String> savePhoto(String src) async {
  final dir = await fsDocsDir();
  final dest = p.join(dir, 'photo_${DateTime.now().millisecondsSinceEpoch}${p.extension(src)}');
  await fsWrite(dest, await fsRead(src));
  return dest;
}

/// Saves a photo chosen with the image picker (works on the phone and in the browser).
Future<String> savePickedPhoto(XFile x) async {
  final dir = await fsDocsDir();
  var ext = p.extension(x.name.isNotEmpty ? x.name : x.path).toLowerCase();
  if (ext.isEmpty || ext.length > 6) ext = '.jpg';
  final dest = p.join(dir, 'photo_${DateTime.now().millisecondsSinceEpoch}$ext');
  await fsWrite(dest, await x.readAsBytes());
  return dest;
}

/// Content type of an exported file (used when sharing from the browser).
String mimeFor(String path) {
  switch (p.extension(path).toLowerCase()) {
    case '.xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case '.csv':
      return 'text/csv';
    case '.pdf':
      return 'application/pdf';
    case '.elbk':
    case '.elbstatus':
      return 'application/octet-stream';
    default:
      return 'application/octet-stream';
  }
}

Future<String?> pickFormat(BuildContext c) => showModalBottomSheet<String>(
      context: c,
      builder: (d) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(12), child: Caps('Export as')),
          for (final f in const ['pdf', 'xlsx', 'csv'])
            ListTile(
              leading: Icon(f == 'pdf' ? Icons.picture_as_pdf_outlined : Icons.table_chart_outlined),
              title: Text(f.toUpperCase()),
              onTap: () => Navigator.pop(d, f),
            ),
        ]),
      ),
    );

/// Asks for a format, writes the file and opens the share sheet.
Future<void> exportFlow(BuildContext context,
    {required String fileBase,
    required String title,
    List<String> meta = const [],
    required List<String> headers,
    required List<List<String>> rows}) async {
  final fmt = await pickFormat(context);
  if (fmt == null) return;
  final path = p.join(fsTempDir(), '${fileBase}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.$fmt');
  if (fmt == 'csv') {
    await fsWrite(
        path,
        utf8.encode(toCsv([
          ...meta.map((m) => [m]),
          if (meta.isNotEmpty) [''],
          headers,
          ...rows,
        ])));
  } else if (fmt == 'xlsx') {
    final x = xl.Excel.createExcel();
    final sh = x[x.getDefaultSheet() ?? 'Sheet1'];
    for (final m in meta) {
      sh.appendRow([xl.TextCellValue(m)]);
    }
    if (meta.isNotEmpty) sh.appendRow([xl.TextCellValue('')]);
    sh.appendRow(headers.map((e) => xl.TextCellValue(e)).toList());
    for (final r in rows) {
      sh.appendRow(r.map((e) => xl.TextCellValue(e)).toList());
    }
    final bytes = x.encode();
    if (bytes == null) return;
    await fsWrite(path, bytes);
  } else {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      build: (_) => [
        pw.Header(level: 0, child: pw.Text(title, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold))),
        for (final m in meta) pw.Text(m, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: rows,
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 7),
        ),
      ],
    ));
    await fsWrite(path, await doc.save());
  }
  await shareFilesSafe([XFile(path)], text: title);
}

// ---------------------------------------------------------------- tutorials

class TutStep {
  final IconData icon;
  final String title, text;
  const TutStep(this.icon, this.title, this.text);
}

const tutorials = <String, List<TutStep>>{
  'home': [
    TutStep(Icons.dashboard_outlined, 'Your dashboard',
        'Total flying hours, simulator hours, sorties and currency status at a glance. Tap Total Flying Hours for an aircraft-wise breakdown, then tap an aircraft for every type of hours.'),
    TutStep(Icons.notifications_active_outlined, 'Currency alerts',
        'Currencies close to expiry, or already expired, are highlighted here automatically.'),
  ],
  'logbook': [
    TutStep(Icons.add_circle_outline, 'Add a sortie',
        'Tap Add sortie. Pick the aircraft first: single-engine aircraft show 4 counters, multi-engine aircraft show 6.'),
    TutStep(Icons.timer_outlined, 'HH:MM counters',
        'Use the arrows to move hours by 1 and minutes by 5. Tap the number to type or pick it directly.'),
    TutStep(Icons.lock_outline, 'Deleting',
        'Every delete asks for your password first. If you leave a sortie half-way, it is saved as a draft.'),
  ],
  'simulator': [
    TutStep(Icons.view_in_ar_outlined, 'Simulator logbook',
        'Simulator sorties are kept completely separate from actual flying, with the same entry form.'),
  ],
  'calculator': [
    TutStep(Icons.calculate_outlined, 'Hours and minutes calculator',
        'Type 1:30 for 1 h 30 min using the : key. A plain number counts as hours (1.5 = 1:30). Use + and - to add or subtract flight times; x and / take an ordinary number, e.g. 1:30 x 3.'),
  ],
  'currency': [
    TutStep(Icons.workspace_premium_outlined, 'Clearances',
        'The Clearance tab lists every currency. Mark what you are cleared for (captain, copilot, eligible). A clearance expires when its currency expires, and CAT IR progress shows the hours you still need.'),
    TutStep(Icons.verified_outlined, 'Create your own currencies',
        'Tap New currency, set the validity, the number of sorties needed and whether actual or simulator flying counts.'),
    TutStep(Icons.link, 'Renew from a sortie',
        'While entering a sortie you can tick the currencies it counts towards. Expiry is worked out automatically.'),
  ],
  'aircraft': [
    TutStep(Icons.flight, 'Your aircraft',
        'Add each aircraft, its tail numbers and its simulator type. Single-engine or multi-engine decides which counters appear in the sortie form.'),
  ],
  'fatigue': [
    TutStep(Icons.bedtime_outlined, 'Fatigue meter',
        'The meter is fed by the duty start, takeoff, landing and duty end times you enter in each sortie. The dial shows whichever limit you are closest to.'),
    TutStep(Icons.hotel_outlined, 'Rest and next duty',
        'After every duty it works out the rest you need and the earliest time you can report again. Tap a duty in the list to see how that rest was worked out.'),
  ],
  'profile': [
    TutStep(Icons.badge_outlined, 'Pilot profile',
        'Enter your name, rank, CAT IR, joining date and photograph, plus medical, AEB, OPTRAM and CRM dates. Rank changes are stored with their effective date.'),
  ],
};

Future<void> showTutorial(BuildContext context, String key, {bool force = false}) async {
  final steps = tutorials[key];
  if (steps == null) return;
  final prefs = await SharedPreferences.getInstance();
  if (!force && (prefs.getBool('tut_$key') ?? false)) return;
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _TutDialog(steps));
  await prefs.setBool('tut_$key', true);
}

class _TutDialog extends StatefulWidget {
  final List<TutStep> steps;
  const _TutDialog(this.steps);
  @override
  State<_TutDialog> createState() => _TutDialogState();
}

class _TutDialogState extends State<_TutDialog> {
  final pc = PageController();
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final last = i == widget.steps.length - 1;
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 250,
            child: PageView(
              controller: pc,
              onPageChanged: (v) => setState(() => i = v),
              children: [
                for (final s in widget.steps)
                  Column(children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [C.cyan, C.blue])),
                      child: Icon(s.icon, size: 46, color: Colors.white),
                    ),
                    const SizedBox(height: 16),
                    Text(s.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Text(s.text, textAlign: TextAlign.center),
                  ]),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < widget.steps.length; k++)
              Container(
                margin: const EdgeInsets.all(3),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: k == i ? C.cyan : Colors.grey.withValues(alpha: .4)),
              ),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Skip')),
            FilledButton(
              onPressed: () => last
                  ? Navigator.pop(context)
                  : pc.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
              child: Text(last ? 'Done' : 'Next'),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Share files. iPad needs an anchor rectangle for the share sheet, otherwise it throws.
Future<void> shareFilesSafe(List<XFile> files, {String? text}) async {
  if (kIsWeb) {
    // Browser: files live in browser storage. Use the share sheet when the browser has one,
    // otherwise download the file.
    final list = <XFile>[
      for (final f in files) XFile.fromData(await fsRead(f.path), name: p.basename(f.path), mimeType: mimeFor(f.path)),
    ];
    try {
      await Share.shareXFiles(list, text: text);
      return;
    } catch (_) {}
    for (final f in files) {
      await fsDownload(f.path, mimeFor(f.path));
    }
    return;
  }
  final v = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = v.physicalSize / v.devicePixelRatio;
  await Share.shareXFiles(
    files,
    text: text,
    sharePositionOrigin: Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: 1, height: 1),
  );
}
