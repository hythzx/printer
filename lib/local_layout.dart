import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class LayoutOptions {
  String font='serif', align='justify', title='';
  double size=12, line=1.5, margin=20, spacing=6;
  bool indent=true, pageNumbers=true, markdown=false;
  Map<String,dynamic> toJson()=>{'font':font,'align':align,'size':size,'line':line,'margin':margin,'spacing':spacing,'indent':indent,'pageNumbers':pageNumbers};
  void apply(Map<String,dynamic> v) {
    font=v['font']=='sans'?'sans':'serif';
    align=['left','center','justify'].contains(v['align'])?v['align'] as String:'justify';
    double n(String k,double fallback,double min,double max)=>(v[k] is num?(v[k] as num).toDouble():fallback).clamp(min,max).toDouble();
    size=n('size',12,9,22); line=n('line',1.5,1,2); margin=n('margin',20,10,30); spacing=n('spacing',6,0,18);
    indent=v['indent']!=false; pageNumbers=v['pageNumbers']!=false;
  }
}
const layoutPresets=<String,Map<String,dynamic>>{
  '普通文档':{'size':12,'line':1.5,'margin':20,'font':'serif'},
  '学习资料':{'size':14,'line':1.5,'margin':20,'font':'serif'},
  '紧凑文档':{'size':10.5,'line':1.25,'margin':15,'font':'serif','spacing':0},
  '文章阅读':{'size':12,'line':1.75,'margin':25,'font':'serif'},
  '大字阅读':{'size':18,'line':1.75,'margin':20,'font':'sans'},
};

PdfPageFormat layoutPage(String paper,String orientation,Map? driver) {
  final w=driver?['widthMM'], h=driver?['heightMM'];
  PdfPageFormat p;
  if(w is num && h is num && w>=50 && h>=50 && w<=1200 && h<=1200) {
    p=PdfPageFormat(w*PdfPageFormat.mm,h*PdfPageFormat.mm);
  } else {
    p=switch(paper.toUpperCase()){
      'A3'=>PdfPageFormat.a3,'A5'=>PdfPageFormat.a5,'A6'=>PdfPageFormat.a6,
      'LETTER'=>PdfPageFormat.letter,'LEGAL'=>PdfPageFormat.legal,
      'A4'=>PdfPageFormat.a4,
      _=>throw const FormatException('请选择受支持的纸张尺寸或具有明确尺寸的打印机纸张')
    };
  }
  return orientation=='landscape'?p.landscape:p.portrait;
}

final _cjk=RegExp(r'[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]');
const _closing='，。！？；：、）》】」』〕〉”’…％';
const _opening='（《【「『〔〈“‘';
/// Keep paired punctuation with its neighbour; preserve ordinary Latin words.
List<String> splitCjk(String word) {
  if(word.isEmpty) return [word];
  if(!_cjk.hasMatch(word)) return RegExp(r'\S+\s*|\s+').allMatches(word).map((m)=>m.group(0)!).toList();
  final out=<String>[]; var pending=''; var latin='';
  void flush(){if(latin.isNotEmpty){out.add(pending+latin);pending='';latin='';}}
  for(final rune in word.runes){
    final c=String.fromCharCode(rune);
    if(_opening.contains(c)){flush();pending+=c;}
    else if(_closing.contains(c)){flush();if(out.isNotEmpty && pending.isEmpty){out[out.length-1]+=c;}else{pending+=c;}}
    else if(_cjk.hasMatch(c)){flush();out.add(pending+c);pending='';}
    else if(c==' '||c=='\t'){flush();if(out.isNotEmpty){out[out.length-1]+=c;}else{pending+=c;}}
    else{latin+=c;}
  }
  flush();if(pending.isNotEmpty){if(out.isEmpty){out.add(pending);}else{out[out.length-1]+=pending;}}
  return out;
}

/// A true first-line indent, measured in points, not a printable glyph.
List<pw.InlineSpan> paragraphSpans(String value,{required bool indent,required double fontSize})=>[
  if(indent) pw.WidgetSpan(child:pw.SizedBox(width:fontSize*2,height:0)),
  pw.TextSpan(text:value),
];

