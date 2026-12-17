import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'api.dart';
import 'settings.dart';

void main() => runApp(const PrinterApp());
class PrinterApp extends StatelessWidget {
  const PrinterApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '轻印', debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff426d60),
        surface: const Color(0xffffffff), primary: const Color(0xff365f53)),
      scaffoldBackgroundColor: const Color(0xfff4f6f5),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xfff4f6f5),
        surfaceTintColor: Colors.transparent, elevation: 0, centerTitle: false),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: Color(0xffdfebe5), height: 72),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xfff5f7f6),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: const Size(0,50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
    home: const Home(),
  );
}
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}
class _HomeState extends State<Home> {
  final store = const FlutterSecureStorage();
  final channel = const MethodChannel('printer/files');
  final address = TextEditingController(), token = TextEditingController();
  CupsApi? api;
  List<Json> printers = [], presets = [], records = [];
  final settings = PrintSettings();
  Json capabilities = {}, info = {};
  String? path, name, selectedPreset;
  Uint8List? pdf;
  bool busy = false, uncertain = false, adjusted = false;
  int tab = 0;
  bool advanced = false;
  bool textMode = false;
  final quickText = TextEditingController();
  bool get hasSource => textMode ? quickText.text.trim().isNotEmpty : path != null;
  void switchMode(bool value) {
    if (busy || uncertain || textMode == value) return;
    setState(() { textMode=value; path=null; name=value?'文字速印.txt':null; pdf=null; settings.range=''; message=''; });
  }
  void textChanged(String value) {
    setState(() { pdf=null; message=''; });
  }
  Future<void> pasteText() async {
    final data=await Clipboard.getData(Clipboard.kTextPlain);
    if(!mounted || busy || uncertain || !textMode || data?.text==null) return;
    quickText.text=data!.text!;
    textChanged(quickText.text);
  }
  String message = '';
  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await receive();
    });
    init();
  }
  Future<void> init() async {
    address.text = await store.read(key:'url') ?? '';
    token.text = await store.read(key:'key') ?? '';
    if (address.text.isNotEmpty && token.text.isNotEmpty) await connect();
    await receive();
  }
  Future<void> receive() async {
    try {
      if (busy) return;
      final file = await channel.invokeMapMethod<String,String>('take');
      if (file != null && file['path'] != null && mounted) {
        await open(file['path']!, file['name'] ?? 'document');
      }
    } catch (e) { if(mounted) setState(() => message = errorText(e)); }
  }
  Future<void> run(Future<void> Function() action, {bool printing = false}) async {
    if (busy) return;
    setState(() {busy = true; message = '';});
    try { await action(); }
    catch(e) {
      if (mounted) setState(() {
        message = errorText(e);
        if (printing) {uncertain = true; message += '。请核对打印记录及实际出纸，避免重复打印。';}
      });
    } finally { if(mounted) setState(() => busy = false); }
  }
  Future<void> connect() => run(() async {
    final candidate = CupsApi(address.text, token.text);
    await candidate.get('/api/me');
    final p = CupsApi.items(await candidate.get('/api/printers'), 'printers');
    final saved = CupsApi.items(await candidate.get('/api/print-presets'), 'presets');
    await store.write(key:'url', value: address.text.trim());
    await store.write(key:'key', value: token.text.trim());
    if (!mounted) return;
    setState(() {
      api = candidate; printers = p; presets = saved;
      settings.printer = p.isEmpty ? '' : p.first['uri'].toString();
      settings.driver = {}; selectedPreset = null;
      message = '连接成功'; tab = 0;
    });
    final defaults = await candidate.get('/api/print-default');
    if (defaults is Map && defaults['preset'] is Map) {
      applyPreset(Map<String,dynamic>.from(defaults['preset'] as Map));
    }
    await loadCapabilities();
    if(hasSource) await prepare();
  });
  void applyPreset(Json p) {
    settings.apply(Map<String,dynamic>.from(p['settings'] as Map));
    selectedPreset = p['name']?.toString();
    adjusted = false;
    if (!printers.any((x) => x['uri'] == settings.printer)) {
      settings.printer = ''; settings.driver = {};
    }
  }
  Future<void> loadCapabilities() async {
    capabilities = {}; info = {};
    if (settings.printer.isEmpty || api == null) return;
    final q = {'uri': settings.printer};
    final a = await api!.get('/api/printer-options', q);
    final b = await api!.get('/api/printer-info', q);
    if (!mounted) return;
    setState(() {capabilities = Map<String,dynamic>.from(a as Map); info = Map<String,dynamic>.from(b as Map);});
  }
  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom,
      allowedExtensions: ['pdf','doc','docx','xls','xlsx','ppt','pptx','ofd','txt','jpg','jpeg','png']);
    if (r != null && r.files.single.path != null) await open(r.files.single.path!,r.files.single.name);
  }
  Future<void> open(String file, String title) async {
    if (busy) return;
    setState(() {textMode=false; path=file; name=title; pdf=null; uncertain=false; tab=0;});
    await run(prepare);
  }
  Future<void> prepare() async {
    if (textMode) {
      if (!hasSource) return;
      if (api == null) { setState(() => tab=2); return; }
      if (quickText.text.length > 100000) throw const FormatException('文字不能超过 100000 个字符');
      final paperChoice=settings.driver['pageSize'];
      final paper=paperChoice is Map && paperChoice['widthMM']!=null && paperChoice['heightMM']!=null
        ? 'custom:${paperChoice['widthMM']}x${paperChoice['heightMM']}' : settings.paper;
      final bytes=await api!.convertText(quickText.text, {'paper_size':paper,'orientation':settings.orientation,'print_scaling':settings.scaling});
      if(mounted) setState(()=>pdf=bytes);
      return;
    }
    if (path == null) return;
    final f = File(path!);
    if (await f.length() > 64*1024*1024) throw const FormatException('文件超过 64 MB');
    final Uint8List bytes;
    if (name!.toLowerCase().endsWith('.pdf')) {
      bytes = await f.readAsBytes();
    } else {
      if (api == null) {setState(() => tab=2); return;}
      final paperChoice = settings.driver['pageSize'];
      final conversionPaper = paperChoice is Map && paperChoice['widthMM'] != null && paperChoice['heightMM'] != null
        ? 'custom:${paperChoice['widthMM']}x${paperChoice['heightMM']}' : settings.paper;
      bytes = await api!.convert(path!,name!,{'paper_size':conversionPaper,
        'orientation':settings.orientation,'print_scaling':settings.scaling,
        'borderless':(paperChoice is Map && paperChoice['borderless']==true).toString()});
    }
    if(mounted) setState(() => pdf=bytes);
  }
  Future<void> change(VoidCallback update) => run(() async {
    setState(() {update(); adjusted=true; pdf=null;});
    await prepare();
  });
  Future<void> submit() => run(() async {
    if (api == null || pdf == null || settings.printer.isEmpty) return;
    if (settings.range.isNotEmpty && !RegExp(r'^\d+(-\d+)?(,\d+(-\d+)?)*$').hasMatch(settings.range)) {
      throw const FormatException('页码格式示例：1-3,5');
    }
    final result = await api!.printPdf(pdf!, '${name!.replaceFirst(RegExp(r'\.[^.]+$'),'')}.pdf', settings.form());
    if(mounted) setState(() {message='已提交打印任务 ${result['jobId'] ?? ''}，不代表已出纸'; uncertain=true;});
  },printing:true);
  Future<void> history() => run(() async {
    if(api==null) return;
    final list = CupsApi.items(await api!.get('/api/print-records'),'records');
    if(mounted) setState(() => records=list);
  });
  Future<void> savePreset() async {
    final c=TextEditingController();
    final n=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('保存打印方案'),content:TextField(controller:c,decoration:const InputDecoration(labelText:'方案名称')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('保存'))]));
    c.dispose();
    if(n==null || n.isEmpty || api==null) return;
    await run(() async {
      await api!.dio.post('/api/print-presets',data:{'name':n,'settings':settings.snapshot()});
      presets=CupsApi.items(await api!.get('/api/print-presets'),'presets');
      selectedPreset=n; adjusted=false;
    });
  }
  Widget select(String label,String value,Map<String,String> choices,ValueChanged<String> onChange) {
    final options={...choices};
    if(!options.containsKey(value)) options[value]='当前：$value';
    return Padding(padding:const EdgeInsets.symmetric(vertical:4),child:DropdownButtonFormField<String>(
      key: ValueKey('$label:$value'), initialValue:value, isExpanded:true, decoration:InputDecoration(labelText:label),
      items:options.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))).toList(),
      onChanged:busy?null:(v){if(v!=null) onChange(v);}));
  }
  Widget driverChoice(String label,String group,String listKey) {
    final raw=capabilities[listKey];
    if(raw is! List || raw.isEmpty) return const SizedBox.shrink();
    final list=raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
    String id(Map e)=>'${e['attribute']}:${e['value']}';
    final current=settings.driver[group];
    return select(label,current is Map?id(current):'',{'':'打印机默认',for(final e in list) id(e):e['label']?.toString()??id(e)},(v)=>change((){
      if(v.isEmpty){settings.driver.remove(group);}else{settings.driver[group]=list.firstWhere((e)=>id(e)==v);}
    }));
  }
  Widget panel(List<Widget> children, {String? title, Widget? trailing}) => Container(
    padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xffe5eae7))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if(title!=null) ...[Row(children:[Expanded(child:Text(title,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600))),if(trailing!=null) trailing]),const SizedBox(height:12)],
      ...children
    ]));
  String get printerLabel {
    for(final p in printers) {
      if(p['uri']==settings.printer) {
        final description=p['info']?.toString()??'';
        return description.isEmpty?p['name'].toString():description;
      }
    }
    return '未选择打印机';
  }
  String get statusLabel {
    if(api==null) return '未连接服务';
    switch(info['state']?.toString().toLowerCase()) {
      case 'idle': return '空闲';
      case 'processing': return '打印中';
      case 'stopped': return '已停止';
      default: return '已连接服务 · 设备状态待确认';
    }
  }
  String get summary {
    final paper=settings.driver['pageSize'];
    final size=paper is Map ? (paper['label']??settings.paper).toString():settings.paper;
    final sides=settings.sides=='one-sided'?'单面':settings.sides=='two-sided-long-edge'?'长边双面':'短边双面';
    return '$size · ${settings.color?'彩色':'黑白'} · $sides · ${settings.copies} 份';
  }
  Widget devicePanel() => panel([
    Row(children:[
      Container(width:48,height:48,decoration:BoxDecoration(color:const Color(0xffe7efea),borderRadius:BorderRadius.circular(14)),
        child:const Icon(Icons.print_outlined,color:Color(0xff365f53))),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(printerLabel,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
        const SizedBox(height:5), Text(statusLabel,style:const TextStyle(fontSize:12,color:Color(0xff64736d)))
      ])),
      IconButton(tooltip:api==null?'配置连接':'刷新设备',onPressed:busy?null:()=>api==null?setState(()=>tab=2):run(loadCapabilities),icon:Icon(api==null?Icons.chevron_right:Icons.refresh))
    ]),
    if(api!=null) ...[const SizedBox(height:12),
      select('打印机',settings.printer,{'':'请选择打印机',for(final p in printers) p['uri'].toString():p['info']?.toString().isNotEmpty==true?p['info'].toString():p['name'].toString()},(v)=>run(() async {
        setState(() {settings.printer=v;settings.driver={};adjusted=true;pdf=null;});
        await loadCapabilities(); await prepare();
      }))]
  ]);
  Widget presetPanel() => panel([
    if(presets.isEmpty) const Text('暂无打印方案，可将当前设置保存为新方案。',style:TextStyle(color:Color(0xff64736d))),
    Wrap(spacing:8,runSpacing:4,children:[
      for(final p in presets) ChoiceChip(label:Text(p['name'].toString()),selected:selectedPreset==p['name'],onSelected:busy?null:(_)=>run(() async{
        setState(() {applyPreset(p);pdf=null;}); await loadCapabilities();await prepare();
      })),
      ChoiceChip(label:const Text('自定义'),selected:selectedPreset==null,onSelected:busy?null:(_)=>setState((){selectedPreset=null;advanced=true;adjusted=true;}))
    ]),
    const SizedBox(height:8),Text(summary,style:const TextStyle(color:Color(0xff64736d),fontSize:13)),
    Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:busy||api==null||settings.printer.isEmpty?null:savePreset,icon:const Icon(Icons.add,size:18),label:const Text('保存方案')))
  ],title:adjusted?'打印方案 · 已调整':'打印方案');
  Widget printSettings() => panel([
    if(capabilities['paperSizes'] is List && (capabilities['paperSizes'] as List).isNotEmpty)
      driverChoice('纸张尺寸','pageSize','paperSizes')
    else select('纸张尺寸',settings.paper,{'A4':'A4','A5':'A5','A3':'A3','Letter':'Letter'},(v)=>change(()=>settings.paper=v)),
    if(capabilities['mediaTypes'] is List && (capabilities['mediaTypes'] as List).isNotEmpty)
      driverChoice('纸张类型','mediaType','mediaTypes')
    else select('纸张类型',settings.media,{'plain':'普通纸','photo':'照片纸','auto':'自动'},(v)=>change(()=>settings.media=v)),
    const SizedBox(height:12),
    const Text('色彩模式',style:TextStyle(fontWeight:FontWeight.w500)),
    const SizedBox(height:8),
    SegmentedButton<bool>(segments:const [
      ButtonSegment(value:false,label:Text('黑白'),icon:Icon(Icons.tonality)),
      ButtonSegment(value:true,label:Text('彩色'),icon:Icon(Icons.palette_outlined))
    ],selected:{settings.color},onSelectionChanged:busy?null:(v)=>setState((){settings.color=v.first;adjusted=true;})),
    const SizedBox(height:12),
    select('单双面',settings.sides,{'one-sided':'单面','two-sided-long-edge':'双面 · 长边翻转','two-sided-short-edge':'双面 · 短边翻转'},(v)=>setState((){settings.sides=v;adjusted=true;})),
    Row(children:[const Expanded(child:Text('打印份数')),IconButton.filledTonal(onPressed:busy||settings.copies<=1?null:()=>setState((){settings.copies--;adjusted=true;}),icon:const Icon(Icons.remove)),SizedBox(width:42,child:Text('${settings.copies}',textAlign:TextAlign.center)),IconButton.filledTonal(onPressed:busy||settings.copies>=99?null:()=>setState((){settings.copies++;adjusted=true;}),icon:const Icon(Icons.add))]),
    const Divider(height:24),
    ListTile(contentPadding:EdgeInsets.zero,title:const Text('更多打印设置'),trailing:Icon(advanced?Icons.expand_less:Icons.expand_more),onTap:busy?null:()=>setState(()=>advanced=!advanced)),
    if(advanced) ...[
      driverChoice('打印质量','quality','qualities'),
      select('方向',settings.orientation,{'auto':'自动','portrait':'纵向','landscape':'横向'},(v)=>change(()=>settings.orientation=v)),
      select('缩放',settings.scaling,{'auto':'自动','fit':'适应页面','none':'实际大小','fill':'填充页面'},(v)=>change(()=>settings.scaling=v)),
      select('每张页数',settings.numberUp.toString(),{for(final i in [1,2,4,6,9,16]) '$i':'$i'},(v)=>setState((){settings.numberUp=int.parse(v);adjusted=true;})),
      TextFormField(key:ValueKey(selectedPreset),initialValue:settings.range,enabled:!busy,decoration:const InputDecoration(labelText:'页码范围（留空为全部）',hintText:'1-3,5'),onChanged:(v)=>settings.range=v.trim()),
    ]
  ],title:'打印设置');
  Widget modeSelector() => Padding(padding:const EdgeInsets.only(bottom:12),child:SegmentedButton<bool>(
    segments:const [
      ButtonSegment(value:false,label:Text('文件打印'),icon:Icon(Icons.description_outlined)),
      ButtonSegment(value:true,label:Text('文字速印'),icon:Icon(Icons.edit_note)),
    ],selected:{textMode},onSelectionChanged:busy||uncertain?null:(v)=>switchMode(v.first)));
  Widget textPanel(double height) => panel([
    TextField(controller:quickText,enabled:!busy&&!uncertain,minLines:6,maxLines:12,maxLength:100000,
      keyboardType:TextInputType.multiline,textInputAction:TextInputAction.newline,
      decoration:const InputDecoration(hintText:'输入或粘贴需要打印的文字…',alignLabelWithHint:true),
      onChanged:textChanged),
    Row(children:[
      TextButton.icon(onPressed:busy||uncertain?null:pasteText,icon:const Icon(Icons.content_paste),label:const Text('粘贴')),
      TextButton(onPressed:busy||uncertain||quickText.text.isEmpty?null:(){quickText.clear();textChanged('');},child:const Text('清空')),
      const Spacer(),
      FilledButton(onPressed:busy||uncertain||!hasSource?null:()=>run(prepare),child:Text(api==null?'配置连接':'生成预览')),
    ]),
    if(pdf!=null) ...[
      const SizedBox(height:12),
      SizedBox(height:height,child:ClipRRect(borderRadius:BorderRadius.circular(12),child:PdfViewer.data(pdf!,sourceName:'quick-text-${identityHashCode(pdf)}',key:ValueKey(pdf)))),
      const SizedBox(height:8),
      const Text('文字由 CUPS Web 排版，打印使用当前预览 PDF。',style:TextStyle(fontSize:12,color:Color(0xff64736d))),
    ]
  ],title:'文字速印');
  Widget sourcePanel(double height) => textMode?textPanel(height):previewPanel(height);
  Widget previewPanel(double height) => panel([
    if(name==null) ...[
      const SizedBox(height:24),const Icon(Icons.description_outlined,size:48,color:Color(0xff6f9184)),
      const SizedBox(height:12),const Text('选择需要打印的文件',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
      const SizedBox(height:8),const Text('PDF、Word、表格、图片等\n也可从微信或文件管理器直接打开',textAlign:TextAlign.center,style:TextStyle(color:Color(0xff64736d),height:1.6)),
      const SizedBox(height:20),
    ] else ...[
      Text(name!,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:15)),
      const SizedBox(height:12),
      if(pdf!=null) SizedBox(height:height,child:ClipRRect(borderRadius:BorderRadius.circular(12),child:PdfViewer.data(pdf!,sourceName:'${name ?? "document"}-${identityHashCode(pdf)}',key:ValueKey(pdf)))),
      if(pdf==null && api!=null) TextButton(onPressed:busy?null:()=>run(prepare),child:const Text('重新预览')),
      if(pdf!=null) const Padding(padding:EdgeInsets.only(top:8),child:Text('原始文档预览，最终版式以打印设置为准',style:TextStyle(fontSize:12,color:Color(0xff64736d)))),
      const SizedBox(height:12),
    ],
    FilledButton.tonalIcon(onPressed:busy?null:pick,icon:const Icon(Icons.upload_file_outlined),label:Text(name==null?'选择文件':'更换文件'))
  ],title:name==null?null:'文档预览');
  Widget controls() => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    devicePanel(),if(api!=null) ...[presetPanel(),printSettings()],
    if(uncertain) OutlinedButton(onPressed:busy?null:()=>setState(()=>uncertain=false),child:const Text('已核对，允许再次打印')),
  ]);
  Widget document() => LayoutBuilder(builder:(context, constraints){
    if(constraints.maxWidth>=800 && (name!=null || textMode)) {
      return Padding(padding:const EdgeInsets.all(20),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(flex:6,child:ListView(children:[modeSelector(),sourcePanel((constraints.maxHeight-140).clamp(260.0,720.0).toDouble())])),
        const SizedBox(width:16),Expanded(flex:5,child:ListView(children:[controls()]))
      ]));
    }
    return ListView(padding:const EdgeInsets.fromLTRB(16,8,16,20),children:[
      modeSelector(),
      if(!textMode && name==null) ...[devicePanel(),previewPanel(360),if(api!=null) presetPanel()]
      else ...[sourcePanel(360),controls()]
    ]);
  });
  Widget historyPage() => RefreshIndicator(onRefresh:history,child:ListView(
    physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
      Row(children:[const Expanded(child:Text('打印记录',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600))),IconButton(onPressed:busy?null:history,icon:const Icon(Icons.refresh))]),
      if(records.isEmpty) panel([const Padding(padding:EdgeInsets.symmetric(vertical:28),child:Text('暂无记录，下拉刷新',textAlign:TextAlign.center))]),
      for(final r in records) panel([Row(children:[
        const Icon(Icons.description_outlined,color:Color(0xff426d60)),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(r['filename']?.toString()??'文档',style:const TextStyle(fontWeight:FontWeight.w600)),
          const SizedBox(height:5),Text('任务 ${r['jobId']??''} · ${r['status']??'未知'}',style:const TextStyle(color:Color(0xff64736d),fontSize:13)),
          if(r['createdAt']!=null) Text(r['createdAt'].toString(),style:const TextStyle(fontSize:12,color:Color(0xff64736d))),
        ])),
        if(r['pages']!=null) Text('${r['pages']} 页')
      ])])
    ]));
  Widget settingsPage() => ListView(padding:const EdgeInsets.all(16),children:[
    panel([
      TextField(controller:address,enabled:!busy,decoration:const InputDecoration(labelText:'HTTPS 服务地址',hintText:'https://printer.example.com')),
      const SizedBox(height:12),
      TextField(controller:token,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'API Key')),
      const SizedBox(height:16),FilledButton(onPressed:busy?null:connect,child:const Text('验证并保存连接'))
    ],title:'服务连接'),
    panel([ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.lock_outline),title:const Text('清除本机连接'),subtitle:const Text('删除设备中保存的访问凭证'),onTap:busy?null:()async{
      await store.deleteAll();if(mounted)setState((){api=null;token.clear();printers=[];presets=[];records=[];pdf=null;info={};capabilities={};settings.printer='';selectedPreset=null;});
    })],title:'安全'),
    panel([Row(children:[SvgPicture.asset('assets/logo.svg',width:48,height:48),const SizedBox(width:12),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('轻印 · Printer',style:TextStyle(fontWeight:FontWeight.w600)),Text('V0.3.0 · 自托管打印客户端',style:TextStyle(fontSize:12,color:Color(0xff64736d)))
    ]))])],title:'关于')
  ]);
  @override
  Widget build(BuildContext context) {
    final wide=MediaQuery.sizeOf(context).width>=800;
    final destinations=const [
      NavigationDestination(icon:Icon(Icons.print_outlined),selectedIcon:Icon(Icons.print),label:'打印'),
      NavigationDestination(icon:Icon(Icons.history),label:'记录'),
      NavigationDestination(icon:Icon(Icons.settings_outlined),label:'设置')];
    void navigate(int v){if(busy)return;setState(()=>tab=v);if(v==1)history();}
    final content=Column(children:[
      if(busy) const LinearProgressIndicator(minHeight:2),
      if(message.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(16,8,16,0),child:Material(color:const Color(0xffe7efea),borderRadius:BorderRadius.circular(12),child:ListTile(dense:true,title:Text(message),trailing:IconButton(onPressed:()=>setState(()=>message=''),icon:const Icon(Icons.close,size:18))))),
      Expanded(child:Center(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:tab==0?1280:760),child:tab==0?document():tab==1?historyPage():settingsPage()))),
      if(tab==0 && hasSource) Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(20,12,20,12),child:Row(children:[
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('打印参数',style:TextStyle(fontSize:12,color:Color(0xff64736d))),Text(summary,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:13))])),
        const SizedBox(width:12),FilledButton.icon(onPressed:busy||uncertain||api==null||pdf==null||settings.printer.isEmpty?null:submit,icon:const Icon(Icons.print_outlined),label:const Text('确认打印'))
      ]))
    ]);
    return Scaffold(
      appBar:AppBar(title:Row(children:[SvgPicture.asset('assets/logo.svg',width:34,height:34),const SizedBox(width:10),const Text('轻印',style:TextStyle(fontWeight:FontWeight.w700,letterSpacing:1))])),
      body:SafeArea(child:wide?Row(children:[
        NavigationRail(backgroundColor:Colors.white,selectedIndex:tab,onDestinationSelected:navigate,labelType:NavigationRailLabelType.all,
          destinations:const [NavigationRailDestination(icon:Icon(Icons.print_outlined),label:Text('打印')),NavigationRailDestination(icon:Icon(Icons.history),label:Text('记录')),NavigationRailDestination(icon:Icon(Icons.settings_outlined),label:Text('设置'))]),
        Expanded(child:content)
      ]):content),
      bottomNavigationBar:wide?null:NavigationBar(selectedIndex:tab,onDestinationSelected:navigate,destinations:destinations),
    );
  }
  @override
  void dispose(){channel.setMethodCallHandler(null);address.dispose();token.dispose();quickText.dispose();super.dispose();}
}
