import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup.dart';
import 'db.dart';
import 'logo.dart';
import 'theme.dart';
import 'widgets.dart';
import 'platform/fsx.dart';

/// One pilot account on this phone. Each account has its own database file.
class UserAcct {
  final String id, username, salt, hash;
  String name;
  UserAcct(this.id, this.username, this.name, this.salt, this.hash);
  Map<String, Object?> toJson() => {'id': id, 'u': username, 'n': name, 's': salt, 'h': hash};
  factory UserAcct.fromJson(Map<String, dynamic> j) => UserAcct(j['id'] as String, j['u'] as String, (j['n'] as String?) ?? '', j['s'] as String, j['h'] as String);
}

String _hash(String salt, String pw) => sha256.convert(utf8.encode('$salt:$pw')).toString();

class Session {
  static final ValueNotifier<UserAcct?> user = ValueNotifier<UserAcct?>(null);

  static Future<List<UserAcct>> users() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('users');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => UserAcct.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(List<UserAcct> l) async =>
      (await SharedPreferences.getInstance()).setString('users', jsonEncode(l.map((e) => e.toJson()).toList()));

  static bool check(UserAcct u, String pw) => _hash(u.salt, pw) == u.hash;

  /// Creates the account. Returns null when the username is already taken.
  static Future<UserAcct?> create(String username, String name, String pw) async {
    final l = await users();
    final un = username.trim().toLowerCase();
    if (l.any((e) => e.username == un)) return null;
    final salt = uuid.v4();
    final u = UserAcct(uuid.v4().replaceAll('-', '').substring(0, 12), un, name.trim(), salt, _hash(salt, pw));
    l.add(u);
    await _save(l);
    return u;
  }

  static Future<void> login(UserAcct u) async {
    await Db.i.openUser(u.id);
    await (await SharedPreferences.getInstance()).setString('last_user', u.id);
    user.value = u;
  }

  static Future<void> logout() async {
    await Db.i.closeUser();
    await (await SharedPreferences.getInstance()).remove('last_user');
    user.value = null;
  }

  static Future<void> changePassword(UserAcct u, String pw) async {
    final l = await users();
    final salt = uuid.v4();
    final i = l.indexWhere((e) => e.id == u.id);
    if (i < 0) return;
    l[i] = UserAcct(u.id, u.username, u.name, salt, _hash(salt, pw));
    await _save(l);
    user.value = l[i];
  }

  /// Deletes the pilot account completely: login, logbook database and the photo files.
  /// (The free trial and the purchase are tied to the device / store account and are not touched.)
  static Future<void> remove(UserAcct u) async {
    // Read the photo paths while this pilot's database is still open.
    var photos = <String>[];
    if (user.value?.id == u.id) {
      try {
        photos = await Db.i.photoFiles();
      } catch (_) {}
    }
    await logout();
    final l = await users();
    l.removeWhere((e) => e.id == u.id);
    await _save(l);
    await Db.i.deleteUserFile(u.id);
    for (final path in photos) {
      try {
        await fsDelete(path);
      } catch (_) {}
    }
    // Forget the "remember me" pointer if it pointed at this pilot.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('last_user') == u.id) await prefs.remove('last_user');
  }

  /// Signs in the previous pilot automatically when "Remember this device" is on.
  static Future<void> tryAuto() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('remember') ?? false)) return;
    final id = prefs.getString('last_user');
    if (id == null) return;
    for (final u in await users()) {
      if (u.id == id) {
        await login(u);
        return;
      }
    }
  }
}

/// Used before EVERY delete in the app: confirmation, then the pilot's password.
Future<bool> confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Delete?'),
      content: Text('Delete $what? This cannot be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: C.red), onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  return askPassword(context, 'Enter your password to delete');
}

