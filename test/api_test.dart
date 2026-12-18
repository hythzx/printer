import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer/api.dart';

void main() {
  test('accepts explicit HTTP and HTTPS service URLs', () {
    expect(CupsApi.normalizeUrl(' http://192.168.1.100:8080/ '),
        'http://192.168.1.100:8080');
    expect(CupsApi.normalizeUrl('http://cups.local:8080/cups/'),
        'http://cups.local:8080/cups');
    expect(CupsApi.normalizeUrl('https://printer.example.com/'),
        'https://printer.example.com');
    expect(CupsApi.normalizeUrl('http://[fd00::1]:8080/'),
        'http://[fd00::1]:8080');
  });

  test('rejects unsupported schemes and unsafe URL components', () {
    for (final url in [
      'ftp://printer.local',
      'printer.local',
      'http:///path',
      'http://user:password@printer.local',
      'https://printer.local?token=secret',
      'http://printer.local#fragment',
    ]) {
      expect(() => CupsApi.normalizeUrl(url), throwsFormatException,
          reason: url);
    }
  });

  test('HTTP sends the bearer token without following redirects', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>[];
    String? authorization;
    server.listen((request) async {
      paths.add(request.uri.path);
      authorization = request.headers.value(HttpHeaders.authorizationHeader);
      if (request.uri.path == '/api/me') {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ok":true}');
      } else {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, '/unexpected');
      }
      await request.response.close();
    });
    final api = CupsApi('http://127.0.0.1:${server.port}', 'test-key');
    try {
      expect(await api.get('/api/me'), {'ok': true});
      expect(authorization, 'Bearer test-key');
      await expectLater(api.get('/redirect'), throwsA(isA<DioException>()));
      expect(paths, ['/api/me', '/redirect']);
    } finally {
      api.dio.close(force: true);
      await server.close(force: true);
    }
  });
}
