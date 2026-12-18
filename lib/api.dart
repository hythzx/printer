import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';

typedef Json = Map<String, dynamic>;
class CupsApi {
  final Dio dio;
  CupsApi(String url, String key) : dio = Dio(BaseOptions(
    baseUrl: normalizeUrl(url),
    headers: {'Authorization': 'Bearer ${key.trim()}'},
    followRedirects: false,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 3),
    sendTimeout: const Duration(minutes: 3),
  ));
  static String normalizeUrl(String raw) {
    final uri = Uri.parse(raw.trim());
    if ((uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment) {
      throw const FormatException('请输入有效的 HTTP 或 HTTPS 服务地址');
    }
    return raw.trim().replaceFirst(RegExp(r'/+$'), '');
  }
  Future<dynamic> get(String path, [Json? query]) async =>
    (await dio.get(path, queryParameters: query)).data;
  static List<Json> items(dynamic data, String key) {
    final list = data is List ? data : data is Map ? data[key] : null;
    if (list is! List) throw FormatException('无法解析 $key 响应');
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }
  Future<Uint8List> convert(String path, String name, Json fields) async {
    return _convert(await MultipartFile.fromFile(path, filename: name), fields);
  }
  Future<Uint8List> convertText(String text, Json fields) =>
      _convert(MultipartFile.fromBytes(utf8.encode(text), filename: 'quick-print.txt', contentType: DioMediaType.parse('text/plain; charset=utf-8')), fields);
  Future<Uint8List> _convert(MultipartFile file, Json fields) async {
    final r = await dio.post<List<int>>('/api/convert',
      data: FormData.fromMap({...fields, 'file': file}),
      options: Options(responseType: ResponseType.bytes));
    final bytes = Uint8List.fromList(r.data!);
    if (bytes.length < 5 || ascii.decode(bytes.take(5).toList(), allowInvalid: true) != '%PDF-') {
      throw const FormatException('服务端未返回 PDF');
    }
    return bytes;
  }
  Future<Json> printPdf(Uint8List bytes, String name, Json fields) async {
    final r = await dio.post('/api/print', data: FormData.fromMap({
      ...fields, 'file': MultipartFile.fromBytes(bytes, filename: name)
    }));
    if (r.data is! Map || r.data['ok'] != true) throw const FormatException('打印结果未确认');
    return Map<String, dynamic>.from(r.data as Map);
  }
}
String errorText(Object e) {
  if (e is DioException) {
    dynamic data = e.response?.data;
    if (data is List<int>) {
      try { data = jsonDecode(utf8.decode(data)); } catch (_) {}
    }
    if (data is Map && data['missingFonts'] is List) {
      return '服务器缺少字体：${(data['missingFonts'] as List).join('、')}';
    }
    return '请求失败（${e.response?.statusCode ?? '网络异常'}）';
  }
  return e is FormatException ? e.message : '操作失败，请检查文件或服务连接';
}
