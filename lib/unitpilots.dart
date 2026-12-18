import 'dart:async';
import 'dart:convert';
import 'package:archive/archive.dart' show GZipEncoder, GZipDecoder;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'auth.dart';
import 'db.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'platform/fsx.dart';

const _lvOut = {'none': 'n', 'eligible': 'e', 'copilot': 'p', 'captain': 'c'};
const _lvIn = {'n': 'none', 'e': 'eligible', 'p': 'copilot', 'c': 'captain'};

/// Everything a unit commander needs about this pilot, packed small enough for a QR code.
Future<String> buildPayload() async {
  final pr = await Db.i.profile();
  final cur = await Db.i.currencies();
  final credits = await Db.i.allCredits();
  final lv = await Db.i.clearances();
  final exp = (String key) {
    final s = pr[key] as String?;
    final d = s == null || s.isEmpty ? null : DateTime.tryParse(s);
    return d == null ? '' : ymd(DateTime(d.year + 1, d.month, d.day));
  };
  final map = {
    'v': 1,
    'p': Db.i.uid ?? '',
    'n': (pr['name'] as String?) ?? '',
    'r': (pr['rank'] as String?) ?? '',
    'c': (pr['cat_ir'] as String?) ?? '',
    't': DateTime.now().millisecondsSinceEpoch,
    'm': exp('med_date'),
    'a': exp('aeb_exam_date'),
    'k': [
      for (final c in cur.where((x) => !hiddenLevel(lv[x.id])))
        [
          c.name,
          _lvOut[lv[c.id] ?? 'none'],
          () {
            final e = evalCurrency(c, credits[c.id] ?? []).expires;
            return e == null ? '' : ymd(e);
          }(),
          c.remindDays,
        ]
    ],
  };
  return base64.encode(GZipEncoder().encode(utf8.encode(jsonEncode(map)))!);
}

Map<String, dynamic>? decodePayload(String s) {
  try {
    final j = jsonDecode(utf8.decode(GZipDecoder().decodeBytes(base64.decode(s.trim())))) as Map<String, dynamic>;
    if (j['v'] != 1) return null;
    return j;
  } catch (_) {
    return null;
  }
}

Future<UnitPilot> storePayload(Map<String, dynamic> j) async {
  final u = UnitPilot((j['p'] as String?)?.isNotEmpty == true ? j['p'] as String : uuid.v4(), (j['n'] as String?) ?? '', (j['r'] as String?) ?? '', (j['c'] as String?) ?? '',
      DateTime.now().millisecondsSinceEpoch, jsonEncode(j));
  await Db.i.saveUnitPilot(u);
  return u;
}

/// Status of one shared clearance as of today.
String _status(String expiry, int remind) {
  if (expiry.isEmpty) return 'Expired';
  final d = DateTime.tryParse(expiry);
  if (d == null) return 'Expired';
  final now = DateTime.now();
  final left = d.difference(DateTime(now.year, now.month, now.day)).inDays;
  return left < 0 ? 'Expired' : (left <= remind ? 'Expiring Soon' : 'Active');
}

// ------------------------------------------------------------------- share my status

class ShareStatusScreen extends StatefulWidget {
  const ShareStatusScreen({super.key});
  @override
  State<ShareStatusScreen> createState() => _ShareStatusScreenState();
}

class _ShareStatusScreenState extends State<ShareStatusScreen> {
  String payload = '';
  List<String> frames = [];
  int idx = 0;
  Timer? timer;
  static const chunk = 600;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _build() async {
    final pl = await buildPayload();
    final id = pl.hashCode.toRadixString(16);
    final parts = <String>[];
    for (var i = 0; i < pl.length; i += chunk) {
      parts.add(pl.substring(i, i + chunk > pl.length ? pl.length : i + chunk));
    }
    final fr = [for (var i = 0; i < parts.length; i++) 'ELB1|$id|${i + 1}|${parts.length}|${parts[i]}'];
    if (!mounted) return;
    setState(() {
      payload = pl;
      frames = fr;
    });
    if (fr.length > 1) {
      timer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
        if (mounted) setState(() => idx = (idx + 1) % frames.length);
      });
    }
  }

  Future<void> _shareFile() async {
    final u = Session.user.value;
    final fp = p.join(fsTempDir(), 'status_${u?.username ?? 'pilot'}_${ymd(DateTime.now())}.elbstatus');
    await fsWrite(fp, utf8.encode(payload));
    await shareFilesSafe([XFile(fp)], text: 'E logbook clearance and currency status');
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('SHARE MY STATUS')),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
          Panel(
            child: Column(children: [
              const Text('Let another pilot scan this code from Settings > Unit pilots > Scan. It carries your name, rank, CAT IR and the status of every clearance and currency.',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 14),
              if (frames.isEmpty)
                const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
              else
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                  child: QrImageView(data: frames[idx], size: 290, backgroundColor: Colors.white, errorCorrectionLevel: QrErrorCorrectLevel.L),
                ),
              if (frames.length > 1) ...[
                const SizedBox(height: 10),
                Text('Code ${idx + 1} of ${frames.length} - it changes by itself. Keep the scanner on it until all ${frames.length} are read.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5)),
              ],
            ]),
          ),
          OutlinedButton.icon(onPressed: payload.isEmpty ? null : _shareFile, icon: const Icon(Icons.ios_share), label: const Text('Send as a file instead')),
        ]),
      );
}

