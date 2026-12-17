package net.hythzx.printer

import android.print.PrintAttributes
import android.print.PrinterId
import android.print.PrinterInfo
import android.printservice.PrintJob
import android.printservice.PrintService
import android.printservice.PrinterDiscoverySession
import android.os.Handler
import android.os.Looper
import java.io.File
import android.os.ParcelFileDescriptor
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class PrinterPrintService : PrintService() {
    private val main=Handler(Looper.getMainLooper())
    private val worker=Executors.newSingleThreadExecutor()
    private val discoveryWorker=Executors.newFixedThreadPool(2)
    private data class Task(val job:PrintJob,val canceled:AtomicBoolean=AtomicBoolean(false))
    private val tasks=mutableMapOf<String,Task>()
    // Persist the submission guard before network I/O. Never auto-resubmit an ambiguous job.
    private val journal get()=getSharedPreferences("system_print_submissions",MODE_PRIVATE)
    private data class Device(val uri:String,val label:String,val state:String,val caps:SystemCaps?)
    // Service-wide cache survives discovery-session recreation. Access only on main thread.
    private var cachedConnection:PrintConnection?=null
    private var cachedDevices=emptyMap<String,Device>()
    override fun onCreatePrinterDiscoverySession():PrinterDiscoverySession=Discovery()
    private inner class Discovery:PrinterDiscoverySession(){
        private var destroyed=false
        private var running=false
        private var inFlight=false
        private var refreshRequested=false
        private var pending:java.util.concurrent.Future<*>?=null
        private val tracked=mutableSetOf<PrinterId>()
        private var ids=emptySet<PrinterId>()
        private val refresh=Runnable{reload()}
        private fun schedule(delay:Long){
            main.removeCallbacks(refresh)
            if(!destroyed&&(running||tracked.isNotEmpty()))main.postDelayed(refresh,delay)
        }
        private fun publish(devices:Map<String,Device>,offline:Boolean=false){
            if(destroyed)return
            val printers=devices.map{(key,d)->
                val id=generatePrinterId(key)
                val capabilities=d.caps?.let{runCatching{it.build(id)}.getOrNull()}
                val status=when{
                    offline||capabilities==null||d.state=="stopped"->PrinterInfo.STATUS_UNAVAILABLE
                    d.state=="processing"->PrinterInfo.STATUS_BUSY
                    else->PrinterInfo.STATUS_IDLE
                }
                val b=PrinterInfo.Builder(id,d.label,status).setDescription("轻印 · CUPS Web")
                capabilities?.let{b.setCapabilities(it)}
                b.build()
            }
            val next=printers.map{it.id}.toSet()
            removePrinters((ids-next).toList())
            addPrinters(printers)
            ids=next
        }
        private fun reload(){
            if(destroyed)return
            if(inFlight){refreshRequested=true;return}
            main.removeCallbacks(refresh)
            val config=try{PrintCredentials.read(this@PrinterPrintService)}catch(e:Exception){
                android.util.Log.w("PrinterDiscovery","Cannot read connection: "+e.javaClass.simpleName)
                publish(emptyMap());schedule(5000);return
            }
            if(config!=cachedConnection){cachedConnection=config;cachedDevices=emptyMap();publish(emptyMap())}
            if(config==null){publish(emptyMap());schedule(5000);return}
            if(cachedDevices.isNotEmpty())publish(cachedDevices)
            val previous=cachedDevices
            inFlight=true
            pending=discoveryWorker.submit{
                val client=CupsSystemClient(config)
                val result=runCatching{
                    val listed=client.printers().mapNotNull{p->
                        val uri=p.optString("uri")
                        if(uri.isBlank())return@mapNotNull null
                        val key=printerKey(config,uri)
                        key to Device(uri,p.optString("info").ifBlank{p.optString("name",uri)},previous[key]?.state.orEmpty(),previous[key]?.caps)
                    }.toMap()
                    // Publish the queue list before potentially slow per-printer IPP queries.
                    main.post{
                        if(!destroyed&&cachedConnection==config&&runCatching{PrintCredentials.read(this@PrinterPrintService)}.getOrNull()==config){cachedDevices=listed;publish(listed)}
                    }
                    listed.mapValues{(_,d)->
                        val info=runCatching{client.info(d.uri)}.getOrNull()
                        val options=runCatching{client.options(d.uri)}.getOrNull()
                        val caps=if(options!=null)runCatching{SystemCaps.parse(info?:org.json.JSONObject(),options)}.getOrNull() else null
                        d.copy(state=info?.optString("state")?:d.state,caps=caps?:d.caps)
                    }
                }
                main.post{
                    inFlight=false
                    if(destroyed)return@post
                    val current=runCatching{PrintCredentials.read(this@PrinterPrintService)}.getOrNull()
                    if(current!=config){cachedConnection=null;cachedDevices=emptyMap();publish(emptyMap());reload();return@post}
                    val devices=result.getOrNull()
                    if(devices!=null){cachedDevices=devices;publish(devices)}
                    else{
                        android.util.Log.w("PrinterDiscovery","Queue refresh failed: "+result.exceptionOrNull()?.javaClass?.simpleName)
                        publish(cachedDevices,offline=true)
                    }
                    val again=refreshRequested
                    refreshRequested=false
                    schedule(if(again||devices==null)5000 else 30000)
                }
            }
        }
        override fun onStartPrinterDiscovery(priorityList:List<PrinterId>){running=true;reload()}
        override fun onStopPrinterDiscovery(){running=false;if(tracked.isEmpty())main.removeCallbacks(refresh)}
        override fun onValidatePrinters(printerIds:List<PrinterId>){reload()}
        override fun onStartPrinterStateTracking(printerId:PrinterId){tracked.add(printerId);reload()}
        override fun onStopPrinterStateTracking(printerId:PrinterId){tracked.remove(printerId);if(!running&&tracked.isEmpty())main.removeCallbacks(refresh)}
        override fun onDestroy(){destroyed=true;running=false;tracked.clear();main.removeCallbacks(refresh);pending?.cancel(true);pending=null}
    }
    override fun onPrintJobQueued(printJob:PrintJob){
        val id=printJob.id.toString()
        if(tasks.containsKey(id))return
        val state=journal.getString(id,null)
        if(state=="accepted"){printJob.start();printJob.complete();return}
        if(state=="sending"){printJob.fail("上次提交结果不确定，请核对打印记录，避免重复打印");return}
        val info=printJob.info
        val localId=info.printerId?.localId?:run{printJob.fail("未选择打印机");return}
        val attrs=info.attributes?:run{printJob.fail("缺少打印参数");return}
        val task=Task(printJob)
        tasks[id]=task
        if(!printJob.start()){tasks.remove(id);return}
        val descriptor=try{printJob.document.data}catch(e:Exception){null}
        if(descriptor==null){tasks.remove(id);printJob.fail("无法读取系统 PDF");return}
        worker.execute{
            var file:File?=null
            var submitted=false
            var client:CupsSystemClient?=null
            var uri:String?=null
            var remoteId:Int?=null
            var problem:String?=null
            try{
                ParcelFileDescriptor.AutoCloseInputStream(descriptor).use outer@{input->
                    if(task.canceled.get())return@outer
                    val config=PrintCredentials.read(this)?:error("请先在轻印配置服务连接")
                    val cups=CupsSystemClient(config);client=cups
                    val device=cups.printers().firstOrNull{printerKey(config,it.optString("uri"))==localId}?:error("打印机已失效，请重新选择")
                    val printer=device.getString("uri");uri=printer
                    val caps=SystemCaps.parse(cups.info(printer),cups.options(printer))?:error("无法获取打印机能力")
                    val media=attrs.mediaSize?:error("缺少纸张尺寸")
                    val paper=caps.papers.firstOrNull{it.id==media.id}?:error("纸张已失效，请重新选择")
                    val sides=when(attrs.duplexMode){
                        PrintAttributes.DUPLEX_MODE_LONG_EDGE->"two-sided-long-edge"
                        PrintAttributes.DUPLEX_MODE_SHORT_EDGE->"two-sided-short-edge"
                        else->"one-sided"
                    }
                    val color=attrs.colorMode==PrintAttributes.COLOR_MODE_COLOR
                    check(!color||(caps.color and PrintAttributes.COLOR_MODE_COLOR)!=0){"打印机不支持彩色"}
                    check(attrs.duplexMode==0||(caps.duplex and attrs.duplexMode)!=0){"打印机不支持所选双面模式"}
                    val target=File.createTempFile("system-print-",".pdf",cacheDir);file=target
                        target.outputStream().use{out->
                            val buffer=ByteArray(65536);var total=0L
                            while(true){
                                if(task.canceled.get())return@outer
                                val n=input.read(buffer);if(n<0)break
                                total+=n;check(total<=64L*1024*1024){"文件超过64 MB"};out.write(buffer,0,n)
                            }
                        }
                    if(task.canceled.get())return@outer
                    check(target.inputStream().use{String(ByteArray(5).also{header->java.io.DataInputStream(it).readFully(header)},Charsets.US_ASCII)}=="%PDF-"){"系统文档不是 PDF"}
                    val fields=mapOf("printer" to printer,"sides" to sides,"color" to color.toString(),
                        "copies" to info.copies.coerceAtLeast(1).toString(),"orientation" to "auto",
                        "print_scaling" to "none","number_up" to "1",
                        "driver_options" to org.json.JSONObject().put("pageSize",paper.driver).toString())
                    // System spooler already supplies the selected pages; do not apply ranges twice.
                    check(journal.edit().putString(id,"sending").commit()){"无法保存任务状态"}
                    submitted=true
                    val name="android-print-"+digest(id).take(12)+".pdf"
                    val result=cups.submit(target,fields,name)
                    remoteId=jobNumber(result)
                    check(journal.edit().putString(id,"accepted").commit())
                }
            }catch(e:Exception){
                problem=if(submitted)"提交结果不确定，请核对 cups-web 打印记录，勿直接重试" else (e.message?.takeIf{it.length<100}?: "无法提交系统打印")
            }finally{file?.delete()}
            var canceledRemote=false
            if(task.canceled.get()&&submitted&&remoteId!=null&&client!=null&&uri!=null){
                canceledRemote=runCatching{client!!.cancel(uri!!,remoteId!!);true}.getOrDefault(false)
            }
            main.post{
                tasks.remove(id)
                when{
                    canceledRemote||task.canceled.get()&&!submitted->printJob.cancel()
                    problem!=null->printJob.fail(problem)
                    task.canceled.get()->printJob.fail("任务可能已提交，无法确认取消，请检查 CUPS 队列")
                    else->printJob.complete()
                }
            }
        }
    }
    override fun onRequestCancelPrintJob(printJob:PrintJob){
        val task=tasks[printJob.id.toString()]
        if(task!=null)task.canceled.set(true) else printJob.cancel()
    }
    override fun onDestroy(){tasks.values.forEach{it.canceled.set(true)};worker.shutdown();discoveryWorker.shutdownNow();super.onDestroy()}
}
