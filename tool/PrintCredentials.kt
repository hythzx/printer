package net.hythzx.printer

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.net.URI
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal data class PrintConnection(val url:String,val token:String)
internal object PrintCredentials {
    private const val alias="printer-system-connection-v1"
    private fun prefs(c:Context)=c.getSharedPreferences("system_print_credentials",Context.MODE_PRIVATE)
    private fun key():SecretKey {
        val ks=KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
        (ks.getKey(alias,null) as? SecretKey)?.let{return it}
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply{
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    @Synchronized fun save(c:Context,url:String,token:String){
        val base=url.trim().trimEnd('/')
        val uri=URI(base)
        require((uri.scheme.equals("https",ignoreCase=true) || uri.scheme.equals("http",ignoreCase=true)) && uri.host!=null && uri.userInfo==null && uri.query==null && uri.fragment==null && token.isNotBlank())
        require(!token.contains('\r')&&!token.contains('\n'))
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key())
        val encrypted=cipher.doFinal(JSONObject().put("url",base).put("token",token.trim()).toString().toByteArray(Charsets.UTF_8))
        check(prefs(c).edit().putString("iv",Base64.encodeToString(cipher.iv,Base64.NO_WRAP))
            .putString("data",Base64.encodeToString(encrypted,Base64.NO_WRAP)).commit())
    }
    @Synchronized fun read(c:Context):PrintConnection? {
        val p=prefs(c)
        val data=p.getString("data",null)?:return null
        val iv=p.getString("iv",null)?:return null
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,Base64.decode(iv,Base64.NO_WRAP)))
        val j=JSONObject(String(cipher.doFinal(Base64.decode(data,Base64.NO_WRAP)),Charsets.UTF_8))
        return PrintConnection(j.getString("url"),j.getString("token"))
    }
    @Synchronized fun clear(c:Context){check(prefs(c).edit().clear().commit())}
}