/// Asks for the password of the signed-in pilot; true when correct.
Future<bool> askPassword(BuildContext context, String title) async {
  final u = Session.user.value;
  if (u == null) return false;
  final ctl = TextEditingController();
  String? err;
  final r = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctl,
          autofocus: true,
          obscureText: true,
          decoration: dec('Password').copyWith(errorText: err),
          onSubmitted: (_) {
            if (Session.check(u, ctl.text)) {
              Navigator.pop(d, true);
            } else {
              setS(() => err = 'Incorrect password');
            }
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (Session.check(u, ctl.text)) {
                Navigator.pop(d, true);
              } else {
                setS(() => err = 'Incorrect password');
              }
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

/// Shows the login screen when nobody is signed in, otherwise the app.
class AuthGate extends StatelessWidget {
  final Widget child;
  const AuthGate({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<UserAcct?>(
        valueListenable: Session.user,
        builder: (_, u, __) => u == null ? const LoginScreen() : KeyedSubtree(key: ValueKey(u.id), child: child),
      );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  List<UserAcct> users = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final u = await Session.users();
    if (mounted) setState(() => users = u);
  }

  Future<void> _tap(UserAcct u) async {
    final ctl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text('Welcome ${u.name.isEmpty ? u.username : u.name}'),
          content: TextField(
            controller: ctl,
            autofocus: true,
            obscureText: true,
            decoration: dec('Password').copyWith(errorText: err),
            onSubmitted: (_) => Session.check(u, ctl.text) ? Navigator.pop(d, true) : setS(() => err = 'Incorrect password'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Session.check(u, ctl.text) ? Navigator.pop(d, true) : setS(() => err = 'Incorrect password'), child: const Text('Log in')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      await Session.login(u);
    } catch (e) {
      if (mounted) snack(context, 'Could not open the database: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _register(bool restore) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => RegisterScreen(restore: restore)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) => HudPage(
        body: busy
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AppLogo(height: 90),
                  SizedBox(height: 20),
                  SizedBox(width: 160, child: LinearProgressIndicator()),
                  SizedBox(height: 10),
                  Text('Preparing airport database...', style: TextStyle(fontSize: 12)),
                ]),
              )
            : SafeArea(
                child: Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.fromLTRB(20, 28, 20, 24), children: [
                  const Center(child: AppLogo(height: 120)),
                  const SizedBox(height: 10),
                  const Center(child: Text('E-LOGBOOK', style: TextStyle(fontSize: 22, letterSpacing: 7))),
                  const SizedBox(height: 26),
                  if (users.isNotEmpty) const Padding(padding: EdgeInsets.only(left: 6, bottom: 8), child: Caps('Pilots on this phone')),
                  for (final u in users)
                    Panel(
                      onTap: () => _tap(u),
                      child: Row(children: [
                        CircleAvatar(radius: 22, child: Text((u.name.isEmpty ? u.username : u.name).substring(0, 1).toUpperCase())),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(u.name.isEmpty ? u.username : u.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            Text('@${u.username}', style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                        const Icon(Icons.lock_open_outlined),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(onPressed: () => _register(false), icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Create new pilot profile')),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(onPressed: () => _register(true), icon: const Icon(Icons.restore), label: const Text('Restore from database file')),
                  const SizedBox(height: 16),
                  const Text('Each pilot has a separate logbook on this phone. Log in again at any time with your username and password.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                    ]),
                  ),
                  const CreditFooter(),
                ]),
              ),
      );
}

class RegisterScreen extends StatefulWidget {
  final bool restore;
  const RegisterScreen({super.key, this.restore = false});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final name = TextEditingController(), user = TextEditingController(), pw = TextEditingController(), pw2 = TextEditingController();
  List<String> files = [];
  bool busy = false;

  Future<void> _pick() async {
    final f = await pickDbFiles();
    if (f.isNotEmpty && mounted) setState(() => files = [...files, ...f]);
  }

  Future<void> _create() async {
    final un = user.text.trim();
    if (un.length < 3 || un.contains(' ')) return snack(context, 'Username: at least 3 characters, no spaces');
    if (pw.text.length < 4) return snack(context, 'Password: at least 4 characters');
    if (pw.text != pw2.text) return snack(context, 'Passwords do not match');
    if (!widget.restore && name.text.trim().isEmpty) return snack(context, 'Enter your name');
    if (widget.restore && files.isEmpty) return snack(context, 'Choose at least one database file to restore');
    setState(() => busy = true);
    final u = await Session.create(un, name.text.isEmpty ? un : name.text, pw.text);
    if (u == null) {
      if (mounted) {
        setState(() => busy = false);
        snack(context, 'That username is already used on this phone');
      }
      return;
    }
    await Session.login(u);
    if (widget.restore) {
      final n = await mergeFiles(files);
      if (mounted) snack(context, 'Restored: $n records added');
    } else {
      await Db.i.saveProfile({'name': name.text.trim()});
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => HudPage(
        appBar: AppBar(title: Text(widget.restore ? 'RESTORE FROM FILE' : 'NEW PILOT PROFILE')),
        body: busy
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
                if (widget.restore)
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Caps('Backup database files'),
                      const SizedBox(height: 6),
                      const Text('Choose one or more backup files (file A, file B ...). All of them are combined; nothing is overwritten.', style: TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 8),
                      for (final f in files) Text(f.split('/').last, style: const TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.folder_open), label: Text(files.isEmpty ? 'Choose file(s)' : 'Add more files')),
                    ]),
                  ),
                Panel(
                  child: Column(children: [
                    TextField(controller: name, decoration: dec(widget.restore ? 'Pilot name (optional)' : 'Pilot name')),
                    const SizedBox(height: 10),
                    TextField(controller: user, autocorrect: false, decoration: dec('Username', hint: 'used to log in again')),
                    const SizedBox(height: 10),
                    TextField(controller: pw, obscureText: true, decoration: dec('Password')),
                    const SizedBox(height: 10),
                    TextField(controller: pw2, obscureText: true, decoration: dec('Confirm password')),
                    const SizedBox(height: 8),
                    const Text('There is no password recovery - keep a backup file of your logbook.', style: TextStyle(fontSize: 11.5)),
                  ]),
                ),
                FilledButton.icon(onPressed: _create, icon: const Icon(Icons.check), label: Text(widget.restore ? 'Create and restore' : 'Create profile')),
              ]),
      );
}
