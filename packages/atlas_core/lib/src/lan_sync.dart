import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'sync_folder.dart';

/// Everything the second device needs, shown as a QR code (or typed by hand):
/// the host's local addresses, its port and a one-time secret.
/// The secret is never sent over the network: it only encrypts the exchanged snapshots.
class LanInvite {
  LanInvite(this.hosts, this.port, this.token);
  final List<String> hosts;
  final int port;
  final String token;

  String encode() => 'atlas1;${hosts.join(',')};$port;$token';

  static LanInvite? parse(String raw) {
    final p = raw.trim().split(';');
    if (p.length != 4 || p[0] != 'atlas1') return null;
    final hosts = p[1].split(',').where((h) => h.isNotEmpty).toList();
    final port = int.tryParse(p[2]);
    if (hosts.isEmpty || port == null || port < 1 || port > 65535 || p[3].length < 16) return null;
    // Only literal IPv4 addresses: never resolve names chosen by a QR code.
    for (final h in hosts) {
      if (InternetAddress.tryParse(h)?.type != InternetAddressType.IPv4) return null;
    }
    return LanInvite(hosts, port, p[3]);
  }
}

const _path = '/atlas-sync';
const _maxBody = 30 * 1024 * 1024;

String _newToken() {
  final r = Random.secure();
  const a = 'abcdefghjkmnpqrstuvwxyz23456789';
  return List.generate(24, (_) => a[r.nextInt(a.length)]).join();
}

Future<List<String>> localAddresses() async {
  final out = <String>[];
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    for (final a in i.addresses) {
      if (!a.isLoopback) out.add(a.address);
    }
  }
  return out;
}

/// Waits for ONE other device on the same network, merges its data, answers with ours
/// (so both devices end identical), then stops. Gives up after [timeout].
class LanHost {
  LanHost._(this._server, this.invite, this._sync, Duration timeout) {
    _timer = Timer(timeout, () => _finish(error: TimeoutException('no device connected')));
    _done.future.ignore(); // callers may only await it later
    _server.listen(_handle, onError: (_) {});
  }
  final HttpServer _server;
  final FolderSync _sync;
  final LanInvite invite;
  late final Timer _timer;
  final _done = Completer<SyncReport>();
  int _bad = 0;
  bool _busy = false;

  /// Completes with the merge report, or with an error (timeout / stopped).
  Future<SyncReport> get result => _done.future;

  static Future<LanHost> start(FolderSync sync,
      {Duration timeout = const Duration(minutes: 5), List<String>? hosts}) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final h = hosts ?? await localAddresses();
    return LanHost._(server, LanInvite(h, server.port, _newToken()), sync, timeout);
  }

  Future<void> stop() async => _finish(error: StateError('stopped'));

  void _finish({SyncReport? report, Object? error}) {
    if (_done.isCompleted) return;
    _timer.cancel();
    _server.close(force: true);
    if (report != null) {
      _done.complete(report);
    } else {
      _done.completeError(error ?? StateError('closed'));
    }
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.method != 'POST' || req.uri.path != _path) {
        req.response.statusCode = 404;
      } else if (_busy) {
        req.response.statusCode = 409;
      } else if (req.contentLength > _maxBody) {
        req.response.statusCode = 413;
      } else {
        _busy = true;
        try {
          final bytes = BytesBuilder(copy: false);
          await for (final c in req) {
            bytes.add(c);
            if (bytes.length > _maxBody) throw const FormatException('too large');
          }
          final rep = await _sync.importEncrypted({'peer': utf8.decode(bytes.takeBytes())}, invite.token);
          if (rep.filesRead == 0) {
            // wrong secret / not a snapshot: nothing was merged
            req.response.statusCode = 403;
            if (++_bad >= 5) _finish(error: StateError('too many bad attempts'));
          } else {
            req.response.statusCode = 200;
            req.response.write(await _sync.exportEncrypted(invite.token));
            await req.response.close();
            _finish(report: rep);
            return;
          }
        } finally {
          _busy = false;
        }
      }
    } catch (_) {
      try {
        req.response.statusCode = 400;
      } catch (_) {}
    }
    try {
      await req.response.close();
    } catch (_) {}
  }
}

/// Connects to a host shown by [LanHost]: sends our snapshot, merges the answer.
/// Throws [SocketException]/[TimeoutException] when no address answers, [StateError] when refused.
Future<SyncReport> lanConnect(FolderSync sync, LanInvite inv) async {
  final body = utf8.encode(await sync.exportEncrypted(inv.token));
  Object? last;
  for (final host in inv.hosts) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.postUrl(Uri.http('$host:${inv.port}', _path));
      req.headers.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(minutes: 2));
      final text = await utf8.decodeStream(res);
      if (res.statusCode != 200) throw StateError('refused ${res.statusCode}');
      final rep = await sync.importEncrypted({'peer': text}, inv.token);
      if (rep.problems.isNotEmpty) throw StateError(rep.problems.join('; '));
      return rep;
    } on SocketException catch (e) {
      last = e;
    } on TimeoutException catch (e) {
      last = e;
    } finally {
      client.close(force: true);
    }
  }
  throw last ?? StateError('no host');
}
