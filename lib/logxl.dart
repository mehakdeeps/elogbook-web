import 'dart:math' as math;
import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as pth;
import 'package:share_plus/share_plus.dart';
import 'db.dart';
import 'extra.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'platform/fsx.dart';

/// The paper-logbook page (Flying_Log_Book_Page69.xlsx) used for EVERY summary in the app.
///
///   rows 1-4   headings
///   row  5     total brought forward (previous month)
///   rows 6-21  the sorties of the month (16 per page; a month with more gets a continuation page)
///   row  22    hours of the month in the ACTIVE aircraft
///   row  23    progressive (aggregate) hours in the ACTIVE aircraft
///   row  24    Page Total          row 25  Aggregate Total (= brought forward + page total)
///   row  26    column numbers      rows 28-29  grand totals (cols 1-10)
///   columns U onwards (14, 15 ...): the pilot's custom hour columns (NVG ...), to the right of Actual instrument.
///   They follow the same rows (brought forward, month, active aircraft, page total, aggregate) but are
///   separate hours: they are NOT part of columns (1)-(13) or of the grand totals.
const int _kFirstSortieRow = 6;
const int _kRowsPerPage = 16;
const int _kRowCf = 5, _kRowActMonth = 22, _kRowActProg = 23, _kRowPage = 24, _kRowAgg = 25, _kRowNums = 26, _kRowGrand = 28, _kRowGrandCf = 29;

/// Template column widths, A..T.
const List<double> _kWidths = [9, 9, 14, 10, 24, 24, 40, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 12, 10, 10];
const String _kShade = '#EEF2E0';
const double _kExtraWidth = 12;

/// Index of the last column of the page being written (19 = T, more with custom columns).
int _lastCol = 19;

/// Exercise column: EX(T/O-LDG)APP RWY,NOTE
/// exercise, then the take-off and landing airfield in brackets, then the approach and runway
/// (for example "VOR 20"), then the note typed by the pilot.
String exerciseText(Sortie s, {Set<String>? show}) {
  bool on(String k) => show == null || show.contains(k);
  final b = StringBuffer();
  if (on('profile')) b.write(s.profile.trim());
  if (on('airfield')) {
    final t = s.toIcao.trim(), l = s.ldgIcao.trim();
    if (t.isNotEmpty || l.isNotEmpty) b.write('(${t.isEmpty ? '----' : t}-${l.isEmpty ? '----' : l})');
  }
  final ap = on('approach') ? s.approaches.trim() : '';
  final rw = on('runway') ? s.runway.trim() : '';
  b.write([ap, rw].where((e) => e.isNotEmpty).join(' '));
  final n = on('notes') ? s.notes.trim().replaceAll(RegExp(r'\s+'), ' ') : '';
  if (n.isNotEmpty) b.write(b.isEmpty ? n : ',$n');
  return b.toString();
}

String _hm(int m) => '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
String _hmBlank(int m) => m == 0 ? '' : _hm(m);

/// The 13 numbered columns of the logbook page, in order (1)..(13), followed by the custom columns (14)...
List<int> _cols13(Sortie s, [ExtraBook? xb]) {
  final o = List<int>.filled(13 + (xb?.cols.length ?? 0), 0);
  if (s.multi) {
    o[4] = s.v[0];
    o[5] = s.v[4];
    o[6] = s.v[6];
    o[7] = s.v[1];
    o[8] = s.v[5];
    o[9] = s.v[7];
  } else {
    o[0] = s.v[0];
    o[1] = s.v[2];
    o[2] = s.v[1];
    o[3] = s.v[3];
  }
  o[10] = s.routeCaptain;
  o[11] = s.simInstr;
  o[12] = s.actInstr;
  if (xb != null) {
    for (var j = 0; j < xb.cols.length; j++) {
      o[13 + j] = xb.of(s, xb.cols[j]);
    }
  }
  return o;
}

List<int> _add(List<int> a, List<int> b) => [for (var i = 0; i < a.length; i++) a[i] + b[i]];

