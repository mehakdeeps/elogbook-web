import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'auth.dart';
import 'backup.dart';
import 'db.dart';
import 'logo.dart';
import 'theme.dart';
import 'util.dart';
import 'widgets.dart';
import 'theme.dart';

/// Product ID of the one-time purchase. Create a "managed product" (one-time product)
/// with exactly this ID in Play Console > Monetize > Products > In-app products.
const kUnlockProductId = 'elogbook_unlock';

/// Store name and account name shown in messages (App Store / Apple ID on iPhone and iPad).
String get kStoreName => kIsWeb ? 'the web app' : (defaultTargetPlatform == TargetPlatform.iOS ? 'App Store' : 'Google Play');
String get kStoreAccount => kIsWeb ? 'device' : (defaultTargetPlatform == TargetPlatform.iOS ? 'Apple ID' : 'Google account');

// ---- Web app only: payment link + unlock code (set with --dart-define when building) ----
/// Razorpay / Stripe / UPI payment link opened by the Pay button.
const kPayUrl = String.fromEnvironment('PAY_URL');
/// Price text shown on the unlock screen, e.g. "Rs 499 one time".
const kPriceText = String.fromEnvironment('PRICE_TEXT');
/// How the pilot reaches you after paying, e.g. "WhatsApp +91 98xxxxxx or you@mail.com".
const kContactText = String.fromEnvironment('CONTACT_TEXT');
/// Secret used to make unlock codes. Same value as in tools/make_unlock_code.py.
const kUnlockSecret = String.fromEnvironment('UNLOCK_SECRET');

const _b32 = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Unlock code for one device ID: "XXXXX-XXXXX". tools/make_unlock_code.py makes the same code.
String unlockCodeFor(String deviceId, String secret) {
  final id = deviceId.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final mac = Hmac(sha256, utf8.encode(secret)).convert(utf8.encode('elb1:$id')).bytes;
  final sb = StringBuffer();
  for (var i = 0; i < 10; i++) {
    sb.write(_b32[mac[i] % 32]);
  }
  final s = sb.toString();
  return '${s.substring(0, 5)}-${s.substring(5)}';
}

/// Length of the free trial.
const kTrialLength = Duration(days: 2);

enum AccessState { loading, trial, unlocked, expired }

/// Free trial (2 days) + one-time Google Play purchase.
///
/// Trial start and the last time the app saw the clock are stored on the phone. If the phone
/// clock is moved backwards the trial does not get longer. Purchases are confirmed by Google Play
/// and restored automatically on every start (also after a reinstall, same Google account).
class Access {
  Access._();
  static final Access i = Access._();

  final state = ValueNotifier<AccessState>(AccessState.loading);
  final message = ValueNotifier<String>('');
  final diagnostic = ValueNotifier<String>('Billing diagnostics have not run yet.');
  final busy = ValueNotifier<bool>(false);

  SharedPreferences? _p;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? product;
  bool storeAvailable = false;
  bool _started = false;

  String get price => product?.price ?? '';

  String _deviceId = '';

  /// Device ID shown on the web unlock screen, e.g. "A1B2-C3D4-E5F6".
  String get deviceIdShown {
    final d = _deviceId;
    if (d.length != 12) return d;
    return '${d.substring(0, 4)}-${d.substring(4, 8)}-${d.substring(8)}';
  }

  Duration get remaining {
    final p = _p;
    if (p == null) return Duration.zero;
    final start = p.getInt('trial_start');
    if (start == null) return kTrialLength;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = p.getInt('trial_last') ?? now;
    final ref = now > last ? now : last;
    final left = kTrialLength - Duration(milliseconds: ref - start);
    return left.isNegative ? Duration.zero : left;
  }

