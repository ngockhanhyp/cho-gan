import * as T from './vendor/three.module.min.js';
import { RoundedBoxGeometry } from './vendor/RoundedBoxGeometry.js';

// Floor areas occupied by furniture. Leave a continuous aisle between them.
const obstacles = [
  [-2.98, -2.06, -2.3, 3.52], [2.08, 3, -3.85, 2.95],
  [-.63, .68, .32, 1.55], [-.47, .47, 2.67, 3.23], [-2.82, -.17, -5, -4.24],
  [1.24, 2.85, -5, -3.94], [-2.9, -2.25, 3.62, 4.7],
];
export function walkable(x, z) {
  return Math.abs(x) < 2.8 && Math.abs(z) < 4.7 &&
    !obstacles.some(([left, right, near, far]) =>
      x > left - .18 && x < right + .18 && z > near - .18 && z < far + .18);
}

function texture(draw, width = 512, height = width) {
  const canvas = document.createElement('canvas');
  Object.assign(canvas, { width, height });
  draw(canvas.getContext('2d'), width, height);
  const image = new T.CanvasTexture(canvas);
  image.colorSpace = T.SRGBColorSpace;
  image.anisotropy = 4;
  return image;
}

function woodTexture() {
  const tones = ['#b3875e','#c29871','#c9a47a','#ad805b','#c59b73','#b38964'];
  let state = 29;
  const random = () => ((state = Math.imul(1664525, state) + 1013904223 | 0) >>> 0) / 4294967296;
  const image = texture((ctx,w,h) => {
    for (let row=0;row<12;row++) {
      const top = row*h/12;
      ctx.fillStyle = tones[row%tones.length];
      ctx.fillRect(0,top,w,h/12);
      ctx.fillStyle = '#4f342524';
      ctx.fillRect(0,top,w,1);
      ctx.fillRect((row*179)%w,top,1.5,h/12);
      for (let grain=0;grain<38;grain++) {
        ctx.fillStyle = random()>.48 ? '#fff4da28' : '#54311f25';
        ctx.fillRect(random()*w,top+random()*h/12,9+random()*130,.5+random()*.65);
      }
    }
  },1024);
  image.wrapS = image.wrapT = T.RepeatWrapping;
  image.repeat.set(2,3);
  return image;
}

