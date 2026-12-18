// One file API for the phone apps (real files) and the web app (browser storage).
// The right implementation is chosen at build time.
export 'fsx_io.dart' if (dart.library.js_interop) 'fsx_web.dart';