class _Page {
  final int year, month, part;
  final List<Sortie> rows;
  late List<int> bf, pageTot, agg, actMonth, actProg;
  _Page(this.year, this.month, this.part, this.rows, int width) {
    bf = List.filled(width, 0);
    pageTot = List.filled(width, 0);
    agg = List.filled(width, 0);
    actMonth = List.filled(width, 0);
    actProg = List.filled(width, 0);
  }
}

xl.CellIndex _ix(int col, int row) => xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row - 1);

xl.Border _bd(xl.BorderStyle s) => xl.Border(borderStyle: s, borderColorHex: xl.ExcelColor.black);

xl.CellStyle _style(int col, {bool bold = false, int size = 10, bool shade = false, xl.HorizontalAlign h = xl.HorizontalAlign.Center}) {
  final left = col == 0 ? xl.BorderStyle.Medium : (col == 7 || col == 11 || col == 17 || col == 18 || col == 20 ? xl.BorderStyle.Double : xl.BorderStyle.Thin);
  final right = col == _lastCol ? xl.BorderStyle.Medium : xl.BorderStyle.Thin;
  return xl.CellStyle(
    bold: bold,
    fontSize: size,
    backgroundColorHex: xl.ExcelColor.fromHexString(shade ? _kShade : '#FFFFFF'),
    horizontalAlign: h,
    verticalAlign: xl.VerticalAlign.Center,
    textWrapping: xl.TextWrapping.WrapText,
    leftBorder: _bd(left),
    rightBorder: _bd(right),
    topBorder: _bd(xl.BorderStyle.Thin),
    bottomBorder: _bd(xl.BorderStyle.Thin),
  );
}

/// Writes [text] into the box c1..c2 / r1..r2 (columns 0-based, rows 1-based), merged when it spans several cells.
void _box(xl.Sheet sh, int c1, int r1, int c2, int r2, String text,
    {bool bold = false, int size = 10, bool shade = false, xl.HorizontalAlign h = xl.HorizontalAlign.Center}) {
  if (c1 != c2 || r1 != r2) sh.merge(_ix(c1, r1), _ix(c2, r2));
  for (var r = r1; r <= r2; r++) {
    for (var c = c1; c <= c2; c++) {
      sh.cell(_ix(c, r)).cellStyle = _style(c, bold: bold, size: size, shade: shade, h: h);
    }
  }
  if (text.isNotEmpty) sh.cell(_ix(c1, r1)).value = xl.TextCellValue(text);
}

void _heights(xl.Sheet sh, int row, Iterable<MapEntry<int, String>> texts) {
  var lines = 1;
  for (final e in texts) {
    final w = _kWidths[e.key] * 0.95;
    final l = (e.value.length / w).ceil();
    if (l > lines) lines = l;
  }
  sh.setRowHeight(row - 1, math.max(21.0, lines * 13.0 + 7));
}

