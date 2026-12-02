import * as T from './vendor/three.module.min.js';
import { RoundedBoxGeometry } from './vendor/RoundedBoxGeometry.js';

// Floor areas occupied by furniture. Leave a continuous aisle between them.
const obstacles = [
  [-2.48,-1.67,.55,3.35], [-2.48,-1.85,-3.45,-.6],
  [1.43,2.05,-3.47,-2.85], [-.68,.1,-.65,.12],
];
export function walkable(x, z) {
  return Math.abs(x) < 2.30 && Math.abs(z) < 3.78 &&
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
  const grain = texture((ctx,w,h)=>{
    const data=ctx.createImageData(w,h);
    let seed=17;
    for(let i=0;i<data.data.length;i+=4){
      seed=(Math.imul(seed,1664525)+1013904223)>>>0;
      data.data.fill(90+(seed>>>25),i,i+3);
      data.data[i+3]=255;
    }
    ctx.putImageData(data,0,0);
  },256);
  grain.colorSpace=T.NoColorSpace;
  grain.wrapS=grain.wrapT=T.RepeatWrapping;
  grain.repeat.set(12,9);
  wall.color.set(0xf4efe7);wall.bumpMap=grain;wall.bumpScale=.0017;
  leather.bumpMap=grain;leather.bumpScale=.0008;
  oak.map=woodTexture();oak.color.set(0xeed4b1);
  add(new T.PlaneGeometry(5,8),material(0xe9d6bc,{map:woodTexture()}),0,0,0,scene,false).rotation.x=-Math.PI/2;
  box(2.54,1.5,0,.08,3,8,wall);
  for(const z of [-4.04,4.04]) box(0,1.5,z,5.1,3,.08,wall);
  box(0,3.05,0,5,.1,8,ceiling);
  for(const z of [-2.95,2.95]) box(-2.54,1.5,z,.08,3,2.1,wall);
  box(-2.54,.32,0,.08,.64,3.8,wall);
  box(-2.54,2.87,0,.08,.26,3.8,wall);
  box(-2.56,1.69,0,.02,2.1,3.8,new T.MeshBasicMaterial({color:0xfff9ee}));
  const drape=new T.PlaneGeometry(3.9,2.5,160,10);
  const v=drape.attributes.position;
  for(let i=0;i<v.count;i++)v.setZ(i,.046*Math.sin(v.getX(i)*30+v.getY(i)*.18));
  drape.computeVertexNormals();
  add(drape,material(0xfff9ef,{side:T.DoubleSide,transparent:true,opacity:.79}),-2.43,1.45,0,scene,false).rotation.y=Math.PI/2;
  box(0,1.07,3.985,.94,2.14,.04,oak);
  sphere(.33,1.03,3.94,.035,.03,.032,brass);
  for(const x of [-2.485,2.485]) box(x,.05,0,.03,.10,8,cream);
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
  const rackX=-2.08;
  contact(rackX,1.94,1,2.95);
  for (const z of [.65,3.27]) {
    rod([rackX,.05,z],[rackX,1.98,z],.018,brass);
    box(rackX,.045,z,.75,.055,.12,black);
  }
  rod([rackX,1.98,.65],[rackX,1.98,3.27],.022,brass);
  const cloth = [0x74816d,0xc2a484,0x9f603d,0xc0b9a7,0x666b75,0xd2c9b5,0x8d7565,0x685144,0x85816b].map(c=>material(c));
  for(let i=0;i<11;i++){
    const group=new T.Group();
    group.position.set(rackX,1.88,3.04-i*.21);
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
  for(const z of [-3.35,-2,-.65]) box(-2.16,.46,z,.58,.92,.035,oak);
  for(const y of [.09,.5,.91]) box(-2.16,y,-2,.60,.04,2.75,oak);
  for(let i=0;i<6;i++) rounded(-2.15,.55+i%3*.064,-1.2-Math.floor(i/3)*.55,.43,.06,.37,.021,cloth[i]);
  cyl(1.75,.77,-3.2,.27,.25,.065,oak);
  for(const dx of [-.15,.15]) for(const dz of [-.14,.14])
    rod([1.75+dx*1.4,.02,-3.2+dz*1.4],[1.75+dx,.75,-3.2+dz],.022,oak);
  contact(1.75,-3.2,.85,.85);
  rounded(1.75,.999,-3.2,.37,.30,.17,.045,leather);
  sphere(1.75,1.005,-3.12,.191,.14,.029,leather);
  box(1.75,.99,-3.086,.016,.205,.013,brass);
  const handle = add(new T.TorusGeometry(.110,.012,10,28,Math.PI),leather,1.75,1.145,-3.185);
  handle.scale.y=.79;

  for(let i=0;i<3;i++){const a=i*Math.PI*2/3;rod([-.3+.39*Math.cos(a),.025,-.3+.39*Math.sin(a)],[-.3,.65,-.3],.013,black);}
  rod([-.3,.4,-.3],[-.3,1.46,-.3],.015,black);
  rounded(-.3,1.52,-.3,.085,.17,.022,.009,black);
  const sign = texture((ctx,w,h)=>{
    ctx.fillStyle='#bd4a27';ctx.font='bold 160px system-ui';
    ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText('passy',w/2,h*.36);
    ctx.fillStyle='#654d3d';ctx.font='34px system-ui';
  },1024,400);
  add(new T.PlaneGeometry(1.7,.67),new T.MeshBasicMaterial({map:sign,transparent:true}),0,1.94,-3.99,scene,false);
  const sky = new T.HemisphereLight(0xfff2da,0xa2836d,2.25);
  scene.add(sky);
  const daylight = new T.DirectionalLight(0xffedcb,1.5);
  daylight.position.set(-2.45,2.55,.7);
  daylight.target.position.set(.5,.35,-2.8);
  daylight.castShadow=shadows;
  daylight.shadow.mapSize.set(1024,1024);
  Object.assign(daylight.shadow.camera,{left:-4.8,right:4.8,top:5,bottom:-4.7,near:.25,far:17});
  daylight.shadow.radius=2;
  daylight.shadow.bias=-.0005;
  daylight.shadow.normalBias=.035;
  scene.add(daylight,daylight.target);
  for(const z of [-2.6,0,2.6]) cyl(0,2.987,z,.085,.085,.02,material(0xffffff,{emissive:0xffecd4}));
}
