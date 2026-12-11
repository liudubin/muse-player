import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/providers/jellyfin_source.dart';
import 'package:muse_player/data/providers/server_connector.dart';
import 'package:muse_player/data/providers/subsonic_source.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';

http.Response ok(Object? body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String subsonicEnvelope(Object? body, {String status = 'ok'}) => jsonEncode({
  'subsonic-response': {
    'status': status,
    'version': '1.16.1',
    'type': 'navidrome',
    ..._spread(body),
  },
});

Map<String, Object?> _spread(Object? body) =>
    body is Map<String, Object?> ? body : const {};

/// 假的服务器：按主机名区分 Subsonic 与 Jellyfin，按路径返回固定内容；会核对密码。
class FakeServers {
  bool acceptSubsonic = true;
  bool acceptJellyfin = true;

  /// 服务器认的密码；请求里的凭据对不上就拒绝。
  String expectedPassword = 'hunter2';

  bool _passwordOk(http.Request request) {
    if (request.url.host == 'music.example.com') {
      final query = request.url.queryParameters;
      final salt = query['s'] ?? '';
      final token = md5
          .convert(utf8.encode('$expectedPassword$salt'))
          .toString();
      return query['t'] == token;
    }
    // 只有登录请求带密码；其它请求（比如公共信息）不用核对。
    if (request.url.path != '/Users/AuthenticateByName' ||
        request.body.isEmpty) {
      return true;
    }
    final body = jsonDecode(request.body) as Map<String, Object?>;
    return body['Pw'] == expectedPassword;
  }

  final requests = <http.Request>[];
  int createdClients = 0;
  int closedClients = 0;

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final host = request.url.host;
    final path = request.url.path;
    final passwordOk = _passwordOk(request);
    if (host == 'music.example.com') {
      if (!acceptSubsonic || !passwordOk) {
        return http.Response(
          jsonEncode({
            'subsonic-response': {
              'status': 'failed',
              'version': '1.16.1',
              'error': {'code': 40, 'message': 'Wrong username or password'},
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(
        subsonicEnvelope({'serverVersion': '0.53.3'}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (host == 'jelly.example.com') {
      if (path == '/System/Info/Public') {
        return ok({
          'ServerName': '家里的音乐',
          'Version': '10.10.3',
          'ProductName': 'Jellyfin Server',
        });
      }
      if (path == '/Users/AuthenticateByName') {
        if (!acceptJellyfin || !passwordOk) {
          return ok({'error': 'unauthorized'}, status: 401);
        }
        return ok({
          'User': {'Id': 'u-1', 'Name': 'listen'},
          'AccessToken': 'tok-1',
          'ServerId': 's-1',
        });
      }
    }
    return ok({});
  }

  http.Client newClient() {
    createdClients += 1;
    final inner = MockClient(handle);
    return _Closable(inner, () => closedClients += 1);
  }
}

/// 记录关闭的客户端：流程用完连接要收尾。
class _Closable extends http.BaseClient {
  _Closable(this.inner, this.onClose);
  final http.Client inner;
  final void Function() onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      inner.send(request);

  @override
  void close() {
    onClose();
    inner.close();
  }
}

void main() {
  const subsonic = ServerDraft(
    kind: SourceKind.subsonic,
    address: 'https://music.example.com',
    username: 'listen',
    password: 'hunter2',
  );
  const jellyfin = ServerDraft(
    kind: SourceKind.jellyfin,
    address: 'https://jelly.example.com/',
    username: 'listen',
    password: 'hunter2',
    name: '客厅的音乐',
  );

  group('表单检查', () {
    test('地址、用户名、密码不符合要求时各有一句直接的说明', () {
      expect(subsonic.validate(isNew: true), isNull);
      expect(jellyfin.validate(isNew: true), isNull);

      expect(
        subsonic.copyWith(address: ' ').validate(isNew: true),
        '需要填写服务器地址',
      );
      expect(
        subsonic.copyWith(address: 'music.example.com').validate(isNew: true),
        '服务器地址要像 https://music.example.com 这样，以 http:// 或 https:// 开头',
      );
      expect(
        subsonic
            .copyWith(address: 'ftp://music.example.com')
            .validate(isNew: true),
        contains('以 http:// 或 https:// 开头'),
      );
      expect(subsonic.copyWith(username: ' ').validate(isNew: true), '需要填写用户名');
      expect(
        subsonic.copyWith(clearPassword: true).validate(isNew: true),
        '需要填写密码',
      );
      // 编辑时密码可以留空。
      expect(
        subsonic.copyWith(clearPassword: true).validate(isNew: false),
        isNull,
      );
      expect(
        subsonic.copyWith(kind: SourceKind.local).validate(isNew: true),
        '请选择服务器类型',
      );
    });

    test('地址容忍首尾空白，解析结果去掉了末尾斜杠的干扰', () {
      final parsed = subsonic
          .copyWith(address: '  https://music.example.com/  ')
          .parsedAddress;
      expect(parsed.toString(), 'https://music.example.com/');
      expect(subsonic.copyWith(address: 'https://user@').parsedAddress, isNull);
    });
  });

  group('连接与保存', () {
    late MuseDatabase db;
    late FakeServers servers;
    late MemorySecretStore secrets;
    late ServerConnector connector;

    setUp(() {
      db = MuseDatabase(NativeDatabase.memory());
      servers = FakeServers();
      secrets = MemorySecretStore();
      connector = ServerConnector(
        db: db,
        secrets: secrets,
        clientFactory: servers.newClient,
        now: () => DateTime(2026, 5, 1, 9),
      );
    });

    tearDown(() => db.close());

    test('测试连接：Subsonic 返回软件与版本；密码不对就说密码不对；用完的连接会关闭', () async {
      final account = await connector.test(subsonic);
      expect(account.software, 'navidrome');
      expect(account.serverVersion, '0.53.3');
      expect(account.username, 'listen');
      expect(servers.createdClients, 1);
      expect(servers.closedClients, 1);

      servers.acceptSubsonic = false;
      await expectLater(
        connector.test(subsonic),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '用户名或密码不对',
          ),
        ),
      );
      expect(servers.closedClients, 2);
    });

    test('测试连接：Jellyfin 先看公共信息再登录，账号里带用户标识', () async {
      final account = await connector.test(jellyfin);
      expect(account.serverName, '家里的音乐');
      expect(account.serverVersion, '10.10.3');
      expect(account.userId, 'u-1');
      expect(servers.requests.map((request) => request.url.path), [
        '/System/Info/Public',
        '/Users/AuthenticateByName',
      ]);

      servers.acceptJellyfin = false;
      await expectLater(
        connector.test(jellyfin),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '用户名或密码不对',
          ),
        ),
      );
    });

    test('表单不符合要求时不发请求', () async {
      await expectLater(
        connector.test(subsonic.copyWith(address: 'nope')),
        throwsA(isA<ServerDraftException>()),
      );
      expect(servers.requests, isEmpty);
    });

    test('保存新的 Subsonic 服务器：写库、密码进钥匙串、名字默认用主机名', () async {
      final config = await connector.save(subsonic);
      expect(config.kind, SourceKind.subsonic);
      expect(config.name, 'music.example.com');
      expect(config.address.toString(), 'https://music.example.com');
      expect(config.username, 'listen');
      expect(config.serverVersion, '0.53.3');
      expect(config.id, hasLength(32));
      expect(config.deviceId, hasLength(32));
      expect(config.createdAt, DateTime(2026, 5, 1, 9));

      final row = await db.serverById(config.id);
      expect(row, isNotNull);
      expect(row!.toDomain(), equals(config));
      expect(
        await secrets.read(ServerConnector.passwordKey(config.id)),
        'hunter2',
      );
      // 密码只在钥匙串里，这一行没有任何密码列。
      expect(row.toJson().keys, isNot(contains('password')));
    });

    test('保存新的 Jellyfin 服务器：用填的名字，记下用户与服务器标识', () async {
      final config = await connector.save(jellyfin);
      expect(config.name, '客厅的音乐');
      expect(config.userId, 'u-1');
      expect(config.serverId, 's-1');
      expect(config.serverVersion, '10.10.3');
      expect((await db.serverById(config.id))!.userId, 'u-1');
    });

    test('编辑时密码留空：沿用钥匙串里的密码去验证，不改钥匙串', () async {
      final config = await connector.save(subsonic);
      final edited = await connector.save(
        subsonic.copyWith(name: '楼上', clearPassword: true),
        existing: config,
      );
      expect(edited.id, config.id);
      expect(edited.name, '楼上');
      expect(edited.deviceId, config.deviceId);
      expect(edited.createdAt, config.createdAt);
      expect(
        await secrets.read(ServerConnector.passwordKey(config.id)),
        'hunter2',
      );
      expect(await db.watchServers().first, hasLength(1));

      // 改密码才写钥匙串（服务器上已经改过了，所以新密码能连上）。
      servers.expectedPassword = 'new-secret';
      await connector.save(
        subsonic.copyWith(password: 'new-secret'),
        existing: config,
      );
      expect(
        await secrets.read(ServerConnector.passwordKey(config.id)),
        'new-secret',
      );
    });

    test('钥匙串里的原密码已经不对时，编辑不填密码会失败，数据库里还是原来的', () async {
      final config = await connector.save(subsonic);
      await secrets.write(ServerConnector.passwordKey(config.id), 'stale');
      servers.expectedPassword = 'rotated';
      await expectLater(
        connector.save(
          subsonic.copyWith(name: '改名', clearPassword: true),
          existing: config,
        ),
        throwsA(isA<MusicSourceException>()),
      );
      expect((await db.serverById(config.id))!.name, config.name);
    });

    test('移除：钥匙串里的密码和数据库里的行都没了；删密码失败时行还在', () async {
      final config = await connector.save(subsonic);
      await connector.remove(config);
      expect(await db.serverById(config.id), isNull);
      expect(
        await secrets.read(ServerConnector.passwordKey(config.id)),
        isNull,
      );

      final another = await connector.save(jellyfin);
      final failing = _FailingDeleteStore()
        ..write(ServerConnector.passwordKey(another.id), 'x');
      final broken = ServerConnector(
        db: db,
        secrets: failing,
        clientFactory: servers.newClient,
      );
      await expectLater(broken.remove(another), throwsA(isA<StateError>()));
      expect(await db.serverById(another.id), isNotNull);
    });
  });

  group('造来源', () {
    late MuseDatabase db;
    late FakeServers servers;
    late MemorySecretStore secrets;
    late ServerConnector connector;

    setUp(() {
      db = MuseDatabase(NativeDatabase.memory());
      servers = FakeServers();
      secrets = MemorySecretStore();
      connector = ServerConnector(
        db: db,
        secrets: secrets,
        clientFactory: servers.newClient,
      );
    });

    tearDown(() => db.close());

    test('Subsonic 直接造出可用来源，标识就是服务器的标识', () async {
      final config = await connector.save(subsonic);
      final source = await connector.sourceFor(config);
      expect(source, isA<SubsonicSource>());
      expect(source.id, config.id);
      expect(source.kind, SourceKind.subsonic);
      (source as SubsonicSource).close();
    });

    test('Jellyfin 先登录换令牌再造来源；密码读不出来就说清楚', () async {
      final config = await connector.save(jellyfin);
      final source = await connector.sourceFor(config);
      expect(source, isA<JellyfinSource>());
      expect(servers.requests.last.url.path, '/Users/AuthenticateByName');
      (source as JellyfinSource).close();

      await secrets.delete(ServerConnector.passwordKey(config.id));
      await expectLater(
        connector.sourceFor(config),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            contains('密码读不出来'),
          ),
        ),
      );
    });

    test('不支持的类型不会悄悄放过', () async {
      await secrets.write(ServerConnector.passwordKey('x'), 'p');
      final bogus = ServerConfig(
        id: 'x',
        kind: SourceKind.radio,
        name: 'x',
        address: Uri.parse('https://radio.example.com'),
        username: 'u',
        deviceId: 'd',
        createdAt: DateTime(2026),
      );
      await expectLater(
        connector.sourceFor(bogus),
        throwsA(isA<MusicSourceException>()),
      );
      expect(servers.closedClients, 1);
    });
  });
}

/// 删除密码会失败的钥匙串，用来验证移除的顺序。
class _FailingDeleteStore extends MemorySecretStore {
  @override
  Future<void> delete(String key) async {
    throw StateError('钥匙串正忙');
  }
}