Future<Uint8List> buildLocalPdf(String source,LayoutOptions o,PdfPageFormat page,Map<String,Uint8List> images) async {
  final regular=pw.Font.ttf(await rootBundle.load('assets/fonts/${o.font}-regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/${o.font}-bold.ttf'));
  final margin=o.margin*PdfPageFormat.mm;
  if(page.width-2*margin<72 || page.height-2*margin<100) {
    throw const FormatException('纸张太小或页边距过大');
  }
  final doc=pw.Document();
  final blocks=<pw.Widget>[];
  final align=switch(o.align){'left'=>pw.TextAlign.left,'center'=>pw.TextAlign.center,_=>pw.TextAlign.justify};
  pw.TextStyle style({double? size,bool strong=false,bool italic=false,PdfColor? color})=>pw.TextStyle(
    font:strong?bold:regular,fontSize:size??o.size,decoration:italic?pw.TextDecoration.underline:pw.TextDecoration.none,
    color:color??PdfColors.black,lineSpacing:(size??o.size)*(o.line-1),wordSpacing:0);
  pw.Widget rich(List<pw.InlineSpan> children,{double? size,bool strong=false,pw.TextAlign? alignment})=>pw.RichText(
    text:pw.TextSpan(style:style(size:size,strong:strong),children:children),
    textAlign:alignment??align,overflow:pw.TextOverflow.span,lineSplitter:splitCjk);
  void gap()=>blocks.add(pw.SizedBox(height:o.spacing));
  void paragraph(String value,{bool indent=false,double? size,bool strong=false,pw.TextAlign? alignment}){
    if(value.isEmpty){blocks.add(pw.SizedBox(height:o.size*o.line));return;}
    blocks.add(rich(paragraphSpans(value, indent:indent, fontSize:size??o.size),size:size,strong:strong,alignment:alignment));gap();
  }
  List<pw.InlineSpan> inline(List<md.Node> nodes,{bool strong=false,bool italic=false}){
    final spans=<pw.InlineSpan>[];
    for(final n in nodes){
      if(n is md.Text){spans.add(pw.TextSpan(text:n.text,style:style(strong:strong,italic:italic)));}
      else if(n is md.Element){
        if(n.tag=='br'){spans.add(const pw.TextSpan(text:'\n'));}
        else if(n.tag=='img'){spans.add(pw.TextSpan(text:'[图片：${n.attributes['alt']??''}]',style:style()));}
        else if(n.tag=='code'){spans.add(pw.TextSpan(text:n.textContent,style:style(color:PdfColors.grey800)));}
        else{spans.addAll(inline(n.children??[],strong:strong||n.tag=='strong',italic:italic||n.tag=='em'));}
      }
    }
    return spans;
  }
  void image(md.Element n){
    final src=n.attributes['src']??'';
    final bytes=images[src];
    if(bytes==null){paragraph('[图片未添加：${n.attributes['alt']??src}]',alignment:pw.TextAlign.left);return;}
    blocks.add(pw.Center(child:pw.Image(pw.MemoryImage(bytes),width:page.width-2*margin,height:(page.height-2*margin)*0.55,fit:pw.BoxFit.contain)));gap();
  }
  void walk(md.Node n,{String prefix='',int depth=0}){
    if(n is md.Text){paragraph(prefix+n.text);return;}
    if(n is! md.Element) return;
    final children=n.children??<md.Node>[];
    if(RegExp(r'^h[1-6]$').hasMatch(n.tag)){
      blocks.add(pw.NewPage(freeSpace:o.size*4));paragraph(n.textContent,size:o.size*(n.tag=='h1'?1.65:n.tag=='h2'?1.4:1.2),strong:true,alignment:pw.TextAlign.left);
    }else if(n.tag=='ul'||n.tag=='ol'){
      var i=int.tryParse(n.attributes['start']??'1')??1;
      for(final item in children.whereType<md.Element>()){
        walk(item,prefix:n.tag=='ol'?'${i++}. ':'• ',depth:depth+1);
      }
    }else if(n.tag=='li'){
      final body=children.where((x)=>x is! md.Element || !['ul','ol'].contains(x.tag)).toList();
      blocks.add(rich([if(depth>1)pw.WidgetSpan(child:pw.SizedBox(width:(depth-1)*o.size,height:0)),pw.TextSpan(text:prefix),...inline(body)],alignment:pw.TextAlign.left));gap();
      for(final c in children.whereType<md.Element>().where((x)=>['ul','ol'].contains(x.tag))){walk(c,depth:depth);}
    }else if(n.tag=='blockquote'){
      for(final c in children){paragraph('│ ${c.textContent}',alignment:pw.TextAlign.left);}
    }else if(n.tag=='pre'){
      for(final l in n.textContent.split('\n')){paragraph(l,alignment:pw.TextAlign.left,size:o.size*0.9);}
    }else if(n.tag=='hr'){blocks.add(pw.Divider());}
    else if(n.tag=='table'){
      final rows=<List<String>>[];
      for(final section in children.whereType<md.Element>()){
        for(final row in (section.tag=='tr'?[section]:section.children?.whereType<md.Element>()??<md.Element>[])){
          if(row.tag=='tr'){rows.add((row.children??[]).map((c)=>c.textContent).toList());}
        }
      }
      if(rows.isNotEmpty){
        final count=rows.map((r)=>r.length).reduce((a,b)=>a>b?a:b);
        if(count>0){
          // Bound row height: extremely large cells are rendered as paragraphs instead.
          if(count>8||rows.any((r)=>r.any((c)=>c.length>180))){
            for(final row in rows){paragraph(row.join(' | '),alignment:pw.TextAlign.left);}
          }else{
            blocks.add(pw.Table(border:pw.TableBorder.all(color:PdfColors.grey400,width:0.5),
              children:[for(var i=0;i<rows.length;i++) pw.TableRow(
                repeat:i==0,decoration:i==0?const pw.BoxDecoration(color:PdfColors.grey200):null,
                children:[for(var k=0;k<count;k++) pw.Padding(padding:const pw.EdgeInsets.all(5),
                  child:rich([pw.TextSpan(text:k<rows[i].length?rows[i][k]:'')],size:o.size*0.85,strong:i==0,alignment:pw.TextAlign.left))])]));
            gap();
          }
        }
      }
    }else if(n.tag=='img'){image(n);}
    else if(n.tag=='p'){
      var chunk=<md.Node>[];
      void flush(){if(chunk.isEmpty)return;blocks.add(rich([if(prefix.isNotEmpty)pw.TextSpan(text:prefix),...inline(chunk)]));gap();chunk=[];}
      for(final c in children){if(c is md.Element && c.tag=='img'){flush();image(c);}else{chunk.add(c);}}
      flush();
    }else{paragraph(prefix+n.textContent);}
  }
  if(o.title.trim().isNotEmpty){paragraph(o.title.trim(),size:o.size*1.6,strong:true,alignment:pw.TextAlign.center);blocks.add(pw.SizedBox(height:o.size));}
  if(o.markdown){
    final parsed=md.Document(extensionSet:md.ExtensionSet.gitHubFlavored).parseLines(source.replaceAll('\r\n','\n').split('\n'));
    for(final node in parsed){walk(node);}
  }else{
    for(final line in source.replaceAll('\r\n','\n').replaceAll('\r','\n').split('\n')){
      paragraph(line,indent:o.indent&&line.trim().isNotEmpty);
    }
  }
  doc.addPage(pw.MultiPage(pageFormat:page,margin:pw.EdgeInsets.all(margin),maxPages:300,
    footer:o.pageNumbers?(ctx)=>pw.Align(alignment:pw.Alignment.center,child:pw.Text('${ctx.pageNumber}',style:style(size:9,color:PdfColors.grey700))):null,
    build:(_)=>blocks));
  return doc.save();
}
