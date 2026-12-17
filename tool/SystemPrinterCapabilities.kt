package net.hythzx.printer

import android.print.PrintAttributes
import android.print.PrinterCapabilitiesInfo
import android.print.PrinterId
import org.json.JSONObject
import kotlin.math.roundToInt

internal data class SystemPaper(val id:String,val label:String,val width:Int,val height:Int,val driver:JSONObject)
internal data class SystemCaps(val papers:List<SystemPaper>,val color:Int,val duplex:Int,val dpiX:Int,val dpiY:Int,val margins:PrintAttributes.Margins) {
    fun build(id:PrinterId):PrinterCapabilitiesInfo {
        val b=PrinterCapabilitiesInfo.Builder(id).setMinMargins(margins)
        papers.forEachIndexed{i,p->b.addMediaSize(PrintAttributes.MediaSize(p.id,p.label,p.width,p.height),i==0)}
        b.addResolution(PrintAttributes.Resolution("pdf","PDF",dpiX,dpiY),true)
        b.setColorModes(color,if(color and PrintAttributes.COLOR_MODE_MONOCHROME!=0) PrintAttributes.COLOR_MODE_MONOCHROME else PrintAttributes.COLOR_MODE_COLOR)
        b.setDuplexModes(duplex,when {
            duplex and PrintAttributes.DUPLEX_MODE_NONE!=0 -> PrintAttributes.DUPLEX_MODE_NONE
            duplex and PrintAttributes.DUPLEX_MODE_LONG_EDGE!=0 -> PrintAttributes.DUPLEX_MODE_LONG_EDGE
            else -> PrintAttributes.DUPLEX_MODE_SHORT_EDGE
        })
        return b.build()
    }
    companion object {
        fun parse(info:JSONObject,options:JSONObject):SystemCaps? {
            val attrs=info.optJSONObject("attributes")?:JSONObject()
            val defaults=options.optJSONObject("defaults")?:JSONObject()
            val def=defaults.optJSONObject("pageSize")
            val raw=options.optJSONArray("paperSizes")?.objects().orEmpty()
            val papers=raw.mapNotNull{p->
                val w=p.optDouble("widthMM");val h=p.optDouble("heightMM")
                if(!w.isFinite()||!h.isFinite()||w<20||h<20||w>1200||h>1200||p.optBoolean("borderless"))return@mapNotNull null
                val key=p.optString("attribute");val value=p.optString("value")
                if(key.isBlank()||value.isBlank())return@mapNotNull null
                SystemPaper(digest(key+":"+value).take(24),p.optString("label",value),(w*1000/25.4).roundToInt(),(h*1000/25.4).roundToInt(),p)
            }.distinctBy{it.id}.sortedByDescending{it.driver.optString("value")==def?.optString("value")}
            if(papers.isEmpty())return null
            val modes=attrs.optString("print-color-mode-supported").lowercase().split(",").map{it.trim()}
            val colorSupported=attrs.optString("color-supported").lowercase()
            val color=when{
                modes.any{it=="color"}||colorSupported=="true" -> PrintAttributes.COLOR_MODE_COLOR or PrintAttributes.COLOR_MODE_MONOCHROME
                else -> PrintAttributes.COLOR_MODE_MONOCHROME
            }
            val sides=attrs.optString("sides-supported").lowercase()
            var duplex=PrintAttributes.DUPLEX_MODE_NONE
            if(sides.contains("two-sided-long-edge"))duplex=duplex or PrintAttributes.DUPLEX_MODE_LONG_EDGE
            if(sides.contains("two-sided-short-edge"))duplex=duplex or PrintAttributes.DUPLEX_MODE_SHORT_EDGE
            // Resolution is the PDF document rendering resolution, not a claim about hardware DPI.
            // A conservative minimum margin is used when the backend does not expose a paper margin.
            val margin=(5*1000/25.4).roundToInt()
            return SystemCaps(papers,color,duplex,300,300,PrintAttributes.Margins(margin,margin,margin,margin))
        }
    }
}