void _writePage(xl.Sheet sh, _Page p, {required bool sim, required Map<String, Aircraft> fleet, Aircraft? active, required ExtraBook xb}) {
  final nx = xb.cols.length;
  _lastCol = 19 + nx;
  for (var i = 0; i < _kWidths.length; i++) {
    sh.setColumnWidth(i, _kWidths[i]);
  }
  for (var j = 0; j < nx; j++) {
    sh.setColumnWidth(20 + j, _kExtraWidth);
  }

  // ---- headings (same layout as the template)
  _box(sh, 0, 1, 1, 2, 'Year\n${p.year}', bold: true, size: 9, shade: true);
  _box(sh, 2, 1, 3, 2, sim ? 'SIMULATOR' : 'AIRCRAFT', bold: true, size: 9, shade: true);
  _box(sh, 4, 1, 4, 4, 'Pilot or 1st Pilot', bold: true, size: 9, shade: true);
  _box(sh, 5, 1, 5, 4, '2nd Pilot, Pupil or Passenger', bold: true, size: 9, shade: true);
  _box(sh, 6, 1, 6, 2, 'EXERCISE', bold: true, size: 9, shade: true);
  _box(sh, 7, 1, 10, 1, 'Single Engine Aircraft', bold: true, size: 9, shade: true);
  _box(sh, 11, 1, 16, 1, 'Multi Engine aircraft', bold: true, size: 9, shade: true);
  _box(sh, 17, 1, 17, 3, 'Route Captain', bold: true, size: 9, shade: true);
  _box(sh, 18, 1, 19, 2, 'Instr/Cloud Flying (incl cols (1) to (10))', bold: true, size: 9, shade: true);
  _box(sh, 7, 2, 8, 2, 'Day', bold: true, size: 9, shade: true);
  _box(sh, 9, 2, 10, 2, 'Night', bold: true, size: 9, shade: true);
  _box(sh, 11, 2, 13, 2, 'Day', bold: true, size: 9, shade: true);
  _box(sh, 14, 2, 16, 2, 'Night', bold: true, size: 9, shade: true);
  _box(sh, 0, 3, 0, 4, 'Month', bold: true, size: 9, shade: true);
  _box(sh, 1, 3, 1, 4, 'Date', bold: true, size: 9, shade: true);
  _box(sh, 2, 3, 2, 4, 'Type', bold: true, size: 9, shade: true);
  _box(sh, 3, 3, 3, 4, 'No.', bold: true, size: 9, shade: true);
  _box(sh, 6, 3, 6, 4, 'Total brought forward', bold: true, size: 9, shade: true);
  const sub = ['Dual', 'Pilot', 'Dual', 'Pilot', 'Dual', '1st Pilot', '2nd Pilot', 'Dual', '1st Pilot', '2nd Pilot'];
  for (var i = 0; i < sub.length; i++) {
    _box(sh, 7 + i, 3, 7 + i, 3, sub[i], bold: true, size: 9, shade: true);
  }
  _box(sh, 18, 3, 18, 3, 'Simulated', bold: true, size: 9, shade: true);
  _box(sh, 19, 3, 19, 3, 'Actual', bold: true, size: 9, shade: true);
  for (var i = 0; i < 13; i++) {
    _box(sh, 7 + i, 4, 7 + i, 4, '(${i + 1})', size: 9, shade: true);
  }
  // custom hour columns, to the right of "Actual" instrument
  if (nx > 0) {
    _box(sh, 20, 1, 19 + nx, 1, 'Custom hours (separate, not in totals)', bold: true, size: 8, shade: true);
    for (var j = 0; j < nx; j++) {
      _box(sh, 20 + j, 2, 20 + j, 3, xb.cols[j].name, bold: true, size: 8, shade: true);
      _box(sh, 20 + j, 4, 20 + j, 4, '(${14 + j})', size: 9, shade: true);
    }
  }
  sh.setRowHeight(0, 22);
  sh.setRowHeight(1, 22);
  sh.setRowHeight(2, nx > 0 ? 34 : 24);
  sh.setRowHeight(3, 18);

  // ---- row 5: brought forward from the previous month
  void blankRow(int r) {
    for (var c = 0; c <= _lastCol; c++) {
      _box(sh, c, r, c, r, '');
    }
  }

  blankRow(_kRowCf);
  _box(sh, 6, _kRowCf, 6, _kRowCf, 'Total brought forward', bold: true, h: xl.HorizontalAlign.Right);
  for (var i = 0; i < 13; i++) {
    _box(sh, 7 + i, _kRowCf, 7 + i, _kRowCf, _hm(p.bf[i]), bold: true);
  }
  for (var j = 0; j < nx; j++) {
    _box(sh, 20 + j, _kRowCf, 20 + j, _kRowCf, _hm(p.bf[13 + j]), bold: true);
  }
  sh.setRowHeight(_kRowCf - 1, 22);

  // ---- rows 6-21: the sorties
  for (var k = 0; k < _kRowsPerPage; k++) {
    final r = _kFirstSortieRow + k;
    blankRow(r);
    if (k >= p.rows.length) {
      sh.setRowHeight(r - 1, 21);
      continue;
    }
    final s = p.rows[k];
    final ac = fleet[s.aircraftId];
    final Set<String>? show = sim ? <String>{...(ac?.simCols ?? kSimDefault)} : null;
    bool on(String f) => show == null || show.contains(f);
    final type = sim && (ac?.simType.isNotEmpty ?? false) ? ac!.simType : s.aircraftName;
    final no = on('tail') ? s.aircraftNumber : '';
    final first = on('first') ? s.firstPilot : '';
    final second = on('second') ? s.secondPilot : '';
    final ex = exerciseText(s, show: show);
    final v = _cols13(s, xb);
    final rc = on('route') ? v[10] : 0;
    final si = on('instr') ? v[11] : 0;
    final ai = on('instr') ? v[12] : 0;
    _box(sh, 0, r, 0, r, DateFormat('MMM').format(s.date));
    _box(sh, 1, r, 1, r, DateFormat('dd').format(s.date));
    _box(sh, 2, r, 2, r, type, size: 9);
    _box(sh, 3, r, 3, r, no, size: 9);
    _box(sh, 4, r, 4, r, first, h: xl.HorizontalAlign.Left);
    _box(sh, 5, r, 5, r, second, h: xl.HorizontalAlign.Left);
    _box(sh, 6, r, 6, r, ex, size: 9, h: xl.HorizontalAlign.Left);
    for (var i = 0; i < 10; i++) {
      _box(sh, 7 + i, r, 7 + i, r, _hmBlank(v[i]));
    }
    _box(sh, 17, r, 17, r, _hmBlank(rc));
    _box(sh, 18, r, 18, r, _hmBlank(si));
    _box(sh, 19, r, 19, r, _hmBlank(ai));
    for (var j = 0; j < nx; j++) {
      _box(sh, 20 + j, r, 20 + j, r, _hmBlank(v[13 + j]));
    }
    _heights(sh, r, [MapEntry(2, type), MapEntry(3, no), MapEntry(4, first), MapEntry(5, second), MapEntry(6, ex)]);
  }

  // ---- rows 22-23: the active aircraft
  final an = active?.name ?? '';
  blankRow(_kRowActMonth);
  blankRow(_kRowActProg);
  _box(sh, 0, _kRowActMonth, 5, _kRowActMonth, an.isEmpty ? 'Active aircraft: not selected (Aircraft screen)' : 'Active aircraft $an - hours this month', bold: true, size: 9, h: xl.HorizontalAlign.Right);
  _box(sh, 0, _kRowActProg, 5, _kRowActProg, an.isEmpty ? 'Active aircraft: not selected (Aircraft screen)' : 'Active aircraft $an - progressive hours', bold: true, size: 9, h: xl.HorizontalAlign.Right);
  _box(sh, 6, _kRowActMonth, 6, _kRowActMonth, an.isEmpty ? '' : '$an  (this month)', size: 9, h: xl.HorizontalAlign.Left);
  _box(sh, 6, _kRowActProg, 6, _kRowActProg, an.isEmpty ? '' : '$an  (progressive)', size: 9, h: xl.HorizontalAlign.Left);
  for (var i = 0; i < 13; i++) {
    _box(sh, 7 + i, _kRowActMonth, 7 + i, _kRowActMonth, an.isEmpty ? '' : _hm(p.actMonth[i]), bold: true);
    _box(sh, 7 + i, _kRowActProg, 7 + i, _kRowActProg, an.isEmpty ? '' : _hm(p.actProg[i]), bold: true);
  }
  for (var j = 0; j < nx; j++) {
    _box(sh, 20 + j, _kRowActMonth, 20 + j, _kRowActMonth, an.isEmpty ? '' : _hm(p.actMonth[13 + j]), bold: true);
    _box(sh, 20 + j, _kRowActProg, 20 + j, _kRowActProg, an.isEmpty ? '' : _hm(p.actProg[13 + j]), bold: true);
  }
  sh.setRowHeight(_kRowActMonth - 1, 22);
  sh.setRowHeight(_kRowActProg - 1, 22);

  // ---- rows 24-26: page total, aggregate total, column numbers
  _box(sh, 0, _kRowPage, 6, _kRowPage, 'Page Total', bold: true, size: 11, h: xl.HorizontalAlign.Right);
  _box(sh, 0, _kRowAgg, 6, _kRowAgg, 'Aggregate Total', bold: true, size: 11, h: xl.HorizontalAlign.Right);
  for (var i = 0; i < 13; i++) {
    _box(sh, 7 + i, _kRowPage, 7 + i, _kRowPage, _hm(p.pageTot[i]), bold: true);
    _box(sh, 7 + i, _kRowAgg, 7 + i, _kRowAgg, _hm(p.agg[i]), bold: true);
    _box(sh, 7 + i, _kRowNums, 7 + i, _kRowNums, '(${i + 1})', size: 9, shade: true);
  }
  for (var j = 0; j < nx; j++) {
    _box(sh, 20 + j, _kRowPage, 20 + j, _kRowPage, _hm(p.pageTot[13 + j]), bold: true);
    _box(sh, 20 + j, _kRowAgg, 20 + j, _kRowAgg, _hm(p.agg[13 + j]), bold: true);
    _box(sh, 20 + j, _kRowNums, 20 + j, _kRowNums, '(${14 + j})', size: 9, shade: true);
  }
  sh.setRowHeight(_kRowPage - 1, 30);
  sh.setRowHeight(_kRowAgg - 1, 30);

  // ---- rows 28-29: grand totals of columns (1) to (10)
  int ten(List<int> a) => a.take(10).fold<int>(0, (x, y) => x + y);
  void grand(int r, String label, int m) {
    _box(sh, 0, r, 2, r, label, bold: true, h: xl.HorizontalAlign.Left);
    _box(sh, 3, r, 3, r, 'Hrs', size: 9);
    _box(sh, 4, r, 4, r, '${m ~/ 60}', bold: true);
    _box(sh, 5, r, 5, r, 'Mins', size: 9);
    _box(sh, 6, r, 6, r, (m % 60).toString().padLeft(2, '0'), bold: true);
    sh.setRowHeight(r - 1, 22);
  }

  grand(_kRowGrand, 'GRAND TOTAL Cols. (1) to (10)', ten(p.pageTot));
  grand(_kRowGrandCf, 'Total Carried Forward', ten(p.agg));
  if (nx > 0) {
    _box(sh, 0, 31, 10, 31, 'Columns (14) onwards are custom hours: separate currency hours, not included in columns (1)-(13) or in any total above.', size: 8, h: xl.HorizontalAlign.Left);
    sh.setRowHeight(30, 24);
  }
}