  Future<void> _loadProduct({
    required String trigger,
    required bool restoreAfterQuery,
  }) async {
    final out = <String>[
      'Trigger: $trigger',
      'Product ID queried: $kUnlockProductId',
    ];

    try {
      storeAvailable = await InAppPurchase.instance.isAvailable();
      out.add('$kStoreName available: $storeAvailable');

      if (!storeAvailable) {
        out.add('Product query skipped because $kStoreName is unavailable.');
        diagnostic.value = out.join('\n');
        return;
      }

      final r = await InAppPurchase.instance.queryProductDetails({kUnlockProductId});

      out.add('Products returned: ${r.productDetails.length}');
      out.add('Not found IDs: ${r.notFoundIDs.isEmpty ? "None" : r.notFoundIDs.join(", ")}');

      final error = r.error;
      if (error != null) {
        out.add('Billing error source: ${error.source}');
        out.add('Billing error code: ${error.code}');
        out.add('Billing error message: ${error.message}');
        out.add('Billing error details: ${error.details}');
      } else {
        out.add('Billing query error: None');
      }

      if (r.productDetails.isNotEmpty) {
        product = r.productDetails.first;
        out.add('Product found: ${product!.id}');
        out.add('Localized price: ${product!.price}');
        out.add('Currency code: ${product!.currencyCode}');
      } else {
        out.add('Product found: No');
      }

      diagnostic.value = out.join('\n');

      if (restoreAfterQuery) {
        await InAppPurchase.instance.restorePurchases();
      }
    } catch (e, st) {
      storeAvailable = false;
      out.add('Exception type: ${e.runtimeType}');
      out.add('Exception message: $e');
      out.add('Stack trace: ${st.toString().split("\n").take(4).join("\n")}');
      diagnostic.value = out.join('\n');
    }
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final p = _p = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (p.getInt('trial_start') == null) await p.setInt('trial_start', now);
    if (kIsWeb) {
      // Web app: no store. A random device ID is kept in the browser; an unlock code is made for it.
      var id = p.getString('device_id');
      if (id == null || id.length != 12) {
        id = uuid.v4().replaceAll('-', '').substring(0, 12).toUpperCase();
        await p.setString('device_id', id);
      }
      _deviceId = id;
      storeAvailable = false;
      diagnostic.value = 'Web app: unlock with a code.';
      _tick();
      return;
    }
    _tick();
    _sub = InAppPurchase.instance.purchaseStream.listen(_onPurchases, onError: (_) => message.value = 'Could not reach $kStoreName.');
    await _loadProduct(trigger: 'App startup', restoreAfterQuery: true);
    _tick();
  }

  /// Re-evaluates the state (call when the app resumes and once a minute).
  void _tick() {
    final p = _p;
    if (p == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = p.getInt('trial_last') ?? 0;
    if (now > last) p.setInt('trial_last', now);
    if (p.getBool('unlocked') ?? false) {
      state.value = AccessState.unlocked;
    } else {
      state.value = remaining > Duration.zero ? AccessState.trial : AccessState.expired;
    }
  }

  void refresh() => _tick();

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final d in list) {
      if (d.productID != kUnlockProductId) continue;
      switch (d.status) {
        case PurchaseStatus.pending:
          busy.value = true;
          message.value = 'Payment pending...';
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _p?.setBool('unlocked', true);
          busy.value = false;
          message.value = 'Unlocked. Thank you!';
          _tick();
          break;
        case PurchaseStatus.error:
          busy.value = false;
          message.value = 'Purchase failed${d.error == null ? '' : ': ${d.error!.message}'}';
          break;
        case PurchaseStatus.canceled:
          busy.value = false;
          message.value = 'Purchase cancelled.';
          break;
      }
      if (d.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(d);
        } catch (_) {}
      }
    }
  }

  /// Web app: opens the payment link.
  Future<void> openPayment() async {
    if (kPayUrl.isEmpty) return;
    try {
      await launchUrl(Uri.parse(kPayUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      message.value = 'Could not open the payment page.';
    }
  }

  /// Web app: checks an unlock code against this device's ID.
  Future<void> redeem(String input) async {
    if (kUnlockSecret.isEmpty) {
      message.value = 'Unlock is not set up in this build.';
      return;
    }
    final code = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final want = unlockCodeFor(_deviceId, kUnlockSecret).replaceAll('-', '');
    if (code.isNotEmpty && code == want) {
      await _p?.setBool('unlocked', true);
      message.value = 'Unlocked. Thank you!';
      _tick();
    } else {
      message.value = 'That code is not correct for this device. Check the Device ID you sent.';
    }
  }

  Future<void> buy() async {
    final pd = product;
    if (!storeAvailable || pd == null) {
      message.value = '$kStoreName is not available right now. Check your internet and try again.';
      return;
    }
    busy.value = true;
    try {
      final ok = await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: pd));
      if (!ok) busy.value = false;
    } catch (_) {
      busy.value = false;
      message.value = 'Could not start the purchase.';
    }
  }

  Future<void> restore() async {
    busy.value = true;
    message.value = 'Checking $kStoreName...';
    try {
      await InAppPurchase.instance.restorePurchases();
      await Future<void>.delayed(const Duration(seconds: 3));
      if (state.value != AccessState.unlocked) message.value = 'No earlier purchase found for this $kStoreAccount.';
    } catch (_) {
      message.value = 'Could not reach $kStoreName.';
    }
    busy.value = false;
  }

  /// Retry loading the price (after the phone was offline).
  Future<void> reloadProduct() async {
    await _loadProduct(trigger: 'Manual retry', restoreAfterQuery: false);
    message.value = product == null ? 'Price still not available. See Billing diagnostics below.' : 'Price loaded.';
  }
}

