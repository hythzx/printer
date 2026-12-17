from pathlib import Path
import xml.etree.ElementTree as ET
import shutil
import subprocess
ns='http://schemas.android.com/apk/res/android'
ET.register_namespace('android',ns)
a=lambda k:f'{{{ns}}}{k}'
p=Path('android/app/src/main/AndroidManifest.xml')
root=ET.parse(p)
m=root.getroot()
if not any(x.get(a('name'))=='android.permission.INTERNET' for x in m.findall('uses-permission')):
    ET.SubElement(m,'uses-permission',{a('name'):'android.permission.INTERNET'})
app=m.find('application')
app.set(a('label'),'轻印')
app.set(a('allowBackup'),'false')
app.set(a('usesCleartextTraffic'),'false')
activity=app.find('activity')
activity.set(a('launchMode'),'singleTask')
for f in list(activity.findall('intent-filter')):
    if any(x.get(a('name')) in ['android.intent.action.SEND','android.intent.action.VIEW'] for x in f.findall('action')):
        activity.remove(f)
for action in ['SEND','VIEW']:
    f=ET.SubElement(activity,'intent-filter')
    ET.SubElement(f,'action',{a('name'):'android.intent.action.'+action})
    ET.SubElement(f,'category',{a('name'):'android.intent.category.DEFAULT'})
    for mime in ['application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','application/ofd','image/jpeg','image/png','text/plain']:
        ET.SubElement(f,'data',{a('mimeType'):mime})
root.write(p,encoding='utf-8',xml_declaration=True)
shutil.copyfile('tool/MainActivity.kt','android/app/src/main/kotlin/net/hythzx/printer/MainActivity.kt')

# Render the checked-in SVG into the standard Android launcher densities.
for density, size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    target = Path(f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')
    subprocess.run(['rsvg-convert','-w',str(size),'-h',str(size),'-o',str(target),'assets/logo.svg'],check=True)
