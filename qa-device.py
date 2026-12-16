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
tap(tree(),'Bỏ qua')
time.sleep(5)
n=tree()
if find(n,'Ký gửi tại Passy'):
 sh('input swipe 530 1540 530 840 900')
 time.sleep(3)
 n=tree()
 capture('08-scrolled-home',n,'Ký gửi tại Passy')
 if tap(n,'Ký gửi tại Passy'):
  time.sleep(10)
  n=tree()
  capture('09-intake',n,'Đơn của tôi')
  sh('input swipe 500 1750 500 540 750')
  time.sleep(4)
  n=tree()
  capture('10-form',n,'Đơn của tôi')
  if not find(n,'Chọn ảnh'):tap(n,'Đăng ký ký gửi')
  else:sh('input swipe 500 1600 500 980 750')
  time.sleep(4)
  capture('11-form',tree(),'Đơn của tôi')
launch()
if tap(tree(),'Bản đồ'):
 time.sleep(13)
 sh('input swipe 820 890 300 920 850')
 time.sleep(4)
 n=tree()
 capture('12-pan',n,'Bản đồ')