/// Builds the month-by-month logbook workbook and opens the share sheet.
/// Used by the flight logbook, the simulator logbook and the per-aircraft history.
/// [from] only limits which months are written - the brought-forward totals always include everything before it.
/// With [preview] the pages are shown inside the app first (nothing is saved); the preview has its own Share button.
Future<void> exportLogbookExcel(BuildContext context, {required bool sim, String? aircraftId, DateTime? from, DateTime? onlyMonth, bool preview = false}) async {
  final all = await Db.i.sorties(sim: sim, aircraftId: aircraftId, withDrafts: false);
  final fleetList = await Db.i.aircraft();
  final fleet = {for (final a in fleetList) a.id: a};
  final activeId = await Db.i.activeAircraftId();
  final active = activeId == null ? null : fleet[activeId];

  // custom hour columns: previous hours of the pilot are in the aggregate, those of one aircraft in its own logbook
  final xb = await ExtraBook.load();
  final nx = xb.cols.length;
  final width = 13 + nx;
  // the active-aircraft rows only mean something when the active aircraft is part of this export
  final activeIn = active != null && (aircraftId == null || aircraftId == active.id);

  // oldest first (the list is newest first and keeps the entry order of one day)
  final ordered = all.reversed.toList();
  final openings = ordered.where((s) => s.opening).toList();
  final flights = ordered.where((s) => !s.opening).toList();
  if (flights.isEmpty) {
    if (context.mounted) snack(context, 'Nothing to export yet');
    return;
  }

  var agg = List<int>.filled(width, 0);
  var actAgg = List<int>.filled(width, 0);
  for (final o in openings) {
    final c = _cols13(o, xb);
    agg = _add(agg, c);
    if (active != null && o.aircraftId == active.id) actAgg = _add(actAgg, c);
  }
  for (var j = 0; j < nx; j++) {
    final c = xb.cols[j];
    agg[13 + j] += xb.opening(c, sim: sim, aircraftId: aircraftId);
    if (activeIn) actAgg[13 + j] += xb.openFor(c, sim, active!.id);
  }

  // group by month, then cut into pages of 16 sorties
  final months = <String, List<Sortie>>{};
  for (final s in flights) {
    months.putIfAbsent(DateFormat('yyyy-MM').format(s.date), () => []).add(s);
  }
  final pages = <_Page>[];
  for (final e in months.entries) {
    final list = e.value;
    var monthAct = List<int>.filled(width, 0);
    for (var i = 0, part = 1; i < list.length; i += _kRowsPerPage, part++) {
      final chunk = list.sublist(i, math.min(i + _kRowsPerPage, list.length));
      final pg = _Page(chunk.first.date.year, chunk.first.date.month, part, chunk, width);
      pg.bf = List.of(agg);
      var tot = List<int>.filled(width, 0);
      for (final s in chunk) {
        final c = _cols13(s, xb);
        tot = _add(tot, c);
        if (active != null && s.aircraftId == active.id) {
          monthAct = _add(monthAct, c);
          actAgg = _add(actAgg, c);
        }
      }
      agg = _add(agg, tot);
      pg.pageTot = tot;
      pg.agg = List.of(agg);
      pg.actMonth = List.of(monthAct);
      pg.actProg = List.of(actAgg);
      pages.add(pg);
    }
  }
  final shown = onlyMonth != null
      ? pages.where((p) => p.year == onlyMonth.year && p.month == onlyMonth.month).toList()
      : from == null ? pages : pages.where((p) => !DateTime(p.year, p.month).isBefore(DateTime(from.year, from.month))).toList();
  if (shown.isEmpty) {
    if (context.mounted) snack(context, 'Nothing to export in this period');
    return;
  }

  Future<void> write() async {
    final x = xl.Excel.createExcel();
    final def = x.getDefaultSheet() ?? 'Sheet1';
    var first = true;
    for (final p in shown) {
      final base = DateFormat('MMM yyyy').format(DateTime(p.year, p.month));
      final name = p.part == 1 ? base : '$base p${p.part}';
      if (first) {
        x.rename(def, name);
        first = false;
      }
      _writePage(x[name], p, sim: sim, fleet: fleet, active: active, xb: xb);
    }
    final bytes = x.encode();
    if (bytes == null) {
      if (context.mounted) snack(context, 'Could not create the Excel file');
      return;
    }
    final label = sim ? 'simulator_logbook' : 'flying_logbook';
    final acPart = aircraftId == null ? '' : '_${(fleet[aircraftId]?.name ?? 'aircraft').replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}';
    final path = pth.join(fsTempDir(), 'e-logbook_$label${acPart}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx');
    await fsWrite(path, bytes);
    await shareFilesSafe([XFile(path)], text: sim ? 'Simulator logbook' : 'Flying logbook');
  }

  if (preview) {
    if (!context.mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => _LogbookPreview(pages: shown, sim: sim, fleet: fleet, active: active, xb: xb, aircraftName: aircraftId == null ? null : fleet[aircraftId]?.name, onShare: write)));
    return;
  }
  await write();
}

