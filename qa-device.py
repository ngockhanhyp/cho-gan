import subprocess as sp,time,re,xml.etree.ElementTree as ET,io
from PIL import Image,ImageChops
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
def crop():
 data=sp.check_output(['adb','exec-out','screencap','-p'])
 return Image.open(io.BytesIO(data)).convert('RGB').crop((80,330,1000,890)).resize((150,90))
def diff(a,b):
 return round(sum(1 for px in ImageChops.difference(a,b).getdata() if max(px)>12)/135,1)
def home(term):
 launch()
 nodes=check('home',term,'Thử lại','Khám phá Passy')
 if not find(nodes,term):
  sh('input swipe 520 1550 520 995 550')
  time.sleep(2)
  nodes=tree()
 return tap(nodes,term)
launch()
n=check('welcome','Bỏ qua','Tiếp theo')
if tap(n,'Bỏ qua'):time.sleep(6)
n=check('feed','Bản đồ','Ký gửi tại Passy','Quyên góp','Thử lại','Về chúng tôi')
def health(tag):
 proc=bool(sh('pidof com.passy.app').strip())
 log=sh('logcat -d -t 4000')
 reasons=re.findall(r'reason=\d+\s*\([A-Z_ ]+\)',sh('dumpsys activity exit-info com.passy.app'))
 print('HEALTH',tag,proc,reasons[:2],[s for s in ['Fatal signal','FATAL EXCEPTION','OutOfMemoryError','ANR in com.passy','ERR_NAME_NOT_RESOLVED','ERR_CONNECTION','WebGL','Goong map unavailable','SIGSEGV','SIGABRT','renderer process','Render process','lmkd: Kill','crashpad','net::ERR','E/flutter','E flutter','chromium: [ERROR'] if s in log],flush=True)
 return proc
for attempt in range(2):
 if attempt:
  launch()
  n=tree()
 sh('logcat -c')
 if tap(n,'Bản đồ'):
  time.sleep(6)
  health('map-6s')
  if not attempt:check('early','OpenStreetMap','Goong','Google')
  time.sleep(18)
  if health('map-24s'):
   a=crop()
   time.sleep(3)
   b=crop()
   if health('before-swipe'):
    sh('input swipe 810 650 320 710 700')
    time.sleep(5)
    if health('after-swipe'):
     print('MAP % changed at rest / after pan',diff(a,b),diff(b,crop()))
     check('pan','Tìm trong khu vực này','OpenStreetMap','Goong','Google')
  time.sleep(6)
  health('end')
if home('Quyên góp'):
 time.sleep(12)
 check('donate','Quyên góp','Đăng ký','Hành trình','ERR_')
 sh('input swipe 520 1700 520 650 650')
 time.sleep(6)
 check('donate-scroll','Đăng ký','Hành trình','Đội ngũ','ERR_','Đăng ký quyên góp')
if home('Câu chuyện Passy'):
 time.sleep(10)
 check('story','Về chúng tôi','Passy','ERR_')
 sh('input swipe 520 1700 520 650 650')
 time.sleep(6)
 check('story-scroll','Về chúng tôi','Passy','ERR_','Hành trình','Đội ngũ','Chợ')
