import 'package:flutter_test/flutter_test.dart';
import 'package:printer/api.dart';
import 'package:printer/settings.dart';
void main(){
  test('HTTP and HTTPS service addresses preserve explicit ports',(){
    expect(CupsApi.normalizeUrl('https://example.com:8443/'),'https://example.com:8443');
    expect(CupsApi.normalizeUrl('http://example.com:8080/'),'http://example.com:8080');
    expect(()=>CupsApi.normalizeUrl('example.com:8080'),throwsFormatException);
  });
  test('preset override preserves explicit false and short edge',(){
    final s=PrintSettings();
    s.apply({'printerUri':'ipp://printer','isColor':true,'duplex':'two-sided-short-edge','copies':2});
    s.color=false;
    expect(s.form()['color'],'false');
    expect(s.form()['sides'],'two-sided-short-edge');
    expect(s.form()['copies'],'2');
  });
}