/// "Generate monthly summary": pick a month that has sorties and get that month's logbook page(s).
Future<void> generateMonthlySummary(BuildContext context, {required bool sim, String? aircraftId, bool? preview}) async {
  final all = await Db.i.sorties(sim: sim, aircraftId: aircraftId, withOpening: false, withDrafts: false);
  if (!context.mounted) return;
  final months = <String, DateTime>{};
  for (final s in all) {
    months.putIfAbsent(DateFormat('MMMM yyyy').format(s.date), () => DateTime(s.date.year, s.date.month));
  }
  if (months.isEmpty) {
    snack(context, 'Nothing to summarise yet');
    return;
  }
  final pick = await pickFromList(context, 'Choose the month', months.keys.toList());
  if (pick == null || !context.mounted) return;
  var pv = preview;
  pv ??= await showModalBottomSheet<bool>(
    context: context,
    builder: (d) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.visibility_outlined), title: const Text('Preview in the app'), subtitle: const Text('Nothing is saved or downloaded'), onTap: () => Navigator.pop(d, true)),
        ListTile(leading: const Icon(Icons.ios_share), title: const Text('Download / share Excel file'), onTap: () => Navigator.pop(d, false)),
      ]),
    ),
  );
  if (pv == null || !context.mounted) return;
  await exportLogbookExcel(context, sim: sim, aircraftId: aircraftId, onlyMonth: months[pick], preview: pv);
}

