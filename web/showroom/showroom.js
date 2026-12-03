import { stops, pieces } from './tour-data.js';

const ui = Object.fromEntries(
  ['scene','markers','launch','start','toolbar','return-cover','current','plan','plan-room','plan-location','plan-toggle','reset','walk','stops','hint','items','detail','detail-title','detail-zone','detail-text','detail-image']
    .map(id => [id, document.getElementById(id)])
);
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
  ui['detail-text','detail-image'].textContent = piece.text;
  ui['detail-image'].src='views/'+piece.image+'.webp';
  ui['detail-image'].alt=piece.name;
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
  const T = await import('./vendor/three.module.min.js');
  const renderer = new T.WebGLRenderer({antialias:false});
  renderer.setPixelRatio(Math.min(devicePixelRatio,2));
  const scene = new T.Scene();
  const camera = new T.PerspectiveCamera(64,1,.01,4);
  camera.rotation.order='YXZ';
  const material = new T.ShaderMaterial({
    uniforms:{panorama:{value:null}, time:{value:0}, curtain:{value:0}, windowU:{value:.35}, sunlightU:{value:.4}},
    side:T.BackSide,
    vertexShader:`varying vec3 direction;
      void main(){direction=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.0);}`,
    fragmentShader:`uniform sampler2D panorama;
      uniform float time, windowU, sunlightU, curtain;
      varying vec3 direction;
      void main(){vec3 d=normalize(direction);
        vec2 uv=vec2(0.5+atan(d.x,-d.z)/6.2831853,0.5+asin(clamp(d.y,-1.0,1.0))/3.14159265);
        // Only the exposed folds below the clothes on the rack can sway.
        float folds=smoothstep(.219,.232,uv.x)*(1.-smoothstep(.327,.339,uv.x));
        float hem=.302+.052*(uv.x-.219);
        float fabric=smoothstep(hem,hem+.014,uv.y)*(1.-smoothstep(.400,.436,uv.y));
        float breeze=curtain;
        float sway=folds*fabric*breeze;
        vec2 foldOffset=vec2(.00085*sin(uv.x*66.),.0004*sin(uv.x*48.));
        vec3 color=texture2D(panorama,uv+foldOffset*sway).rgb;
        // Modulate existing daylight on the curtain and sunlit floorboards.
        vec2 windowDist=(uv-vec2(windowU,.53))/vec2(.12,.13);
        vec2 floorDist=(uv-vec2(sunlightU,.30))/vec2(.26,.20);
        float lightMask=exp(-dot(windowDist,windowDist))+exp(-dot(floorDist,floorDist));
        float brightness=dot(color,vec3(.2126,.7152,.0722));
        float shadow=sin(uv.x*39.+uv.y*26.+time*.64)*sin(uv.x*17.-time*.39);
        float sun=sin(time*.49)+.6*sin(time*.77);
        color*=1.+min(lightMask,1.)*smoothstep(.40,.82,brightness)*(.032*sun+.021*shadow);
        gl_FragColor=vec4(color,1.);}`
  });
  scene.add(new T.Mesh(new T.SphereGeometry(2,64,40),material));
  const loader=new T.TextureLoader();
  let current=0,sequence=0,drag=null;
  function render(){
    if(!material.uniforms.panorama.value || ui.scene.hidden)return;
    renderer.render(scene,camera);
    pieces.forEach((piece,i)=>{
      const [u,v]=piece.uv[current];
      const azimuth=(u-.5)*2*Math.PI, elevation=(.5-v)*Math.PI;
      const d=new T.Vector3(Math.sin(azimuth)*Math.cos(elevation),Math.sin(elevation),-Math.cos(azimuth)*Math.cos(elevation)).project(camera);
      markers[i].hidden=d.z>1||Math.abs(d.x)>.9||Math.abs(d.y)>.85;
      markers[i].style.left=(50+50*d.x)+'%';
      markers[i].style.top=(50-50*d.y)+'%';
    });
  }
  const motionButton=document.getElementById('motion');
  const preference=matchMedia('(prefers-reduced-motion: reduce)');
  let motion=!preference.matches;
  let timer;
  let lastTurn=-Infinity;
  function updateMotion(){
    clearInterval(timer);
    lastTurn=-Infinity;
    material.uniforms.curtain.value=0;
    render();
    motionButton.setAttribute('aria-pressed',String(motion));
    motionButton.title=motion?'Dừng chuyển động trong phòng':'Bật chuyển động trong phòng';
    motionButton.setAttribute('aria-label',motionButton.title);
    if(motion && !document.hidden && !ui.scene.hidden){
      timer=setInterval(()=>{
        material.uniforms.time.value+=.04;
        const elapsed=(performance.now()-lastTurn)/1000;
        const phase=Math.min(elapsed/1.1,1);
        material.uniforms.curtain.value=phase<1 ? Math.sin(Math.PI*phase)**2 : 0;
        if(material.uniforms.panorama.value)renderer.render(scene,camera);
      },40);
    }
  }
  motionButton.onclick=()=>{motion=!motion;updateMotion();};
  preference.onchange=()=>{motion=!preference.matches;updateMotion();};
  document.addEventListener('visibilitychange',updateMotion);
  new MutationObserver(updateMotion).observe(ui.scene,{attributes:true,attributeFilter:['hidden']});
  function resize(){
    const w=ui.scene.clientWidth,h=ui.scene.clientHeight;
    if(!w||!h)return;
    renderer.setSize(w,h,false);camera.aspect=w/h;camera.updateProjectionMatrix();render();
  }
  async function go(index){
    const token=++sequence;
    ui.hint.textContent='Đang tải góc nhìn…';
    try{
      const hd=renderer.capabilities.maxTextureSize>=3548 && !navigator.connection?.saveData;
      const standard='views/'+index+'.webp';
      const texture=hd
        ? await loader.loadAsync('views/'+index+'-hd.webp').catch(()=>loader.loadAsync(standard))
        : await loader.loadAsync(standard);
      if(token!==sequence){texture.dispose();return;}
      texture.wrapS=T.RepeatWrapping;
      material.uniforms.panorama.value?.dispose();
      material.uniforms.panorama.value=texture;
      current=index;
      lastTurn=-Infinity;
      material.uniforms.curtain.value=0;
      material.uniforms.windowU.value=[.353,.275,.216,.168][index];
      material.uniforms.sunlightU.value=[.43,.38,.32,.26][index];
      const stop=stops[index];
      camera.lookAt(new T.Vector3(...stop.look).sub(new T.Vector3(...stop.position)));
      ui.current.textContent=stop.name;
      stopButtons.forEach(({tab,pin},i)=>{
        tab.setAttribute('aria-current',String(i===index));
        pin.setAttribute('aria-pressed',String(i===index));
      });
      ui['plan-location'].style.left=((stop.position[0]+2.5)*20)+'%';
      ui['plan-location'].style.top=((stop.position[2]+4)*12.5)+'%';
      ui.hint.textContent='Kéo để nhìn quanh 360°. Chọn một điểm dừng để đổi vị trí.';
      render();
    }catch{if(token===sequence)ui.hint.textContent='Chưa tải được ảnh. Chọn lại điểm dừng để thử lại.';}
  }
  function rotate(x,y){
    const now=performance.now();
    if(current===1 && motion && Math.hypot(x,y)>.004 && now-lastTurn>1350)lastTurn=now;
    camera.rotation.y+=x;camera.rotation.x=T.MathUtils.clamp(camera.rotation.x+y,-1.52,1.52);render();
  }
  ui.scene.onpointerdown=e=>{drag=[e.clientX,e.clientY];ui.scene.setPointerCapture(e.pointerId);};
  ui.scene.onpointermove=e=>{
    if(!drag)return;
    rotate((e.clientX-drag[0])*.004,(e.clientY-drag[1])*.004);
    drag=[e.clientX,e.clientY];
  };
  ui.scene.onlostpointercapture=()=>{drag=null;};
  ui.scene.onkeydown=e=>{
    const delta={ArrowLeft:[.1,0],ArrowRight:[-.1,0],ArrowUp:[0,.1],ArrowDown:[0,-.1]}[e.key];
    if(delta){e.preventDefault();rotate(...delta);}
  };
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
  ui.walk.hidden=true;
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
  ui.start.innerHTML='<span aria-hidden="true">↗</span> Tham quan 360°';
  ui.start.focus({preventScroll:true});
});
ui.reset.addEventListener('click',()=>openTour(0));
ui['plan-toggle'].addEventListener('click',()=>{
  ui.plan.hidden=!ui.plan.hidden;
  ui['plan-toggle'].setAttribute('aria-expanded',String(!ui.plan.hidden));
});
