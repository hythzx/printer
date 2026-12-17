import 'package:flutter_test/flutter_test.dart';
import 'package:printer/local_layout.dart';
import 'package:pdf/pdf.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Chinese punctuation stays with neighbouring characters',(){
    expect(splitCjk('你好，世界。'),['你','好，','世','界。']);
    expect(splitCjk('（你好）'),['（你','好）']);
    expect(splitCjk('English'),['English']);
  });
  test('template constraints and page orientation',(){
    final o=LayoutOptions()..apply({'size':999,'margin':-1});
    expect(o.size,22);
    expect(o.margin,10);
    expect(layoutPage('A4','landscape',null).width,PdfPageFormat.a4.height);
    expect(()=>layoutPage('unknown','auto',null),throwsFormatException);
  });
  test('generate Chinese multi-page PDF offline',()async{
    final o=LayoutOptions()..title='学习资料';
    final bytes=await buildLocalPdf(List.filled(90,'今天学习中文排版，检查段落与分页。').join('\n'),o,PdfPageFormat.a4,{});
    expect(String.fromCharCodes(bytes.take(5)),'%PDF-');
  },timeout:const Timeout(Duration(minutes:3)));
  test('render markdown headings, bold, table and list offline',()async{
    final o=LayoutOptions()..markdown=true..font='sans';
    final bytes=await buildLocalPdf('# 标题\n\n**重点**\n\n- 第一项\n- 第二项\n\n| 科目 | 内容 |\n| --- | --- |\n| 数学 | 练习 |\n\n> 备注',o,PdfPageFormat.a4,{});
    expect(String.fromCharCodes(bytes.take(5)),'%PDF-');
  },timeout:const Timeout(Duration(minutes:3)));
}
