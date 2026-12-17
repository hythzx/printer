import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';
import 'api.dart';
import 'settings.dart';

void main() => runApp(const PrinterApp());
class PrinterApp extends StatelessWidget {
  const PrinterApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Printer', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff187c65), useMaterial3: true),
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
    if(path != null) await prepare();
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
    setState(() {path=file; name=title; pdf=null; uncertain=false; tab=0;});
    await run(prepare);
  }
  Future<void> prepare() async {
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
      key: ValueKey('$label:$value'), initialValue:value, isExpanded:true, decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()),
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
  Widget printSettings() => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    select('打印机',settings.printer,{'':'请选择打印机',for(final p in printers) p['uri'].toString():p['info']?.toString().isNotEmpty==true?p['info'].toString():p['name'].toString()},(v)=>run(() async {
      setState(() {settings.printer=v;settings.driver={};adjusted=true;pdf=null;});
      await loadCapabilities(); await prepare();
    })),
    if(info.isNotEmpty) Text('设备状态：${info['state'] ?? '未知'}'),
    const SizedBox(height:12),Text('打印方案${adjusted?' · 已调整':''}',style:Theme.of(context).textTheme.titleMedium),
    Wrap(spacing:8,children:[for(final p in presets) ChoiceChip(label:Text(p['name'].toString()),selected:selectedPreset==p['name'],onSelected:busy?null:(_)=>run(() async{
      setState(() {applyPreset(p);pdf=null;}); await loadCapabilities();await prepare();
    }))]),
    if(capabilities['paperSizes'] is List && (capabilities['paperSizes'] as List).isNotEmpty)
      driverChoice('纸张尺寸','pageSize','paperSizes')
    else select('纸张尺寸',settings.paper,{'A4':'A4','A5':'A5','A3':'A3','Letter':'Letter'},(v)=>change(()=>settings.paper=v)),
    if(capabilities['mediaTypes'] is List && (capabilities['mediaTypes'] as List).isNotEmpty)
      driverChoice('纸张类型','mediaType','mediaTypes')
    else select('纸张类型',settings.media,{'plain':'普通纸','photo':'照片纸','auto':'自动'},(v)=>change(()=>settings.media=v)),
    driverChoice('打印质量','quality','qualities'),
    select('单双面',settings.sides,{'one-sided':'单面','two-sided-long-edge':'双面 · 长边翻转','two-sided-short-edge':'双面 · 短边翻转'},(v)=>setState((){settings.sides=v;adjusted=true;})),
    select('色彩',settings.color?'color':'mono',{'color':'彩色','mono':'黑白'},(v)=>setState((){settings.color=v=='color';adjusted=true;})),
    select('方向',settings.orientation,{'auto':'自动','portrait':'纵向','landscape':'横向'},(v)=>change(()=>settings.orientation=v)),
    select('缩放',settings.scaling,{'auto':'自动','fit':'适应页面','none':'实际大小','fill':'填充页面'},(v)=>change(()=>settings.scaling=v)),
    select('每张页数',settings.numberUp.toString(),{for(final i in [1,2,4,6,9,16]) '$i':'$i'},(v)=>setState((){settings.numberUp=int.parse(v);adjusted=true;})),
    TextFormField(key:ValueKey(selectedPreset),initialValue:settings.range,enabled:!busy,decoration:const InputDecoration(labelText:'页码范围（留空为全部）',hintText:'1-3,5'),onChanged:(v)=>settings.range=v.trim()),
    Row(children:[const Expanded(child:Text('打印份数')),IconButton(onPressed:busy||settings.copies<=1?null:()=>setState(()=>settings.copies--),icon:const Icon(Icons.remove)),Text('${settings.copies}'),IconButton(onPressed:busy||settings.copies>=99?null:()=>setState(()=>settings.copies++),icon:const Icon(Icons.add))]),
    OutlinedButton(onPressed:busy||api==null||settings.printer.isEmpty?null:savePreset,child:const Text('保存为新方案')),
  ]);
  Widget document() => ListView(padding:const EdgeInsets.all(16),children:[
    FilledButton.tonalIcon(onPressed:busy?null:pick,icon:const Icon(Icons.upload_file),label:const Text('选择文档或图片')),
    if(name!=null) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(name!,style:Theme.of(context).textTheme.titleMedium)),
    if(pdf!=null) SizedBox(height:360,child:ClipRRect(borderRadius:BorderRadius.circular(12),child:PdfViewer.data(pdf!,sourceName:'${name ?? "document"}-${identityHashCode(pdf)}',key:ValueKey(pdf)))),
    if(path!=null && pdf==null && api!=null) TextButton(onPressed:busy?null:()=>run(prepare),child:const Text('重新预览')),
    if(api==null) const Text('请先在设置中连接 CUPS Web') else printSettings(),
    if(uncertain) OutlinedButton(onPressed:busy?null:()=>setState(()=>uncertain=false),child:const Text('已核对，允许再次打印')),
  ]);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:const Text('Printer'),actions:[IconButton(onPressed:busy?null:()=>setState(()=>tab=2),icon:const Icon(Icons.settings_outlined))]),
    body:SafeArea(child:Column(children:[
      if(busy) const LinearProgressIndicator(),
      if(message.isNotEmpty) Padding(padding:const EdgeInsets.all(12),child:Text(message)),
      Expanded(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:tab==0?document():tab==1?
        ListView(children:[TextButton(onPressed:busy?null:history,child:const Text('刷新记录')),for(final r in records) ListTile(title:Text(r['filename']?.toString()??'文档'),subtitle:Text('任务 ${r['jobId']??''} · ${r['status']??''}'))]):
        ListView(padding:const EdgeInsets.all(20),children:[
          TextField(controller:address,enabled:!busy,decoration:const InputDecoration(labelText:'HTTPS 服务地址',hintText:'https://printer.example.com')),
          TextField(controller:token,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'API Key')),
          const SizedBox(height:20),FilledButton(onPressed:busy?null:connect,child:const Text('验证并保存连接')),
          TextButton(onPressed:busy?null:()async{await store.deleteAll();if(mounted)setState((){api=null;token.clear();printers=[];presets=[];records=[];pdf=null;});},child:const Text('清除本机连接')),
        ])))),
      if(tab==0 && path!=null) Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:760,child:FilledButton.icon(onPressed:busy||uncertain||api==null||pdf==null||settings.printer.isEmpty?null:submit,icon:const Icon(Icons.print),label:const Text('确认打印')))),
    ])),
    bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v){if(busy)return;setState(()=>tab=v);if(v==1)history();},destinations:const [
      NavigationDestination(icon:Icon(Icons.print_outlined),label:'打印'),
      NavigationDestination(icon:Icon(Icons.history),label:'记录'),
      NavigationDestination(icon:Icon(Icons.settings_outlined),label:'设置')]),
  );
  @override
  void dispose(){channel.setMethodCallHandler(null);address.dispose();token.dispose();super.dispose();}
}