// ------------------------------------------------------------------- scan

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final got = <int, String>{};
  final ctl = MobileScannerController(formats: const [BarcodeFormat.qrCode], useNewCameraSelector: true);
  String? id;
  int total = 0;
  bool done = false;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  /// Scan code(s) from photos or screenshots in the gallery (works even if the live camera does not).
  Future<void> _fromPhotos() async {
    if (kIsWeb) {
      snack(context, 'Scanning from a picture is not available in the web app. Use the camera, or save the status file instead.');
      return;
    }
    final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (r == null) return;
    var found = false;
    for (final f in r.files) {
      final path = f.path;
      if (path == null) continue;
      try {
        final cap = await ctl.analyzeImage(path);
        if (cap != null && cap.barcodes.isNotEmpty) {
          found = true;
          await _onDetect(cap);
        }
      } catch (_) {}
    }
    if (!found && mounted) snack(context, 'No code found in the picture(s). Use a clear, full picture of the code.');
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    if (done) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null || !raw.startsWith('ELB1|')) continue;
      final parts = raw.split('|');
      if (parts.length < 5) continue;
      if (id != parts[1]) {
        id = parts[1];
        got.clear();
      }
      total = int.tryParse(parts[3]) ?? 1;
      got[int.tryParse(parts[2]) ?? 1] = parts.sublist(4).join('|');
      if (mounted) setState(() {});
      if (got.length >= total) {
        done = true;
        final data = [for (var i = 1; i <= total; i++) got[i] ?? ''].join();
        final j = decodePayload(data);
        if (j == null) {
          done = false;
          got.clear();
          if (mounted) snack(context, 'That code could not be read');
          return;
        }
        final u = await storePayload(j);
        if (mounted) {
          snack(context, '${u.name.isEmpty ? 'Pilot' : u.name} added to Unit pilots');
          Navigator.pop(context, true);
        }
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: const Text('SCAN PILOT STATUS')),
        body: Column(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: MobileScanner(controller: ctl, onDetect: _onDetect),
            ),
          ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: ctl,
            builder: (c, s, _) {
              final e = s.error;
              if (e == null) return const SizedBox.shrink();
              final msg = e.errorDetails?.message;
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(children: [
                  Text('Camera problem: ${e.errorCode.name}${msg == null ? '' : ' - $msg'}', textAlign: TextAlign.center, style: const TextStyle(color: C.red, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(onPressed: () => ctl.start(), icon: const Icon(Icons.refresh), label: const Text('Try again')),
                  const Text('Live camera is not working on this device. Use "Scan from photo" below: take a picture of the other pilot\'s code with the normal camera app, then choose it.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5)),
                ]),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(onPressed: _fromPhotos, icon: const Icon(Icons.photo_library_outlined), label: const Text('Scan from photo(s)')),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(total > 1 ? 'Scanned ${got.length} of $total codes - keep steady' : 'Point the camera at the other pilot\'s code', textAlign: TextAlign.center),
          ),
        ]),
      );
}

// ------------------------------------------------------------------- unit pilots list

class UnitPilotsScreen extends StatefulWidget {
  const UnitPilotsScreen({super.key});
  @override
  State<UnitPilotsScreen> createState() => _UnitPilotsScreenState();
}

