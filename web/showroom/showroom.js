import { stops, pieces } from './tour-data.js';

const ui = Object.fromEntries(
  ['scene','markers','launch','start','toolbar','return-cover','current','plan','plan-room','plan-location','plan-toggle','reset','walk','stops','hint','items','detail','detail-title','detail-zone','detail-text']
    .map(id => [id, document.getElementById(id)])
);
const directions = {ArrowUp:'forward',ArrowDown:'back',ArrowLeft:'left',ArrowRight:'right',w:'forward',s:'back',a:'left',d:'right'};
const steps = {forward:[0,1],back:[0,-1],left:[-1,0],right:[1,0]};
let tour;
let pending = false;

function button(label, className, fn) {
  const el = document.createElement('button');
  el.type = 'button';
  el.textContent = label;
  el.className = className;
  el.addEventListener('click', fn);
  return el;
}

function showPiece(piece) {
  ui['detail-title'].textContent = piece.name;
  ui['detail-zone'].textContent = piece.zone;
  ui['detail-text'].textContent = piece.text;
  ui.detail.showModal();
}

const markers = pieces.map(piece => {
  const item = button(piece.name, 'item', () => showPiece(piece));
  const icon = document.createElement('span');
  icon.textContent = '↗';
  icon.setAttribute('aria-hidden','true');
  item.append(icon);
  ui.items.append(item);
  const marker = button('+','marker', () => showPiece(piece));
  marker.setAttribute('aria-label', 'Xem ' + piece.name);
  marker.hidden = true;
  ui.markers.append(marker);
  return marker;
});

const stopButtons = stops.map((stop, index) => {
  const select = () => {
    ui.plan.hidden = true;
    ui['plan-toggle'].setAttribute('aria-expanded','false');
    openTour(index);
  };
  const tab = button(stop.name, 'stop', select);
  const number = document.createElement('span');
  number.textContent = String(index+1).padStart(2,'0');
  number.setAttribute('aria-hidden','true');
  tab.prepend(number);
  const pin = button(String(index+1),'pin',select);
  pin.setAttribute('aria-label',stop.name);
  pin.style.left = ((stop.position[0]+2.5)/5*100)+'%';
  pin.style.top = ((stop.position[2]+4)/8*100)+'%';
  ui.stops.append(tab);
  ui['plan-room'].append(pin);
  return {tab,pin};
});

