import 'dart:io';
import 'package:atlas_core/atlas_core.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late AtlasDatabase da, dbb;
  late AtlasRepo a, b;
  late FolderSync sa, sb;
  setUp(() {
    da = AtlasDatabase(openInMemory());
    dbb = AtlasDatabase(openInMemory());
    a = AtlasRepo(da);
    b = AtlasRepo(dbb);
    sa = FolderSync(a, deviceId: 'a', iterations: 1000);
    sb = FolderSync(b, deviceId: 'b', iterations: 1000);
  });
  tearDown(() async {
    await da.close();
    await dbb.close();
  });

  test('invite round trip and rejects bad input', () {
    final i = LanInvite(['192.168.1.5', '10.0.0.2'], 4040, 'abcdefghjkmnpqrstuvwxyz2');
    final p = LanInvite.parse(i.encode())!;
    expect(p.hosts, i.hosts);
    expect(p.port, 4040);
    expect(p.token, i.token);
    expect(LanInvite.parse('nope'), isNull);
    expect(LanInvite.parse('atlas1;evil.example.com;80;abcdefghjkmnpqrstuvwxyz2'), isNull);
    expect(LanInvite.parse('atlas1;1.2.3.4;99999;abcdefghjkmnpqrstuvwxyz2'), isNull);
  });

  test('two devices converge in one exchange over the network', () async {
    await a.addPlatform('OnlyOnA');
    await b.addPlatform('OnlyOnB');
    final host = await LanHost.start(sa, hosts: ['127.0.0.1']);
    final joined = await lanConnect(sb, host.invite);
    final hosted = await host.result;
    expect(joined.inserted, 1);
    expect(hosted.inserted, 1);
    expect((await a.watchPlatforms().first).map((x) => x.name).toSet(), {'OnlyOnA', 'OnlyOnB'});
    expect((await b.watchPlatforms().first).map((x) => x.name).toSet(), {'OnlyOnA', 'OnlyOnB'});
  });

  test('wrong secret is refused and nothing is merged', () async {
    await a.addPlatform('Secret');
    final host = await LanHost.start(sa, hosts: ['127.0.0.1']);
    final bad = LanInvite(host.invite.hosts, host.invite.port, 'zzzzzzzzzzzzzzzzzzzzzzzz');
    await expectLater(lanConnect(sb, bad), throwsA(isA<StateError>()));
    expect(await b.watchPlatforms().first, isEmpty);
    await host.stop();
    await expectLater(host.result, throwsA(isA<StateError>()));
  });

  test('nobody listening: clean error, not a hang', () async {
    final host = await LanHost.start(sa, hosts: ['127.0.0.1']);
    final inv = LanInvite(host.invite.hosts, host.invite.port, host.invite.token);
    await host.stop();
    await expectLater(lanConnect(sb, inv), throwsA(isA<SocketException>()));
    await expectLater(host.result, throwsA(isA<StateError>()));
  });
}
