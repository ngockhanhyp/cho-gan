import subprocess as sp,time,re,xml.etree.ElementTree as ET,io
from PIL import Image
def sh(cmd):
 return sp.run(['adb','shell',cmd],capture_output=True,timeout=25).stdout.decode(errors='replace')
def tree():
 for _ in range(3):
  try:
   xml=sh('uiautomator dump /sdcard/view.xml >/dev/null && cat /sdcard/view.xml; rm -f /sdcard/view.xml')
   root=ET.fromstring(xml)
   if len(list(root.iter()))>4:return list(root.iter('node'))
  except Exception:pass
  time.sleep(1)
 return []
def label(n):return n.get('text','')+' '+n.get('content-desc','')
def find(nodes,term):
 for n in nodes:
  if term.lower() in label(n).lower():
   x,y,r,b=map(int,re.findall(r'\d+',n.get('bounds')))
   if r>x and b>y:return (x+r)//2,(y+b)//2
def check(title,*terms):
 nodes=tree()
 print('CHECK',title,'running',bool(sh('pidof com.passy.app').strip()),'nodes',len(nodes),'WebView',any('WebView' in n.get('class','') for n in nodes),{s:bool(find(nodes,s)) for s in terms},flush=True)
 return nodes
def tap(nodes,term):
 pos=find(nodes,term)
 if pos:sh('input tap %d %d'%pos)
 print('TAP',term,bool(pos),flush=True)
 return bool(pos)
def launch():
 sh('am force-stop com.passy.app; am start -n com.passy.app/.MainActivity')
 time.sleep(10)
def home(term):
 launch()
 nodes=check('home',term,'Thử lại','Khám phá Passy')
 if not find(nodes,term):
  sh('input swipe 520 1550 520 995 550')
  time.sleep(2)
  nodes=tree()
 return tap(nodes,term)
from pathlib import Path
Path('screens').mkdir(exist_ok=True)
def capture(name,nodes,term,limit=None):
 if not find(nodes,term) or 'com.passy.app' not in sh('dumpsys window | grep mCurrentFocus'):
  print('Skipped',name)
  return
 data=sp.check_output(['adb','exec-out','screencap','-p'])
 im=Image.open(io.BytesIO(data)).convert('RGB')
 if limit:im=im.crop((0,0,im.width,limit))
 im.save('screens/'+name+'.png')
 print('Saved',name,flush=True)
launch()
n=tree()
capture('01-welcome',n,'Bỏ qua')
tap(n,'Bỏ qua')
time.sleep(7)
n=tree()
capture('02-home',n,'Khám phá Passy')
if tap(n,'Bản đồ'):
 time.sleep(22)
 n=check('map','OpenStreetMap','Goong','Google','Toàn quốc')
 capture('03-map',n,'Bản đồ')
 sh('input swipe 810 650 320 710 700')
 time.sleep(5)
 n=tree()
 capture('03-map-pan',n,'Tìm trong khu vực này')
 if tap(n,'Toàn quốc'):
  time.sleep(3)
  capture('03-area',tree(),'Dùng vị trí hiện tại')
if home('Ký gửi tại Passy'):
 time.sleep(9)
 n=tree()
 capture('04-intake',n,'Đơn của tôi')
 if not tap(n,'Đăng ký ký gửi'):sh('input swipe 500 1750 500 540 750')
 time.sleep(5)
 capture('05-form',tree(),'Chọn ảnh')
for name,term,header in [('06-donation','Quyên góp','Quyên góp'),('07-story','Câu chuyện Passy','Về chúng tôi')]:
 if home(term):
  time.sleep(12)
  capture(name,tree(),header)
  sh('input swipe 520 1700 520 650 650')
  time.sleep(5)
  capture(name+'-scroll',tree(),header)