async function setupTour() {
  const [T, {buildRoom, walkable}] = await Promise.all([
    import('./vendor/three.module.min.js'), import('./room.js')
  ]);
  const renderer = new T.WebGLRenderer({antialias:true, powerPreference:'low-power'});
  const isCompact = matchMedia('(max-width:660px)').matches;
  renderer.setPixelRatio(Math.min(devicePixelRatio, isCompact ? 1.35 : 1.65));
  renderer.shadowMap.enabled = !isCompact;
  renderer.shadowMap.type = T.PCFSoftShadowMap;
  renderer.shadowMap.autoUpdate = false;
  renderer.shadowMap.needsUpdate = true;
  renderer.toneMapping = T.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.06;
  const scene = new T.Scene();
  scene.background = new T.Color(0xded2ba);
  buildRoom(scene, renderer.shadowMap.enabled);
  const camera = new T.PerspectiveCamera(60,1,.045,32);
  camera.rotation.order = 'YXZ';
  const rotation = new T.Euler(0,0,0,'YXZ');
  const projected = new T.Vector3();
  const pointer = new T.Vector2();
  const ray = new T.Raycaster();
  const ground = new T.Plane(new T.Vector3(0,1,0),0);
  const target = new T.Vector3();
  const markerPoints = pieces.map(piece => new T.Vector3(...piece.point));
  let width = 1, height = 1, yaw = 0, pitch = 0, frame = 0, drag, motion = 0;
  let walkHold = null, keyboard = new Set();
  const prefersReduced = matchMedia('(prefers-reduced-motion: reduce)');

  function render() {
    camera.rotation.set(pitch,yaw,0,'YXZ');
    renderer.render(scene,camera);
    ui['plan-location'].style.left = ((camera.position.x+2.5)/5*100)+'%';
    ui['plan-location'].style.top = ((camera.position.z+4)/8*100)+'%';
    markerPoints.forEach((point,i) => {
      projected.copy(point).project(camera);
      const visible = projected.z >= -1 && projected.z <= 1 &&
        Math.abs(projected.x) < .93 && Math.abs(projected.y) < .88;
      markers[i].hidden = !visible;
      if(visible) {
        markers[i].style.left = ((projected.x+1)*width/2)+'px';
        markers[i].style.top = ((1-projected.y)*height/2)+'px';
      }
    });
  }

  function requestRender() {
    if(frame) return;
    frame=requestAnimationFrame(() => {frame=0;render();});
  }

  function resize() {
    width=ui.scene.clientWidth;
    height=ui.scene.clientHeight;
    if(!width || !height) return;
    camera.aspect=width/height;
    camera.fov=camera.aspect < 1 ? 76 : 56;
    camera.updateProjectionMatrix();
    renderer.setSize(width,height,false);
    requestRender();
  }

  function unselectStop() {
    ui.current.textContent = 'Di chuyển tự do';
    stopButtons.forEach(({tab,pin})=>{
      tab.removeAttribute('aria-current');
      pin.setAttribute('aria-pressed','false');
    });
  }

  function move(dx, dz) {
    motion++;
    const x=camera.position.x+Math.cos(yaw)*dx-Math.sin(yaw)*dz;
    const z=camera.position.z-Math.sin(yaw)*dx-Math.cos(yaw)*dz;
    if(walkable(x,camera.position.z)) camera.position.x=x;
    if(walkable(camera.position.x,z)) camera.position.z=z;
    unselectStop();
    requestRender();
  }

  function go(index) {
    const stop = stops[index];
    motion++;
    camera.position.set(...stop.position);
    camera.lookAt(...stop.look);
    rotation.setFromQuaternion(camera.quaternion,'YXZ');
    yaw=rotation.y;
    pitch=rotation.x;
    ui.current.textContent=stop.name;
    stopButtons.forEach(({tab,pin},i)=>{
      if(i===index) tab.setAttribute('aria-current','true');
      else tab.removeAttribute('aria-current');
      pin.setAttribute('aria-pressed',String(i===index));
    });
    requestRender();
  }

  function floorClick(event) {
    const rect=ui.scene.getBoundingClientRect();
    pointer.set((event.clientX-rect.left)/width*2-1,-(event.clientY-rect.top)/height*2+1);
    ray.setFromCamera(pointer,camera);
    if(ray.ray.direction.y >= -.06 || !ray.ray.intersectPlane(ground,target)) return;
    const from=camera.position.clone();
    target.y=from.y;
    const distance=from.distanceTo(target);
    if(distance > 5 || distance < .12) return;
    const destination=target.clone();
    for(let d=.1;d<=distance+.1;d+=.1){
      projected.copy(from).lerp(destination,Math.min(1,d/distance));
      if(!walkable(projected.x,projected.z)) return;
    }
    unselectStop();
    const token=++motion;
    if(prefersReduced.matches){
      camera.position.copy(destination);
      requestRender();
      return;
    }
    const start=performance.now();
    const travel=now=>{
      if(token!==motion) return;
      const progress=Math.min((now-start)/Math.max(220, distance*190),1);
      camera.position.copy(from).lerp(destination,progress*(2-progress));
      requestRender();
      if(progress<1) requestAnimationFrame(travel);
    };
    requestAnimationFrame(travel);
  }

  ui.scene.addEventListener('pointerdown',event=>{
    if(event.button!==0 || drag) return;
    ui.scene.focus({preventScroll:true});
    motion++;
    drag={id:event.pointerId,x:event.clientX,y:event.clientY,travel:0};
    ui.scene.setPointerCapture(event.pointerId);
  });
  ui.scene.addEventListener('pointermove',event=>{
    if(drag?.id!==event.pointerId) return;
    const x=event.clientX-drag.x, y=event.clientY-drag.y;
    drag.travel+=Math.abs(x)+Math.abs(y);
    drag.x=event.clientX;drag.y=event.clientY;
    yaw-=x*.004;
    pitch=T.MathUtils.clamp(pitch-y*.004,-1.12,1.12);
    requestRender();
  });
  ui.scene.addEventListener('pointerup',event=>{
    if(drag?.id!==event.pointerId) return;
    if(drag.travel<6) floorClick(event);
    drag=null;
  });
  ui.scene.addEventListener('lostpointercapture',()=>{drag=null;});
  let moving=false;
  function continuouslyMove(){
    if(moving) return;
    moving=true;
    let previous=performance.now();
    const tick=now=>{
      if(!keyboard.size&&!walkHold){moving=false;return;}
      const keys=new Set(keyboard);
      if(walkHold) keys.add(walkHold);
      const [x,z]=[...keys].reduce(([dx,dz],key)=>[dx+steps[key][0],dz+steps[key][1]],[0,0]);
      const dt=Math.min(now-previous,38)/1000;
      previous=now;
      if(x || z){
        const m=1.3*dt/Math.hypot(x,z);
        move(x*m,z*m);
      }
      requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  }
  ui.scene.addEventListener('keydown',event=>{
    const key=directions[event.key];
    if(!key) return;
    event.preventDefault();
    keyboard.add(key);
    continuouslyMove();
  });
  window.addEventListener('keyup',event=>keyboard.delete(directions[event.key]));
  window.addEventListener('blur',()=>{keyboard.clear();walkHold=null;});
  ui.scene.addEventListener('blur',()=>keyboard.clear());
  for (const key of ui.walk.querySelectorAll('[data-move]')){
    key.addEventListener('pointerdown',event=>{
      key.setPointerCapture(event.pointerId);
      walkHold=key.dataset.move;
      continuouslyMove();
    });
    key.addEventListener('lostpointercapture',()=>{walkHold=null;});
    key.addEventListener('click',event=>{
      if(event.detail===0) {
        const [x,z]=steps[key.dataset.move];
        move(x*.23,z*.23);
      }
    });
  }
  renderer.domElement.setAttribute('aria-hidden','true');
  ui.scene.setAttribute('aria-label','Mô hình cửa hàng 3D. Kéo chuột hoặc chạm kéo để nhìn quanh. Dùng mũi tên để di chuyển.');
  renderer.domElement.addEventListener('webglcontextlost',()=>{
    ui.scene.hidden=true;
    ui.markers.hidden=true;
    ui.toolbar.hidden=true;
    ui.plan.hidden=true;
    ui.walk.hidden=true;
    ui.launch.hidden=false;
    ui.start.textContent='Tải lại để mở 3D';
    ui.hint.textContent='Đồ họa 3D bị gián đoạn. Bạn vẫn có thể xem phối cảnh và các món minh họa.';
    ui.start.onclick=()=>location.reload();
  },{once:true});
  ui.scene.append(renderer.domElement);
  new ResizeObserver(resize).observe(ui.scene);
  return {go,resize};
}

async function openTour(index) {
  if (pending || ui.start.disabled) return;
  if (!tour) {
    pending=true;
    ui.start.textContent='Đang mở cửa hàng…';
    try {
      tour=await setupTour();
    } catch(error) {
      console.warn('Passy 3D unavailable',error);
      ui.start.textContent='3D chưa khả dụng';
      ui.start.disabled=true;
      ui.hint.textContent='Trình duyệt chưa mở được WebGL. Bạn vẫn có thể xem phối cảnh và các món minh họa.';
      return;
    } finally {
      pending=false;
    }
  }
  ui.scene.hidden=false;
  ui.markers.hidden=false;
  ui.toolbar.hidden=false;
  ui.walk.hidden=false;
  ui.launch.hidden=true;
  tour.go(index);
  tour.resize();
  ui.scene.focus({preventScroll:true});
}
ui.start.addEventListener('click',()=>openTour(0));
ui['return-cover'].addEventListener('click',()=>{
  for(const id of ['scene','markers','toolbar','plan','walk']) ui[id].hidden=true;
  ui['plan-toggle'].setAttribute('aria-expanded','false');
  ui.launch.hidden=false;
  ui.start.innerHTML='<span aria-hidden="true">↗</span> Bắt đầu tham quan 3D';
  ui.start.focus({preventScroll:true});
});
ui.reset.addEventListener('click',()=>openTour(0));
ui['plan-toggle'].addEventListener('click',()=>{
  ui.plan.hidden=!ui.plan.hidden;
  ui['plan-toggle'].setAttribute('aria-expanded',String(!ui.plan.hidden));
});
