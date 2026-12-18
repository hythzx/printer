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
app.set(a('usesCleartextTraffic'),'true')
app.set(a('networkSecurityConfig'),'@xml/network_security_config')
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
service_name='net.hythzx.printer.PrinterPrintService'
for old in list(app.findall('service')):
    if old.get(a('name'))==service_name:
        app.remove(old)
service=ET.SubElement(app,'service',{a('name'):service_name,a('label'):'轻印打印服务',a('permission'):'android.permission.BIND_PRINT_SERVICE',a('exported'):'true'})
f=ET.SubElement(service,'intent-filter')
ET.SubElement(f,'action',{a('name'):'android.printservice.PrintService'})
ET.SubElement(service,'meta-data',{a('name'):'android.printservice',a('resource'):'@xml/print_service'})
xml_dir=Path('android/app/src/main/res/xml')
xml_dir.mkdir(parents=True,exist_ok=True)
# User-configured CUPS Web hosts are not known at build time. Keep platform TLS trust defaults.
network_config=ET.Element('network-security-config')
ET.SubElement(network_config,'base-config',{'cleartextTrafficPermitted':'true'})
ET.ElementTree(network_config).write(xml_dir/'network_security_config.xml',encoding='utf-8',xml_declaration=True)
ET.ElementTree(ET.Element('print-service',{a('settingsActivity'):'net.hythzx.printer.MainActivity'})).write(xml_dir/'print_service.xml',encoding='utf-8',xml_declaration=True)
root.write(p,encoding='utf-8',xml_declaration=True)
for source in Path('tool').glob('*.kt'):
    shutil.copyfile(source,Path('android/app/src/main/kotlin/net/hythzx/printer')/source.name)

# Render the checked-in SVG into the standard Android launcher densities.
for density, size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    target = Path(f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')
    subprocess.run(['rsvg-convert','-w',str(size),'-h',str(size),'-o',str(target),'assets/logo.svg'],check=True)
