import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// A finished web request.
class NetResp {
  final int status;
  final Uint8List bytes;
  final Map<String, String> headers; // lower-case names
  NetResp(this.status, this.bytes, this.headers);
  String get text => utf8.decode(bytes, allowMalformed: true);
}

/// GET that works on the phone and in the browser. Returns null when the request failed
/// (offline, timeout, or blocked by the browser's cross-site rules).
Future<NetResp?> netGet(String url, {Map<String, String> headers = const {}, Duration timeout = const Duration(seconds: 20)}) async {
  try {
    // Browsers do not allow these headers (and extra headers force a cross-site pre-check).
    final h = <String, String>{
      for (final e in headers.entries)
        if (!(kIsWeb && (e.key.toLowerCase() == 'user-agent' || e.key.toLowerCase() == 'cache-control'))) e.key: e.value,
    };
    final r = await http.get(Uri.parse(url), headers: h).timeout(timeout);
    return NetResp(r.statusCode, r.bodyBytes, r.headers);
  } catch (_) {
    return null;
  }
}