class _UnitPilotsScreenState extends State<UnitPilotsScreen> {
  List<UnitPilot> pilots = [];
  bool byClearance = false;
  String sel = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Db.i.unitPilots();
    if (mounted) setState(() => pilots = l);
  }

  Map<String, dynamic> _j(UnitPilot u) {
    try {
      return jsonDecode(u.data) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  List<List<dynamic>> _items(UnitPilot u) => [for (final e in (_j(u)['k'] as List? ?? [])) List<dynamic>.from(e as List)];

  Future<void> _scan() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const ScanScreen()));
    _load();
  }

  Future<void> _importFile() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: kIsWeb);
    final pf = r?.files.single;
    if (pf == null) return;
    final raw = pf.bytes ?? (pf.path == null ? null : await fsRead(pf.path!));
    if (raw == null) return;
    final j = decodePayload(utf8.decode(raw, allowMalformed: true));
    if (!mounted) return;
    if (j == null) return snack(context, 'That file is not an E logbook status file');
    final u = await storePayload(j);
    if (mounted) snack(context, '${u.name} added');
    _load();
  }

  Widget _counts(UnitPilot u) {
    var a = 0, w = 0, x = 0;
    for (final i in _items(u)) {
      if (i[1] == 'n') continue;
      final s = _status(i[2] as String, (i[3] as num).toInt());
      if (s == 'Active') {
        a++;
      } else if (s == 'Expiring Soon') {
        w++;
      } else {
        x++;
      }
    }
    return Wrap(spacing: 8, children: [
      Text('$a current', style: const TextStyle(color: C.green, fontSize: 12.5)),
      Text('$w expiring', style: const TextStyle(color: C.amber, fontSize: 12.5)),
      Text('$x expired', style: const TextStyle(color: C.red, fontSize: 12.5)),
    ]);
  }

  void _detail(UnitPilot u) {
    final items = _items(u);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (d) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(u.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
          Text('${u.rank}${u.catIr.isEmpty ? '' : '   |   CAT IR ${u.catIr}'}'),
          Text('Status as scanned on ${dmy(DateTime.fromMillisecondsSinceEpoch(u.scanned))}', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          for (final k in const {'m': 'Annual medical', 'a': 'AEB exam'}.entries)
            if (((_j(u)[k.key] as String?) ?? '').isNotEmpty)
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(k.value), trailing: StatusChip(_status(_j(u)[k.key] as String, 30)), subtitle: Text('Valid until ${_j(u)[k.key]}')),
          const Divider(),
          for (final i in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(i[0] as String),
              subtitle: Text('${kLevels[_lvIn[i[1]] ?? 'none']}${(i[2] as String).isEmpty ? '' : '  -  until ${i[2]}'}'),
              trailing: i[1] == 'n' ? const Text('-') : StatusChip(_status(i[2] as String, (i[3] as num).toInt())),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = <String>{for (final u in pilots) for (final i in _items(u)) i[0] as String}.toList()..sort();
    if (sel.isEmpty && names.isNotEmpty) sel = names.first;
    return HudPage(
      appBar: AppBar(title: const Text('UNIT PILOTS'), actions: [IconButton(icon: const Icon(Icons.file_open_outlined), onPressed: _importFile)]),
      fab: FloatingActionButton.extended(onPressed: _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan pilot')),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 90), children: [
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('Pilots')), ButtonSegment(value: true, label: Text('By clearance'))],
          selected: {byClearance},
          onSelectionChanged: (s) => setState(() => byClearance = s.first),
        ),
        const SizedBox(height: 12),
        if (pilots.isEmpty) const Panel(child: Text('No pilots yet. Ask a pilot to open Settings > Share my status, then tap Scan pilot.')),
        if (!byClearance)
          for (final u in pilots)
            Panel(
              onTap: () => _detail(u),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(u.name.isEmpty ? '(no name)' : u.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text('${u.rank}${u.catIr.isEmpty ? '' : '   |   CAT IR ${u.catIr}'}', style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 4),
                    _counts(u),
                    Text('Scanned ${dmy(DateTime.fromMillisecondsSinceEpoch(u.scanned))}', style: const TextStyle(fontSize: 11)),
                  ]),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirmDelete(context, 'pilot ${u.name}')) {
                      await Db.i.deleteUnitPilot(u.pid);
                      _load();
                    }
                  },
                ),
              ]),
            )
        else if (names.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            value: sel,
            isExpanded: true,
            decoration: dec('Clearance'),
            items: [for (final n in names) DropdownMenuItem(value: n, child: Text(n))],
            onChanged: (v) => setState(() => sel = v ?? sel),
          ),
          const SizedBox(height: 10),
          for (final u in pilots)
            Builder(builder: (_) {
              final hit = _items(u).where((i) => i[0] == sel).toList();
              final i = hit.isEmpty ? null : hit.first;
              final st = i == null || i[1] == 'n' ? 'Not set' : _status(i[2] as String, (i[3] as num).toInt());
              return Panel(
                accent: StatusChip.colorOf(st),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(i == null ? 'Not held' : '${kLevels[_lvIn[i[1]] ?? 'none']}${(i[2] as String).isEmpty ? '' : '  -  until ${i[2]}'}', style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                  StatusChip(st),
                ]),
              );
            }),
        ],
      ]),
    );
  }
}