// ------------------------------------------------------------------ in-app preview

const List<String> _kHead = [
  'Month', 'Date', 'Type', 'No.', 'Pilot or 1st Pilot', '2nd Pilot, Pupil or Passenger', 'EXERCISE',
  'SE Day\nDual', 'SE Day\nPilot', 'SE Night\nDual', 'SE Night\nPilot',
  'ME Day\nDual', 'ME Day\n1st Pilot', 'ME Day\n2nd Pilot', 'ME Night\nDual', 'ME Night\n1st Pilot', 'ME Night\n2nd Pilot',
  'Route\nCaptain', 'Instr\nSimulated', 'Instr\nActual',
];

/// Row of one sortie as text, in the order of the sheet columns (the first 7 are the text columns).
List<String> _previewCells(Sortie s, {required bool sim, required Map<String, Aircraft> fleet, required ExtraBook xb}) {
  final ac = fleet[s.aircraftId];
  final Set<String>? show = sim ? <String>{...(ac?.simCols ?? kSimDefault)} : null;
  bool on(String f) => show == null || show.contains(f);
  final v = _cols13(s, xb);
  final type = sim && (ac?.simType.isNotEmpty ?? false) ? ac!.simType : s.aircraftName;
  return [
    DateFormat('MMM').format(s.date),
    DateFormat('dd').format(s.date),
    type,
    on('tail') ? s.aircraftNumber : '',
    on('first') ? s.firstPilot : '',
    on('second') ? s.secondPilot : '',
    exerciseText(s, show: show),
    for (var i = 0; i < 10; i++) _hmBlank(v[i]),
    _hmBlank(on('route') ? v[10] : 0),
    _hmBlank(on('instr') ? v[11] : 0),
    _hmBlank(on('instr') ? v[12] : 0),
    for (var j = 13; j < v.length; j++) _hmBlank(v[j]),
  ];
}