String _left(Duration d) {
  if (d.inHours >= 1) return '${d.inHours} h ${d.inMinutes % 60} min';
  return '${d.inMinutes.clamp(1, 59)} min';
}

/// Shows the app while the trial runs or after purchase; otherwise the paywall.
class AccessGate extends StatefulWidget {
  final Widget child;
  const AccessGate({super.key, required this.child});
  @override
  State<AccessGate> createState() => _AccessGateState();
}

class _AccessGateState extends State<AccessGate> with WidgetsBindingObserver {
  Timer? _t;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Access.i.start();
    _t = Timer.periodic(const Duration(minutes: 1), (_) => Access.i.refresh());
  }

  @override
  void dispose() {
    _t?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) Access.i.refresh();
  }

  void _trialNotice() {
    if (_shown || !mounted) return;
    _shown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('FREE TRIAL'),
          content: Text('You can use e-logbook free for ${_left(Access.i.remaining)} more. After that a one-time purchase unlocks it for good. Your data stays on your phone either way.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Continue trial')),
            FilledButton(
              onPressed: () {
                Navigator.pop(d);
                Navigator.push(context, MaterialPageRoute(builder: (_) => const UnlockScreen()));
              },
              child: const Text('Unlock now'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AccessState>(
        valueListenable: Access.i.state,
        builder: (_, s, __) {
          switch (s) {
            case AccessState.loading:
              return const HudPage(body: SafeArea(child: Center(child: CircularProgressIndicator())));
            case AccessState.trial:
              _trialNotice();
              return widget.child;
            case AccessState.unlocked:
              return widget.child;
            case AccessState.expired:
              return const UnlockScreen(locked: true);
          }
        },
      );
}

/// Purchase screen. [locked] is true when the trial has ended (no way past it except to buy).
class UnlockScreen extends StatelessWidget {
  final bool locked;
  const UnlockScreen({super.key, this.locked = false});

  Future<void> _backup(BuildContext context) async {
    try {
      final u = Session.user.value;
      final f = await createBackupFile('elogbook_${u?.username ?? 'pilot'}_${ymd(DateTime.now())}');
      await shareFilesSafe([XFile(f)], text: 'e-logbook backup');
    } catch (_) {
      if (context.mounted) snack(context, 'Could not create the backup.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pr = Theme.of(context).colorScheme.primary;
    return PopScope(
      canPop: !locked,
      child: HudPage(
        body: SafeArea(
          child: ValueListenableBuilder<AccessState>(
            valueListenable: Access.i.state,
            builder: (ctx, s, __) {
              if (s == AccessState.unlocked && !locked) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ctx.mounted && Navigator.canPop(ctx)) Navigator.pop(ctx);
                });
              }
              return ValueListenableBuilder<bool>(
                valueListenable: Access.i.busy,
                builder: (_, busy, __) => ValueListenableBuilder<String>(
                  valueListenable: Access.i.message,
                  builder: (_, msg, __) => ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 12), children: [
                    if (!locked) Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back))),
                    const SizedBox(height: 8),
                    const Center(child: AppLogo(height: 110)),
                    const SizedBox(height: 14),
                    Center(child: Text(locked ? 'TRIAL ENDED' : 'UNLOCK E-LOGBOOK', style: TextStyle(fontSize: 20, letterSpacing: 5, color: pr))),
                    const SizedBox(height: 14),
                    Text(
                      locked
                          ? 'Your 2-day free trial is over. Make a one-time purchase to keep using e-logbook. All your logbook data is safe on your phone.'
                          : 'One-time purchase. No subscription. Full access on this $kStoreAccount, forever.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 22),
                    if (kIsWeb) const _WebUnlockPanel() else ...[
                    FilledButton(
                      onPressed: busy ? null : Access.i.buy,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(busy ? 'PLEASE WAIT...' : (Access.i.price.isEmpty ? 'UNLOCK' : 'UNLOCK  -  ${Access.i.price}')),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(onPressed: busy ? null : Access.i.restore, icon: const Icon(Icons.restore), label: const Text('Restore purchase')),
                    if (Access.i.product == null)
                      TextButton(onPressed: Access.i.reloadProduct, child: const Text('Price not loaded - tap to retry')),
                    if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(msg, textAlign: TextAlign.center, style: TextStyle(color: pr))),
                    ValueListenableBuilder<String>(
                      valueListenable: Access.i.diagnostic,
                      builder: (_, details, __) => ExpansionTile(
                        title: const Text('Billing diagnostics'),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        children: [
                          SelectableText(details, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    ],
                    if (locked) ...[
                      const SizedBox(height: 26),
                      const Divider(),
                      const SizedBox(height: 8),
                      const Text('Your data belongs to you. You can save a backup copy at any time, even before you buy.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 8),
                      TextButton.icon(onPressed: () => _backup(context), icon: const Icon(Icons.backup_outlined), label: const Text('Save a backup copy')),
                    ],
                    const SizedBox(height: 16),
                    const CreditFooter(),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Web app unlock panel: pay with the link, send the Device ID, type the code you get back.
class _WebUnlockPanel extends StatefulWidget {
  const _WebUnlockPanel();
  @override
  State<_WebUnlockPanel> createState() => _WebUnlockPanelState();
}

class _WebUnlockPanelState extends State<_WebUnlockPanel> {
  final ctl = TextEditingController();

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pr = Theme.of(context).colorScheme.primary;
    final id = Access.i.deviceIdShown;
    return ValueListenableBuilder<String>(
      valueListenable: Access.i.message,
      builder: (_, msg, __) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (kPriceText.isNotEmpty) Center(child: Text(kPriceText, style: TextStyle(fontSize: 18, color: pr))),
        const SizedBox(height: 10),
        if (kPayUrl.isNotEmpty)
          FilledButton.icon(
            onPressed: Access.i.openPayment,
            icon: const Icon(Icons.lock_open),
            label: const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('PAY TO UNLOCK')),
          ),
        const SizedBox(height: 16),
        const Text('After paying, send your Device ID below. You will get an unlock code for this device.', textAlign: TextAlign.center),
        if (kContactText.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(kContactText, textAlign: TextAlign.center, style: TextStyle(color: pr))),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('Device ID:  '),
          SelectableText(id, style: const TextStyle(fontSize: 18, letterSpacing: 2, fontWeight: FontWeight.bold)),
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy, size: 20),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: id));
              if (context.mounted) snack(context, 'Device ID copied');
            },
          ),
        ]),
        const SizedBox(height: 14),
        TextField(
          controller: ctl,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          decoration: dec('Unlock code', hint: 'XXXXX-XXXXX'),
          onSubmitted: Access.i.redeem,
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () => Access.i.redeem(ctl.text),
          child: const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('UNLOCK')),
        ),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(msg, textAlign: TextAlign.center, style: TextStyle(color: pr))),
      ]),
    );
  }
}
