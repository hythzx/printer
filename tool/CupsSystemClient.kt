package net.hythzx.printer

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.File
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.UUID
import javax.net.ssl.HttpsURLConnection

internal fun digest(s:String)=MessageDigest.getInstance("SHA-256").digest(s.toByteArray(Charsets.UTF_8)).joinToString(""){"%02x".format(it.toInt() and 255)}
internal fun printerKey(c:PrintConnection,uri:String)=digest(c.url+"\n"+uri)
internal fun accountKey(c:PrintConnection)=digest(c.url+"\n"+c.token)
internal fun JSONArray.objects()=(0 until length()).mapNotNull{optJSONObject(it)}
internal fun jobNumber(value:String):Int? {
    val n=value.toIntOrNull()?:Regex("^ipps?://[^/]+/jobs/([0-9]+)$",RegexOption.IGNORE_CASE).matchEntire(value)?.groupValues?.get(1)?.toIntOrNull()
    return n?.takeIf{it>0}
}
internal class CupsSystemClient(private val config:PrintConnection) {
    private fun connection(path:String,method:String):HttpsURLConnection {
        val c=URL(config.url+path).openConnection() as HttpsURLConnection
        c.requestMethod=method;c.instanceFollowRedirects=false;c.connectTimeout=15000;c.readTimeout=30000
        c.setRequestProperty("Authorization","Bearer "+config.token)
        return c
    }
    private fun response(c:HttpsURLConnection):Any {
        val code=c.responseCode
        check(code in 200..299){"CUPS HTTP "+code}
        val bytes=c.inputStream.use{input->
            val output=java.io.ByteArrayOutputStream()
            val buffer=ByteArray(8192)
            var size=0
            while(true){val n=input.read(buffer);if(n<0)break;size+=n;check(size<=4*1024*1024);output.write(buffer,0,n)}
            output.toByteArray()
        }
        return JSONTokener(String(bytes,Charsets.UTF_8)).nextValue()
    }
    private fun get(path:String):Any {
        val c=connection(path,"GET")
        try{return response(c)}finally{c.disconnect()}
    }
    private fun array(value:Any,key:String):JSONArray = when(value){
        is JSONArray->value
        is JSONObject->value.getJSONArray(key)
        JSONObject.NULL->JSONArray()
        else->error("Invalid response")
    }
    fun printers()=array(get("/api/printers"),"printers").objects()
    fun info(uri:String)=get("/api/printer-info?uri="+URLEncoder.encode(uri,"UTF-8")) as JSONObject
    fun options(uri:String)=get("/api/printer-options?uri="+URLEncoder.encode(uri,"UTF-8")) as JSONObject
    fun activeJobs()=array(get("/api/cups-jobs"),"jobs").objects()
    fun cancel(uri:String,id:Int){
        val c=connection("/api/cups-jobs/cancel","POST")
        try{
            val bytes=JSONObject().put("printerUri",uri).put("jobId",id).toString().toByteArray(Charsets.UTF_8)
            c.doOutput=true;c.setRequestProperty("Content-Type","application/json");c.setFixedLengthStreamingMode(bytes.size)
            c.outputStream.use{it.write(bytes)}
            check((response(c) as JSONObject).optBoolean("ok"))
        }finally{c.disconnect()}
    }
    // No retries or redirects: a timeout after bytes are sent is an uncertain submission.
    fun submit(file:File,fields:Map<String,String>,filename:String):String {
        val boundary="Printer-"+UUID.randomUUID()
        val header=buildString{
            for((key,value) in fields){
                append("--$boundary\r\nContent-Disposition: form-data; name=\"$key\"\r\n\r\n$value\r\n")
            }
            append("--$boundary\r\nContent-Disposition: form-data; name=\"file\"; filename=\"$filename\"\r\nContent-Type: application/pdf\r\n\r\n")
        }.toByteArray(Charsets.UTF_8)
        val tail="\r\n--$boundary--\r\n".toByteArray(Charsets.UTF_8)
        val c=connection("/api/print","POST")
        try{
            c.readTimeout=180000;c.doOutput=true
            c.setRequestProperty("Content-Type","multipart/form-data; boundary=$boundary")
            c.setFixedLengthStreamingMode(header.size.toLong()+file.length()+tail.size)
            c.outputStream.use{out->out.write(header);file.inputStream().use{it.copyTo(out)};out.write(tail)}
            val result=response(c) as JSONObject
            check(result.optBoolean("ok"))
            return result.optString("jobId")
        }finally{c.disconnect()}
    }
}