class _LogbookPreview extends StatefulWidget {
  final List<_Page> pages;
  final bool sim;
  final Map<String, Aircraft> fleet;
  final Aircraft? active;
  final ExtraBook xb;
  final String? aircraftName;
  final Future<void> Function() onShare;
  const _LogbookPreview({required this.pages, required this.sim, required this.fleet, required this.active, required this.xb, required this.aircraftName, required this.onShare});
  @override
  State<_LogbookPreview> createState() => _LogbookPreviewState();
}

class _LogbookPreviewState extends State<_LogbookPreview> {
  late int idx = widget.pages.length - 1;

  String _name(_Page p) {
    final base = DateFormat('MMM yyyy').format(DateTime(p.year, p.month));
    return p.part == 1 ? base : '$base p${p.part}';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pages[idx];
    final nx = widget.xb.cols.length;
    final n = 20 + nx;
    final cs = Theme.of(context).colorScheme;
    final line = cs.outline.withValues(alpha: .55);
    double w(int i) => (i < _kWidths.length ? _kWidths[i] : _kExtraWidth) * 6.8;
    final labelW = [for (var i = 0; i < 7; i++) w(i)].fold<double>(0, (a, b) => a + b);

    Widget cell(double width, String t, {bool bold = false, bool shade = false, TextAlign align = TextAlign.center, double size = 11}) => Container(
          width: width,
          alignment: align == TextAlign.left ? Alignment.centerLeft : (align == TextAlign.right ? Alignment.centerRight : Alignment.center),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          decoration: BoxDecoration(border: Border.all(color: line, width: .6), color: shade ? cs.primary.withValues(alpha: .12) : null),
          child: Text(t, textAlign: align, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
        );

    Widget row(List<String> c, {bool bold = false, bool shade = false}) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < n; i++) cell(w(i), i < c.length ? c[i] : '', bold: bold, shade: shade, align: i >= 4 && i <= 6 ? TextAlign.left : TextAlign.center, size: i == 6 ? 10 : 11),
          ]),
        );

    // a row whose first seven columns are one label, then the 13 + custom hour columns
    Widget labelRow(String label, List<int> v, {bool bold = true, bool shade = false, bool blank = false}) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            cell(labelW, label, bold: true, shade: shade, align: TextAlign.right),
            for (var i = 0; i < 13 + nx; i++) cell(w(7 + i), blank ? '' : _hm(v[i]), bold: bold, shade: shade),
          ]),
        );

    final head = [..._kHead, for (final c in widget.xb.cols) c.name];
    final nums = [for (var i = 0; i < 7; i++) '', for (var i = 0; i < 13 + nx; i++) '(${i + 1})'];
    final an = widget.active?.name ?? '';
    int ten(List<int> a) => a.take(10).fold<int>(0, (x, y) => x + y);
    String hmins(int m) => '${m ~/ 60} Hrs ${(m % 60).toString().padLeft(2, '0')} Mins';

    return HudPage(
      appBar: AppBar(title: const Text('PREVIEW'), actions: [
        IconButton(tooltip: 'Download / share Excel file', icon: const Icon(Icons.ios_share), onPressed: () => widget.onShare()),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: idx,
                isExpanded: true,
                decoration: dec(widget.sim ? 'Simulator logbook page' : 'Logbook page'),
                items: [for (var i = 0; i < widget.pages.length; i++) DropdownMenuItem(value: i, child: Text(_name(widget.pages[i])))],
                onChanged: (v) => setState(() => idx = v ?? idx),
              ),
            ),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Align(alignment: Alignment.centerLeft, child: Text('Pinch to zoom, drag to move. Preview only: nothing is saved.', style: TextStyle(fontSize: 11.5))),
        ),
        Expanded(
          child: ClipRect(
            child: InteractiveViewer(
              constrained: false,
              minScale: .3,
              maxScale: 3,
              boundaryMargin: const EdgeInsets.all(40),
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 80),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('${widget.sim ? 'SIMULATOR' : 'AIRCRAFT'}   ${_name(p)}${widget.aircraftName == null ? '' : '   -   ${widget.aircraftName}'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  row(head, bold: true, shade: true),
                  row(nums, shade: true),
                  labelRow('Total brought forward', p.bf),
                  for (final s in p.rows) row(_previewCells(s, sim: widget.sim, fleet: widget.fleet, xb: widget.xb)),
                  labelRow(an.isEmpty ? 'Active aircraft: not selected' : 'Active aircraft $an - hours this month', p.actMonth, blank: an.isEmpty),
                  labelRow(an.isEmpty ? 'Active aircraft: not selected' : 'Active aircraft $an - progressive hours', p.actProg, blank: an.isEmpty),
                  labelRow('Page Total', p.pageTot, shade: true),
                  labelRow('Aggregate Total', p.agg, shade: true),
                  const SizedBox(height: 8),
                  Text('GRAND TOTAL Cols. (1) to (10):  ${hmins(ten(p.pageTot))}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('Total Carried Forward:  ${hmins(ten(p.agg))}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (nx > 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('Columns (14) onwards are custom hours: separate currency hours, not included in columns (1)-(13) or in any total.', style: TextStyle(fontSize: 11)),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
