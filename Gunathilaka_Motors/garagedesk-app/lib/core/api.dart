import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// The server answered with an error, e.g. 409 "Only 2 can in stock".
class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;

  /// A problem with this change that sending it again will not fix.
  bool get isRejection => status >= 400 && status < 500 && status != 401 && status != 408 && status != 429;

  @override
  String toString() => message;
}

/// The server could not be reached (no Wi-Fi, server off, wrong address).
class OfflineException implements Exception {
  OfflineException([this.message = 'No connection to the server', this.detail]);
  final String message;

  /// The technical reason (e.g. "Connection refused", "Permission denied"), shown on the connect screen.
  final String? detail;

  @override
  String toString() => message;
}

/// Calls the GarageDesk API. All requests and replies are JSON.
class Api {
  Api(this.baseUrl, {this.token});

  final String baseUrl;
  final String? token;

  static const Duration timeout = Duration(seconds: 25);
  static final http.Client _client = http.Client();

  /// "192.168.1.25:8080" -> "http://192.168.1.25:8080" (garage network);
  /// "garage.example.lk" -> "https://garage.example.lk" (internet: always encrypted).
  static String normalise(String input) {
    var s = input.trim();
    if (s.isEmpty) return s;
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      final host = s.split(RegExp(r'[:/]')).first;
      s = isLocalHost(host) ? 'http://$s' : 'https://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('/api')) s = s.substring(0, s.length - 4);
    return s;
  }

  /// An address on the garage network (or this computer), where plain http is acceptable.
  static bool isLocalHost(String host) {
    if (host == 'localhost' || host == '10.0.2.2') return true;
    final ip = RegExp(r'^(\d+)\.(\d+)\.(\d+)\.(\d+)$').firstMatch(host);
    if (ip == null) return false;
    final a = int.parse(ip.group(1)!), b = int.parse(ip.group(2)!);
    return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
  }

  /// Headers for loading a photo with Image.network.
  Map<String, String> get authHeaders => token == null ? const {} : {'Authorization': 'Bearer $token'};

  Future<dynamic> get(String path) => send('GET', path);
  Future<dynamic> post(String path, [Object? body]) => send('POST', path, body: body);
  Future<dynamic> patch(String path, [Object? body]) => send('PATCH', path, body: body);
  Future<dynamic> put(String path, [Object? body]) => send('PUT', path, body: body);
  Future<dynamic> delete(String path) => send('DELETE', path);

  /// [opId] is sent as Idempotency-Key so the server applies a change only once,
  /// even if the phone has to send it again.
  Future<dynamic> send(String method, String path, {Object? body, String? opId}) async {
    final uri = Uri.parse('$baseUrl/api$path');
    // Passwords and tokens never travel unencrypted over the internet: plain http only on the garage network.
    if (uri.scheme != 'https' && !isLocalHost(uri.host)) {
      throw OfflineException('This server address must start with https://');
    }
    final request = http.Request(method, uri);
    request.headers['Accept'] = 'application/json';
    request.headers['Content-Type'] = 'application/json; charset=utf-8';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (opId != null) request.headers['Idempotency-Key'] = opId;
    if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));

    final http.Response res;
    try {
      final streamed = await _client.send(request).timeout(timeout);
      res = await http.Response.fromStream(streamed).timeout(timeout);
    } on SocketException catch (e) {
      throw OfflineException('No connection to the server', '$uri: ${e.osError?.message ?? e.message}');
    } on TimeoutException {
      throw OfflineException('The server did not answer in time', '$uri');
    } on HandshakeException catch (e) {
      throw OfflineException('Secure connection to the server failed', '$uri: ${e.message}');
    } on http.ClientException catch (e) {
      throw OfflineException('No connection to the server', '$uri: ${e.message}');
    }

    dynamic data;
    if (res.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        data = null;
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    final message = data is Map && data['error'] is String ? data['error'] as String : 'Request failed (${res.statusCode})';
    throw ApiException(res.statusCode, message);
  }
}