export function buildRoom(scene, shadows) {
  const material = (color, props = {}) => new T.MeshStandardMaterial({color,roughness:.84,...props});
  const wall = material(0xe8dbbc), ceiling = material(0xe9e2d5), trim = material(0xac8b68);
  const oak = material(0xa8754c), ash = material(0xcaa276), walnut = material(0x66432d);
  const black = material(0x2b2520,{metalness:.38,roughness:.52});
  const brass = material(0x816747,{metalness:.45,roughness:.44});
  const linen = material(0xdcd1b9), cream = material(0xf3e8d1), olive = material(0x72734d);
  const orange = material(0xb25c38), leather = material(0x9f4c27), tile = material(0x67503e);
  const white = material(0xf2e1be), foliage = [0x3f5933,0x5f7041,0x344f32].map(c=>material(c));

  function add(geometry, mat, x,y,z, target=scene, cast=true) {
    const mesh = new T.Mesh(geometry,mat);
    mesh.position.set(x,y,z);
    mesh.castShadow = shadows && cast;
    mesh.receiveShadow = shadows;
    target.add(mesh);
    return mesh;
  }
  const box = (x,y,z,w,h,d,mat,target,cast) => add(new T.BoxGeometry(w,h,d),mat,x,y,z,target,cast);
  const rounded = (x,y,z,w,h,d,r,mat) => add(new RoundedBoxGeometry(w,h,d,3,r),mat,x,y,z);
  const sphere = (x,y,z,sx,sy,sz,mat,target) => {
    const mesh=add(new T.SphereGeometry(1,14,10),mat,x,y,z,target);
    mesh.scale.set(sx,sy,sz);
    return mesh;
  };
  const cyl = (x,y,z,r1,r2,h,mat,target) => add(new T.CylinderGeometry(r1,r2,h,20),mat,x,y,z,target);
  function rod(a,b,r,mat,target=scene) {
    const start=new T.Vector3(...a), end=new T.Vector3(...b);
    const midpoint=start.clone().lerp(end,.5);
    const mesh=cyl(midpoint.x,midpoint.y,midpoint.z,r,r,start.distanceTo(end),mat,target);
    mesh.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),end.sub(start).normalize());
    return mesh;
  }
  const floor = new T.PlaneGeometry(6,10);
  add(floor, material(0xf3e4d4,{map:woodTexture()}),0,0,0,scene,false).rotation.x=-Math.PI/2;
  box(-3.05,1.7,0,.10,3.4,10,wall,scene,false);
  box(3.05,1.7,0,.10,3.4,10,wall,scene,false);
  box(0,1.7,-5.05,6.2,3.4,.10,wall,scene,false);
  box(0,3.44,0,6,.1,10,ceiling,scene,false);
  for (const x of [-2.98,2.98]) box(x,.07,0,.035,.13,10,trim);
  box(0,.07,-4.98,6,.13,.035,trim);
  const glass = new T.MeshPhysicalMaterial({color:0xdde6d4,opacity:.17,transparent:true,roughness:.18,depthWrite:false});
  box(0,1.64,5,5.95,3.25,.04,glass,scene,false);
  for (const x of [-2.93,-1.05,1.05,2.93]) box(x,1.65,4.98,.065,3.3,.07,black);
  for (const y of [.055,2.64,3.30]) box(0,y,4.98,6,.055,.07,black);
  for (const x of [-.12,.12]) box(x,1.12,4.92,.03,.31,.055,brass);
  box(0,-.05,5.85,6,.08,1.7,material(0xa3a08d));

  const softShadow = texture((ctx,w,h)=>{
    const g=ctx.createRadialGradient(w/2,h/2,0,w/2,h/2,w/2);
    g.addColorStop(0,'#38231558');g.addColorStop(.55,'#38231525');g.addColorStop(1,'#38231500');
    ctx.fillStyle=g;ctx.fillRect(0,0,w,h);
  },128);
  function contact(x,z,w,d) {
    const mat=new T.MeshBasicMaterial({map:softShadow,transparent:true,depthWrite:false,polygonOffset:true,polygonOffsetFactor:-2});
    add(new T.PlaneGeometry(w,d),mat,x,.007,z,scene,false).rotation.x=-Math.PI/2;
  }

  // Clothing rail, hangers and differently cut secondhand garments.
  const rackX=-2.53;
  contact(rackX,.55,1.35,5.9);
  for (const z of [-1.92,3.27]) {
    rod([rackX,.05,z],[rackX,1.98,z],.018,brass);
    box(rackX,.045,z,.75,.055,.12,black);
  }
  rod([rackX,1.98,-1.92],[rackX,1.98,3.27],.022,brass);
  const cloth = [0x74816d,0xc2a484,0x9f603d,0xc0b9a7,0x666b75,0xd2c9b5,0x8d7565,0x685144,0x85816b].map(c=>material(c));
  for(let i=0;i<16;i++){
    const group=new T.Group();
    group.position.set(rackX,1.88,2.95-i*.30);
    group.rotation.y=.54+Math.sin(i*1.84)*.33;
    scene.add(group);
    rod([-.25,-.11,0],[0,.02,0],.009,oak,group);
    rod([0,.02,0],[.25,-.11,0],.009,oak,group);
    rod([0,.01,0],[0,.105,0],.007,brass,group);
    const shape=new T.Shape();
    const sleeve=i%3===0 ? -.56 : -.36;
    shape.moveTo(-.09,-.045);shape.quadraticCurveTo(0,-.11,.09,-.045);
    shape.lineTo(.24,-.11);shape.lineTo(.34,sleeve);shape.lineTo(.24,sleeve-.04);
    shape.lineTo(.18,-.28);shape.lineTo(.175,-.69-(i%4)*.055);
    shape.quadraticCurveTo(0,-.74-(i%4)*.055,-.175,-.69-(i%4)*.055);
    shape.lineTo(-.18,-.28);shape.lineTo(-.24,sleeve-.04);shape.lineTo(-.34,sleeve);
    shape.lineTo(-.24,-.11);shape.closePath();
    add(new T.ExtrudeGeometry(shape,{depth:.027,bevelEnabled:true,bevelSize:.012,bevelThickness:.009,bevelSegments:2}),cloth[i%cloth.length],0,0,0,group);
    if(i%3===0) {
      rod([0,-.11,.046],[.01,-.69,.046],.009,cloth[(i+1)%cloth.length],group);
      box(-.085,-.30,.045,.105,.105,.014,cloth[i%cloth.length],group);
    }
  }
  box(-2.83,2.31,.58,.26,.055,5.1,ash);
  for(let i=0;i<5;i++) box(-2.82,2.355,2.7-i*.89,.23,.045,.37,linen);

  // Display table with a leather bag that can be inspected from the tour.
  contact(.02,.94,1.57,1.65);
  box(.02,.79,.94,1.24,.075,1.10,ash);
  for(const x of [-.50,.54]) for(const z of [.49,1.39]) box(x,.39,z,.055,.76,.055,oak);
  box(.02,.31,.94,1.11,.042,.96,ash);
  rounded(.04,.999,.94,.37,.30,.17,.045,leather);
  sphere(.04,1.005,1.02,.191,.14,.029,leather);
  box(.04,.99,1.054,.016,.205,.013,brass);
  const handle = add(new T.TorusGeometry(.110,.012,10,28,Math.PI),leather,.04,1.145,.955);
  handle.scale.y=.79;
  for(let i=0;i<3;i++) box(-.33,.85+i*.039,.83,.31,.032,.36,cloth[i+1]);

  contact(0,2.95,1.18,.84);
  rounded(0,.34,2.95,.94,.33,.57,.15,linen);
  for (const x of [-.32,.32]) for (const z of [2.79,3.11])
    cyl(x,.085,z,.036,.027,.17,walnut);

  // Homeware wall, lighting, books and ceramics.
  contact(2.54,-.86,1.02,3.7);
  box(2.56,.435,-.86,.76,.69,2.77,walnut);
  box(2.56,.81,-.86,.82,.058,2.88,oak);
  for(const z of [-1.96,-1.10,-.24,.37]) {
    box(2.167,.43,z,.03,.51,.57,oak);
    box(2.14,.535,z,.025,.026,.105,brass);
  }
  for(const z of [-2.03,.3]) for(const x of [2.26,2.84]) box(x,.072,z,.045,.16,.045,walnut);
  cyl(2.32,.86,-.97,.16,.18,.06,brass);
  cyl(2.32,1.06,-.97,.028,.055,.37,brass);
  cyl(2.32,1.34,-.97,.14,.265,.27,material(0xe9d8ad,{emissive:0xd6a566,emissiveIntensity:.26}));
  for(let i=0;i<5;i++) box(2.47,.861+i*.036,-1.83,.27,.033,.39,cloth[i+2]);
  cyl(2.55,.99,.19,.11,.07,.32,olive);
  sphere(2.54,.958,.19,.13,.13,.13,olive);
  for(const y of [1.67,2.29]){
    box(2.74,y,-1.31,.47,.045,2.42,ash);
    for(const z of [-2.39,-.2]) rod([2.79,y-.24,z],[2.56,y,z],.013,black);
    for(let i=0;i<5;i++) box(2.74,y+.14,-1.96+i*.075,.18,.23,.058,cloth[i]);
    cyl(2.72,y+.145,-.62,.082,.105,.24,cream);
    sphere(2.76,y+.12,-1.12,.10,.09,.1,orange);
  }
  contact(2.58,2.12,.85,1.5);
  rounded(2.57,.49,2.08,.67,.20,.79,.075,olive);
  rounded(2.83,.83,2.08,.19,.67,.82,.08,olive);
  for(const z of [1.70,2.46]) box(2.54,.66,z,.67,.15,.13,olive);
  for(const x of [2.34,2.78]) for(const z of [1.77,2.38]) box(x,.19,z,.06,.37,.06,oak);

  // Photo backdrop and a separate checkout counter.
  const sign = texture((ctx,w,h)=>{
    ctx.fillStyle='#bd4a27';ctx.font='bold 160px system-ui';
    ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText('passy✱',w/2,h*.36);
    ctx.fillStyle='#654d3d';ctx.font='34px system-ui';
    ctx.fillText('Món đồ bạn từng yêu,',w/2,h*.74);
    ctx.fillText('có người đang cần.',w/2,h*.87);
  },1024,400);
  add(new T.PlaneGeometry(2.6,1.02),new T.MeshBasicMaterial({map:sign,transparent:true,depthWrite:false}),-1.37,2.09,-4.987,scene,false);
  contact(-1.48,-4.68,2.55,.8);
  box(-1.48,.50,-4.68,2.12,.08,.43,oak);
  for(const x of [-2.38,-.57]) box(x,.24,-4.68,.10,.49,.34,walnut);
  box(-1.43,.27,-4.68,1.83,.05,.06,walnut);
  box(2.05,.54,-4.46,1.62,1.04,.72,orange);
  box(2.05,1.075,-4.46,1.72,.055,.79,ash);
  for(let i=0;i<26;i++) box(1.26+i*.062,.537,-4.087,.023,1.02,.017,oak);
  box(2.43,1.106,-4.42,.34,.014,.23,tile);
  box(2.43,1.20,-4.50,.34,.21,.025,black).rotation.x=-.30;

  function plant(x,z) {
    cyl(x,.22,z,.23,.16,.44,material(0xaa7250));
    cyl(x,.445,z,.218,.218,.014,tile);
    for(let i=0;i<12;i++){
      const angle=i*2.4, height=.72+(i%5)*.13, reach=.16+(i%4)*.065;
      const bx=x+Math.cos(angle)*reach,bz=z+Math.sin(angle)*reach;
      rod([x,.42,z],[bx,height,bz],.009,foliage[i%3]);
      const leaf=sphere(bx,height,bz,.085,.026,.158,foliage[i%3]);
      leaf.rotation.set(.55,angle,.23);
    }
  }
  plant(-2.58,4.18);
  plant(2.62,-3.22);

  const sky = new T.HemisphereLight(0xfff2da,0xa2836d,2.25);
  scene.add(sky);
  const daylight = new T.DirectionalLight(0xffedcb,1.5);
  daylight.position.set(-2.5,3.12,5.65);
  daylight.target.position.set(.5,.35,-2.8);
  daylight.castShadow=shadows;
  daylight.shadow.mapSize.set(1024,1024);
  Object.assign(daylight.shadow.camera,{left:-4.8,right:4.8,top:5,bottom:-4.7,near:.25,far:17});
  daylight.shadow.radius=2;
  daylight.shadow.bias=-.0005;
  daylight.shadow.normalBias=.035;
  scene.add(daylight,daylight.target);
  for(const x of [-1.6,1.6]){
    box(x,3.30,.2,.048,.035,7.2,black);
    for(const z of [-2.95,0,3.14]){
      cyl(x,3.15,z,.078,.078,.19,black);
      cyl(x,3.044,z,.062,.063,.025,white);
      const light=new T.SpotLight(0xffe3b1,25,7,.64,.78,2);
      light.position.set(x,3.025,z);
      light.target.position.set(x*1.3,.62,z-.55);
      scene.add(light,light.target);
    }
  }
}
