package net.hythzx.printer

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pending: Uri? = null
    private var channel: MethodChannel? = null
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cacheDir.listFiles()?.filter { it.name.startsWith("incoming-") && System.currentTimeMillis()-it.lastModified()>86400000 }?.forEach { it.delete() }
        capture(intent)
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        capture(intent)
        channel?.invokeMethod("available", null)
    }
    @Suppress("DEPRECATION")
    private fun capture(intent: Intent?) {
        pending = when(intent?.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            else -> null
        }?.takeIf { it.scheme == "content" }
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger,"printer/files")
        channel!!.setMethodCallHandler { call, result ->
            if(call.method!="take") {result.notImplemented();return@setMethodCallHandler}
            val uri=pending
            pending=null
            if(uri==null){result.success(null);return@setMethodCallHandler}
            Thread {
                var target: File?=null
                try {
                    var name="document"
                    contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                        if(it.moveToFirst()) name=it.getString(0) ?: name
                    }
                    name=name.substringAfterLast('/').substringAfterLast('\\')
                    val suffix=name.substringAfterLast('.', "bin").take(12).replace(Regex("[^A-Za-z0-9]"),"")
                    val file=File.createTempFile("incoming-", ".$suffix",cacheDir)
                    target=file
                    contentResolver.openInputStream(uri)?.use { input ->
                        file.outputStream().use { output ->
                            val buffer=ByteArray(65536)
                            var total=0L
                            while(true){val count=input.read(buffer);if(count<0)break;total+=count
                                require(total<=64L*1024*1024){"File too large"};output.write(buffer,0,count)}
                        }
                    } ?: error("Cannot open file")
                    runOnUiThread {result.success(mapOf("path" to file.absolutePath,"name" to name))}
                } catch(e:Exception){target?.delete();runOnUiThread{result.error("FILE","Cannot import document",null)}}
            }.start()
        }
    }
}
