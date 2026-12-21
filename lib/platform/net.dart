import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:http/http.dart' as http;

/// Temporary diagnostic: last network error.
String? lastNetError;

/// Web only: IMD and NOAA do not allow browsers to read their data, so it goes through our own relay.
const _wxProxy = String.fromEnvironment('WX_PROXY');

Uri _target(String url) {
  final u = Uri.parse(url);
  final blocked = u.host.endsWith('imd.gov.in') || u.host == 'aviationweather.gov';
  if (!kIsWeb || _wxProxy.isEmpty || !blocked) return u;
  return Uri.parse(_wxProxy).replace(queryParameters: {'url': url});
}

class NetResp {
  final int status;
  final Uint8List bytes;
  final Map<String, String> headers;
  NetResp(this.status, this.bytes, this.headers);
  String get text => utf8.decode(bytes, allowMalformed: true);
}

Future<NetResp?> netGet(
  String url, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 20),
}) async {
  try {
    final h = <String, String>{
      for (final e in headers.entries)
        if (!(kIsWeb &&
            (e.key.toLowerCase() == 'user-agent' ||
                e.key.toLowerCase() == 'cache-control')))
          e.key: e.value,
    };

    final r = await http.get(_target(url), headers: h).timeout(timeout);
    lastNetError = r.statusCode == 200
        ? null
        : 'HTTP ${r.statusCode}: ${r.body.substring(0, r.body.length.clamp(0, 300).toInt())}';
    return NetResp(r.statusCode, r.bodyBytes, r.headers);
  } catch (e, st) {
    lastNetError = '${e.runtimeType}: $e';
    debugPrint('e-logbook network error for $url: $e');
    debugPrint('$st');
    return null;
  }
}
