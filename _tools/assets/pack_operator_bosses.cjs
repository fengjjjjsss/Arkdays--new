/** Render native Spine rigs into eight-key boss actions; no AI repainting.
 * NODE_PATH must resolve playwright and sharp. Source ingestion: --ingest.
 * Preview and raw renders stay outside the repository.
 */
const fs = require('fs'), path = require('path'), http = require('http'), crypto = require('crypto'), zlib = require('zlib');
const { chromium } = require('playwright'), sharp = require('sharp');
const ROOT = path.resolve(__dirname, '../..');
const SOURCE = path.join(ROOT, 'art_source/sources/operator_bosses');
const OUT = path.join(ROOT, 'resources/texture/operator_bosses');
const ANIM = path.join(ROOT, 'resources/animation/operator_bosses');
const PREVIEW = path.resolve(process.env.OPERATOR_BOSS_PREVIEW || path.join(ROOT, '../_artifacts/operator_bosses'));
const DOWNLOADS = path.join(process.env.USERPROFILE, 'Downloads');
const TOOLS = path.join(DOWNLOADS, 'arknights_export_tools');
const CHARACTERS = {exusiai:['Exusiai','char_103_angel','能天使'],eyjafjalla:['Eyjafjalla','char_180_amgoat','艾雅法拉'],texas:['Texas','char_102_texas','德克萨斯'],angelina:['Angelina','char_291_aglina','安洁莉娜']};
const ACTIONS = ['idle','move','attack','skill','down'];
// 4 texels per world px: the reviewed 192px layout (64-texel idle body) scaled to a 117-texel body.
const BODY = 117, SIZE = 352, AX = 176, AY = 263;
// User request 2026-10-20: legs slightly shorter so the tall body no longer reaches into walls.
// Rows between hip and the lower ankle are resampled to LEG_SCALE; feet keep their pixels and
// stay on the anchor row, everything above the hip moves down. Lying "down" poses are untouched.
const LEG_SCALE = 0.8;
// Enlarge the native head subtree, including hair/ears, around its neck attachment.
const HEAD_SCALE = 1.25;
const SHARPEN_SIGMA = 0.35;
function shortenLegs(raw, hipRow, ankleRow) {
 const top=Math.round(hipRow), bottom=Math.round(ankleRow), length=bottom-top;
 if(length<4)return raw;
 const kept=Math.round(length*LEG_SCALE), shift=length-kept, out=Buffer.alloc(raw.length), row=SIZE*4;
 for(let d=0;d<SIZE;d++){
  // Feet unchanged; leg band nearest-resampled; body above shifted down by the removed rows.
  const src=d>=bottom?d:d>=bottom-kept?top+Math.floor((d-(bottom-kept))*length/kept):d-shift;
  if(src>=0&&src<SIZE)raw.copy(out,d*row,src*row,src*row+row);
 }
 return out;
}
const sha = b => crypto.createHash('sha256').update(b).digest('hex');
const html = `<!doctype html><meta charset="utf-8"><canvas id="c"></canvas><script src="/spine-webgl.js"></script><script>
const canvas=document.querySelector('canvas'),gl=canvas.getContext('webgl',{alpha:true,premultipliedAlpha:true,preserveDrawingBuffer:true,antialias:false});
const renderer=new spine.webgl.SceneRenderer(canvas,gl);let data,skel,state,who,reference;
window.load=async function(base,id,name){
 who=name;const text=await(await fetch(base+'/'+id+'.atlas')).text(),textures={};
 for(const p of text.split(/\\r?\\n/).filter((x,i,a)=>x.endsWith('.png')&&(i===0||!a[i-1].trim()))){const im=new Image();im.src=base+'/'+p;await im.decode();textures[p]=new spine.webgl.GLTexture(gl,im,false);}
 const atlas=new spine.TextureAtlas(text,p=>textures[p]);data=new spine.SkeletonBinary(new spine.AtlasAttachmentLoader(atlas)).readSkeletonData(new Uint8Array(await(await fetch(base+'/'+id+'.skel')).arrayBuffer()));
 skel=new spine.Skeleton(data);state=new spine.AnimationState(new spine.AnimationStateData(data));
 pose('Idle',0);reference={};for(const b of skel.bones)reference[b.data.name]={x:b.worldX,y:b.worldY,angle:Math.atan2(b.c,b.a)*180/Math.PI};
 return {animations:data.animations.map(a=>({name:a.name,duration:a.duration})),bones:data.bones.map(b=>({name:b.name,parent:b.parent?.name}))};
};
function pose(name,t){skel.setToSetupPose();skel.color.a=1;state.clearTracks();let e=state.setAnimation(0,name,false);e.trackTime=t;state.apply(skel);skel.updateWorldTransform();}
function snapshot(){return skel.bones.map(b=>({x:b.x,y:b.y,rotation:b.rotation,scaleX:b.scaleX,scaleY:b.scaleY}));}
function mixPose(a,b,w){for(let i=0;i<skel.bones.length;i++){let v=skel.bones[i];for(let k of ['x','y','scaleX','scaleY'])v[k]=a[i][k]+(b[i][k]-a[i][k])*w;let d=((b[i].rotation-a[i].rotation+540)%360)-180;v.rotation=a[i].rotation+d*w;}}
function add(name,r=0,x=0,y=0){const b=skel.findBone(name);if(b){b.rotation+=r;b.x+=x;b.y+=y;}}
function worldAngle(bone,degrees){bone.rotation=degrees-Math.atan2(bone.parent.c,bone.parent.a)*180/Math.PI;bone.updateWorldTransform();}
function worldPosition(bone,x,y){const p=bone.parent.worldToLocal({x,y});bone.x=p.x;bone.y=p.y;bone.updateWorldTransform();}
function solveLimb(upper,lower,tip,x,y,bend=-1,tipAngle){
 const a=skel.findBone(upper),b=skel.findBone(lower),f=skel.findBone(tip);
 const l1=Math.hypot(b.x,b.y),l2=Math.hypot(f.x,f.y),dx=x-a.worldX,dy=y-a.worldY;
 const r=Math.min(l1+l2-.1,Math.max(Math.abs(l1-l2)+.1,Math.hypot(dx,dy)));
 const theta=Math.atan2(dy,dx)-bend*Math.acos(Math.max(-1,Math.min(1,(l1*l1+r*r-l2*l2)/(2*l1*r))));
 worldAngle(a,theta*180/Math.PI-Math.atan2(b.y,b.x)*180/Math.PI);b.updateWorldTransform();
 worldAngle(b,Math.atan2(y-b.worldY,x-b.worldX)*180/Math.PI-Math.atan2(f.y,f.x)*180/Math.PI);
 f.updateWorldTransform();if(tipAngle!==undefined)worldAngle(f,tipAngle);
}
function flightStaff(phase){
 const waist=skel.findBone('F_Waist'),weapon=skel.findBone('F_Weapon'),angle=.025*Math.sin(phase);
 weapon.a=Math.cos(angle);weapon.b=-Math.sin(angle);weapon.c=Math.sin(angle);weapon.d=Math.cos(angle);
 weapon.worldX=waist.worldX;weapon.worldY=waist.worldY-16;
 for(const b of skel.bones)for(let p=b.parent;p;p=p.parent)if(p===weapon){b.updateWorldTransform();break;}
}
window.make=function(spec){
 pose(spec.clip,spec.time);
 if(spec.blend!==undefined){let end=snapshot();pose('Idle',0);let start=snapshot();mixPose(start,end,spec.blend);}
 if(spec.action==='move'){
  const p=spec.phase*2*Math.PI,s=Math.sin(p),c=Math.cos(p);
  for(let ik of skel.ikConstraints)ik.mix=0;
  const ey=who==='eyjafjalla';
  const hip=skel.findBone(ey?'F_skirt_A':'F_Hip');
  const rise=who==='angelina'?48+5*s:({exusiai:8,eyjafjalla:-2,texas:-7}[who])+1.5*(1-Math.cos(2*p));
  if(ey)hip.y+=rise;else hip.x+=rise;
  add(ey?'F_L_arm_A':'F_L_Arm',-5*s);add(ey?'F_R_arm_A':'F_R_Arm',5*s);
  add(ey?'F_chest':'F_Chest',-2);add(ey?'F_head':'F_Head',1.2*c);
  if(who==='angelina'){add('F_L_Hair',3*Math.sin(p-.5));add('F_R_Hair',2.5*Math.sin(p-.8));}
  skel.updateWorldTransform();
  const legs=ey?[['F_L_thigh','F_L_shin','F_L_shose'],['F_R_thigh','F_R_shin','F_R_shose']]:[['F_L_Leg','F_L_Calf','F_L_Foot'],['F_R_Leg','F_R_Calf','F_R_Foot']];
  const center=(reference[legs[0][0]].x+reference[legs[1][0]].x)/2;
  if(who==='angelina'){
   for(let i=0;i<2;i++){
    const [u,l,f]=legs[i],upper=skel.findBone(u),lower=skel.findBone(l),foot=skel.findBone(f);
    const waist=skel.findBone('F_Waist');worldPosition(upper,waist.worldX+(i? -5:5),waist.worldY-2-i*4);
    worldAngle(upper,-4-i*12+2*c);lower.updateWorldTransform();worldAngle(lower,-96-i*8+3*s);foot.updateWorldTransform();worldAngle(foot,reference[f].angle);
   }
   const waist=skel.findBone('F_Waist');
   solveLimb('F_L_Arm','F_L_Forearm','F_L_Hand',waist.worldX+46,waist.worldY-9,-1);
   solveLimb('F_R_Arm','F_R_Forearm','F_R_Hand',waist.worldX+8,waist.worldY+3,1);
  }else{
   for(let i=0;i<2;i++){
    const [u,l,f]=legs[i],sign=i===0?1:-1,upper=skel.findBone(u);
    // Feet exchange front/back every half-cycle; hips stay close to the centre.
    worldPosition(upper,center+sign*8,upper.worldY);
    const ankle=reference[f],floor=(reference[legs[0][2]].y+reference[legs[1][2]].y)/2;
    const lift=17*Math.max(0,sign*c);
    solveLimb(u,l,f,center+sign*2+sign*34*s,floor+lift,-1,ankle.angle);
   }
  }
 }
 // Omit original baked muzzle flashes; attack patterns and effects are undecided.
 for(let slot of skel.slots)if(/fire|effect|bullet|slash|swordlight/i.test(slot.data.name))slot.color.a=0;
 if(spec.recoil)add('F_Chest',spec.recoil);
 if(spec.action!=='move')skel.updateWorldTransform();
 if(spec.headScale!==false){
  const head=skel.findBone(who==='eyjafjalla'?'F_head':'F_Head');
  if(!head)throw Error(who+' missing head bone');
  head.scaleX*=${HEAD_SCALE};head.scaleY*=${HEAD_SCALE};
  skel.updateWorldTransform();
 }
 if(spec.action==='move'&&who==='angelina')flightStaff(spec.phase*2*Math.PI);
 const o=new spine.Vector2(),s=new spine.Vector2();skel.getBounds(o,s,[]);
 // Leg band for the raster leg shortening: thigh roots (hip) and the lower ankle, world y-up.
 const ln=who==='eyjafjalla'?['F_L_thigh','F_R_thigh','F_L_shose','F_R_shose']:['F_L_Leg','F_R_Leg','F_L_Foot','F_R_Foot'];
 const by=n=>skel.findBone(n).worldY;
 return {x:o.x,y:o.y,w:s.x,h:s.y,hip:(by(ln[0])+by(ln[1]))/2,ankle:Math.min(by(ln[2]),by(ln[3]))};
};
window.render=function(spec,box){make(spec);canvas.width=box.w;canvas.height=box.h;gl.viewport(0,0,box.w,box.h);renderer.camera.viewportWidth=box.w;renderer.camera.viewportHeight=box.h;renderer.camera.position.x=box.x+box.w/2;renderer.camera.position.y=box.y+box.h/2;renderer.camera.zoom=1;gl.clearColor(0,0,0,0);gl.clear(gl.COLOR_BUFFER_BIT);renderer.begin();renderer.drawSkeleton(skel,true);renderer.end();return canvas.toDataURL('image/png').split(',')[1];};
window.kinematics=function(spec){make(spec);const names=who==='eyjafjalla'?['F_L_thigh','F_L_shose','F_R_thigh','F_R_shose']:['F_L_Leg','F_L_Foot','F_R_Leg','F_R_Foot'];if(who==='angelina')names.push('F_Waist','F_Weapon');return Object.fromEntries(names.map(n=>{let b=skel.findBone(n);return [n,[b.worldX,b.worldY]];}));};
</script>`;

function plan(name, animations) {
 const d = Object.fromEntries(animations.map(a=>[a.name,a.duration]));
 const sample=(clip,points,extra={})=>points.map(t=>({clip,time:t*d[clip],...extra}));
 const cycle=[0,.125,.25,.375,.5,.625,.75,.875];
 const idleDuration=name==='exusiai'?1:d.Idle;
 const result={idle:cycle.map(p=>({clip:'Idle',time:p*idleDuration})),move:cycle.map(p=>({clip:'Idle',time:0,phase:p,action:'move'}))};
 // Deliberately reduce source gestures to one release with recovery.
 result.attack=name==='texas' ? [
  {clip:'Attack_Start',time:0}, {clip:'Attack_Start',time:d.Attack_Start*.8},
  ...sample('Attack_Loop',[.23,.33,.467,.6,.8]),
  ...sample('Attack_End',[1])
 ]:sample('Attack',[0,.12,.26,.4,.55,.7,.86,1]);
 if(name==='exusiai')result.attack=[
  {clip:'Idle',time:0},{clip:'Attack',time:0,blend:.55},
  {clip:'Attack',time:.24},{clip:'Attack',time:.3},{clip:'Attack',time:.34},
  {clip:'Attack',time:0,blend:.9},{clip:'Attack',time:0,blend:.4},{clip:'Idle',time:0}
 ];
 if(name==='texas')result.skill=sample('Skill',[0,.12,.25,.4,.55,.7,.85,1]);
 else if(name==='exusiai')result.skill=[0,.25,.7,1,1,.72,.28,0].map((w,i)=>({clip:'Attack',time:0,blend:w,recoil:i===4?-4:0}));
 else {
  const a=name==='angelina'?['Skill2_Begin','Skill2_Loop','Skill2_End']:['Skill_Start','Skill_Loop','Skill_End'];
  result.skill=[...sample(a[0],[0,.4,.8]),...sample(a[1],[.15,.65]),...sample(a[2],[.2,.6,1])];
 }
 result.down=sample('Die',[0,.12,.25,.4,.55,.7,.85,1],{action:'down'});
 for(const action of ACTIONS)result[action]=result[action].map(s=>({...s,action}));
 return result;
}

function tres(name) {
 let text='[gd_resource type="SpriteFrames" load_steps=91 format=3]\n\n';
 let n=0;for(const a of ACTIONS)for(const dir of ['right','left'])text+= '[ext_resource type="Texture2D" path="res://resources/texture/operator_bosses/'+name+'/'+a+'_'+dir+'.png" id="'+(++n)+'"]\n';
 n=0;for(const a of ACTIONS)for(const dir of ['right','left']){n++;for(let f=0;f<8;f++)text+='\n[sub_resource type="AtlasTexture" id="Atlas_'+n+'_'+f+'"]\natlas = ExtResource("'+n+'")\nregion = Rect2('+f*SIZE+', 0, '+SIZE+', '+SIZE+')\n';}
 text+='\n[resource]\nanimations = [\n';n=0;for(const a of ACTIONS)for(const dir of ['right','left']){n++;text+='{\n"frames": ['+Array.from({length:8},(_,f)=>'{"duration": 1.0, "texture": SubResource("Atlas_'+n+'_'+f+'") }').join(', ')+'],\n"loop": '+(a==='down'?'false':'true')+',\n"name": &"'+a+'_'+dir+'",\n"speed": '+({idle:5,move:10,attack:10,skill:8,down:10}[a])+'.0\n}'+(n===10?'':',')+'\n';}
 return text+']\n';
}

function writeMovementPreview(manifest){
 const assets={};for(const [name,[,,label]]of Object.entries(CHARACTERS)){
  assets[name]={label,scale:manifest.characters[name].scale,keys:manifest.characters[name].actions.move.kinematics};
  for(const direction of ['right','left'])assets[name][direction]='data:image/png;base64,'+fs.readFileSync(path.join(OUT,name,'move_'+direction+'.png')).toString('base64');
 }
 const cards=Object.entries(assets).map(([name,c])=>'<article><h2>'+c.label+(name==='angelina'?' · 乘坐法杖飞行':' · 交替迈步')+'</h2><canvas width="384" height="384" data-name="'+name+'"></canvas><p></p></article>').join('');
 fs.writeFileSync(path.join(PREVIEW,'move.html'),`<!doctype html><meta charset="utf-8"><title>Boss移动动作检查</title><style>body{margin:24px;background:#171d26;color:#dae3ed;font:16px sans-serif}header{position:sticky;top:0;background:#171d26;z-index:1;padding:8px}section{display:grid;grid-template-columns:repeat(2,minmax(400px,1fr));gap:18px}article{text-align:center;background:#26313e;padding:10px}canvas{width:384px;height:384px;image-rendering:pixelated;background:repeating-conic-gradient(#323e4a 0% 25%,#2d3742 0% 50%) 50%/24px 24px}button,select{padding:8px;margin:5px}</style><header><h1>移动动作 · 8帧单周期</h1><p>能天使／艾雅法拉／德克萨斯：双腿交替经过与交叉，收窄展腿。安洁莉娜：侧坐法杖飞行。</p><button id="toggle">暂停</button><button id="previous">上一帧</button><button id="next">下一帧</button><select id="dir"><option value="right">向右</option><option value="left">向左</option></select><label>速度 <input id="fps" type="range" min="1" max="15" value="8"></label><label><input id="bones" type="checkbox"> 显示脚踝检查点</label><span id="frame"></span></header><section>${cards}</section><script>
 const assets=${JSON.stringify(assets)},images={};for(const [n,c]of Object.entries(assets))for(const d of ['right','left']){let im=new Image();im.src=c[d];images[n+d]=im;}
 let paused=false,f=0,last=0;const el=id=>document.getElementById(id);
 el('toggle').onclick=()=>{paused=!paused;el('toggle').textContent=paused?'继续':'暂停';};
 function step(d){paused=true;f=(f+d+8)%8;el('toggle').textContent='继续';}
 el('previous').onclick=()=>step(-1);el('next').onclick=()=>step(1);
 document.onkeydown=e=>{if(e.key==='ArrowRight')step(1);if(e.key==='ArrowLeft')step(-1);};
 function tick(t){if(!paused&&t-last>1000/Number(el('fps').value)){f=(f+1)%8;last=t;}el('frame').textContent='第 '+(f+1)+' / 8 帧';
 for(const canvas of document.querySelectorAll('canvas')){const n=canvas.dataset.name,c=assets[n],direction=el('dir').value,im=images[n+direction],ctx=canvas.getContext('2d');ctx.imageSmoothingEnabled=false;ctx.clearRect(0,0,384,384);ctx.strokeStyle='#8493a3';ctx.setLineDash([4,5]);ctx.beginPath();ctx.moveTo(0,${AY}*384/${SIZE});ctx.lineTo(384,${AY}*384/${SIZE});ctx.stroke();ctx.setLineDash([]);if(im.complete&&im.naturalWidth)ctx.drawImage(im,f*${SIZE},0,${SIZE},${SIZE},0,0,384,384);
 if(el('bones').checked){const k=c.keys[f],names=n==='eyjafjalla'?['F_L_shose','F_R_shose']:['F_L_Foot','F_R_Foot'];for(let i=0;i<2;i++){let x=${AX}+k[names[i]][0]*c.scale,y=${AY}-k[names[i]][1]*c.scale;if(direction==='left')x=${SIZE}-x;ctx.fillStyle=i?'#65e7ff':'#ffc569';ctx.beginPath();ctx.arc(x*384/${SIZE},y*384/${SIZE},3,0,Math.PI*2);ctx.fill();}}
 canvas.nextElementSibling.textContent=n==='angelina'?'法杖随身体升降，双腿屈膝侧垂':'1、5帧经过；3、7帧交换前后脚；虚线为地面参考';}requestAnimationFrame(tick);}requestAnimationFrame(tick);
 </script>`);
}

async function main(){
 const priorManifest=fs.existsSync(path.join(SOURCE,'manifest.json'))?JSON.parse(fs.readFileSync(path.join(SOURCE,'manifest.json'),'utf8')):null;
 if(process.argv.includes('--only-move')&&(priorManifest?.head_scale!==HEAD_SCALE||priorManifest?.sharpen_sigma!==SHARPEN_SIGMA))throw Error('Appearance settings changed; rebuild all actions without --only-move');
 for(const p of [SOURCE,OUT,ANIM,PREVIEW])fs.mkdirSync(p,{recursive:true});
 if(process.argv.includes('--ingest')){
  for(const [name,[folder,id]]of Object.entries(CHARACTERS)){
   const dst=path.join(SOURCE,name);fs.mkdirSync(dst,{recursive:true});
   for(const ext of ['skel','atlas','png'])fs.copyFileSync(path.join(DOWNLOADS,'Arknights_Original_Sprites',folder,'spine_source/front',id+'.'+ext),path.join(dst,id+'.'+ext));
   fs.copyFileSync(path.join(DOWNLOADS,'Arknights_Original_Sprites',folder,'spine_source/front/source.json'),path.join(dst,'source.json'));
  }
  fs.writeFileSync(path.join(SOURCE,'spine-webgl.js.gz'),zlib.gzipSync(fs.readFileSync(path.join(TOOLS,'spine-webgl.js'))));
  fs.copyFileSync(path.join(TOOLS,'spine-runtime-LICENSE'),path.join(SOURCE,'spine-runtime-LICENSE'));
 }
 const server=http.createServer((req,res)=>{
  const url=decodeURIComponent(req.url.split('?')[0]);if(url==='/'){res.setHeader('Content-Type','text/html');return res.end(html);}
  if(url==='/spine-webgl.js'){res.setHeader('Content-Type','application/javascript');return res.end(zlib.gunzipSync(fs.readFileSync(path.join(SOURCE,'spine-webgl.js.gz'))));}
  const p=path.resolve(SOURCE,'.'+url);if(!p.startsWith(SOURCE+path.sep)){res.writeHead(403);return res.end();}
  fs.readFile(p,(err,b)=>{if(err){res.writeHead(404);return res.end();}res.setHeader('Content-Type',p.endsWith('.js')?'application/javascript':p.endsWith('.png')?'image/png':'application/octet-stream');res.end(b);});
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));let browser;
 try{
  browser=await chromium.launch({channel:'chrome',headless:true,args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']});const page=await browser.newPage();page.on('pageerror',e=>{throw e;});await page.goto('http://127.0.0.1:'+server.address().port);
  const manifest={frame_size:SIZE,anchor_px:[AX,AY],body_height_px:BODY,leg_scale:LEG_SCALE,head_scale:HEAD_SCALE,sharpen_sigma:SHARPEN_SIGMA,left:'horizontal mirror of right; no back views',tool:'native Spine 3.8 rig; original textures; eight selected keys; procedural new move and Exusiai skill',characters:{}};
  for(const [name,[folder,id,label]]of Object.entries(CHARACTERS)){
   const info=await page.evaluate(({name,id})=>load('/'+name,id,name),{name,id});const actions=plan(name,info.animations);
   // Keep the original body scale; normalising the enlarged bounds would shrink the body.
   const idle=await page.evaluate(()=>make({clip:'Idle',time:0,headScale:false}));const scale=BODY/idle.h;
   const specs=Object.values(actions).flat();const bounds=await page.evaluate(ss=>ss.map(s=>make(s)),specs);
   const computedBox={x:Math.floor(Math.min(...bounds.map(b=>b.x)))-8,y:Math.floor(Math.min(...bounds.map(b=>b.y)))-8};computedBox.w=Math.ceil(Math.max(...bounds.map(b=>b.x+b.w)))-computedBox.x+8;computedBox.h=Math.ceil(Math.max(...bounds.map(b=>b.y+b.h)))-computedBox.y+8;
   const destination=path.join(OUT,name);fs.mkdirSync(destination,{recursive:true});
   const prior=priorManifest?.characters[name];
   const rec={label,scale,source_box:computedBox,actions:{...prior?.actions},source_sha256:{}};
   for(const ext of ['skel','atlas','png'])rec.source_sha256[id+'.'+ext]=sha(fs.readFileSync(path.join(SOURCE,name,id+'.'+ext)));
   for(const action of ACTIONS){
    if(process.argv.includes('--only-move')&&action!=='move')continue;
    // Recompute every action's shared box so enlarged hair cannot hit an old crop.
    const box=computedBox;
    const frames=[];for(const spec of actions[action]){
     const legs=bounds[specs.indexOf(spec)];
     const b64=await page.evaluate(({s,b})=>render(s,b),{s:spec,b:box});
     const width=Math.round(box.w*scale),height=Math.round(box.h*scale);
     const rgba=await sharp(Buffer.from(b64,'base64')).resize(width,height,{kernel:'nearest'}).sharpen({sigma:SHARPEN_SIGMA,m1:0.35,m2:0.7}).raw().toBuffer();
     // Binary coverage gives the same crisp, transparent silhouette as current assets.
     for(let i=3;i<rgba.length;i+=4){rgba[i]=rgba[i]>=128?255:0;if(!rgba[i])rgba[i-3]=rgba[i-2]=rgba[i-1]=0;}
     const left=AX+Math.round(box.x*scale),top=AY-Math.round((box.y+box.h)*scale);
     if(left<1||top<1||left+width>=SIZE||top+height>=SIZE)throw Error(name+' '+action+' exceeds fixed canvas');
     let canvasRaw=await sharp({create:{width:SIZE,height:SIZE,channels:4,background:'#00000000'}}).composite([{input:rgba,raw:{width,height,channels:4},left,top}]).raw().toBuffer();
     if(action!=='down')canvasRaw=shortenLegs(canvasRaw,AY-legs.hip*scale,AY-legs.ankle*scale);
     const png=await sharp(canvasRaw,{raw:{width:SIZE,height:SIZE,channels:4}}).png().toBuffer();frames.push(png);
    }
    for(const dir of ['right','left']){
     const tiles=await Promise.all(frames.map(async(b,i)=>({input:dir==='left'?await sharp(b).flop().png().toBuffer():b,left:i*SIZE,top:0})));
     const dest=path.join(destination,action+'_'+dir+'.png');await sharp({create:{width:SIZE*8,height:SIZE,channels:4,background:'#00000000'}}).composite(tiles).png().toFile(dest);
    }
    rec.actions[action]={samples:actions[action],source_box:box,frames:8,unique: new Set(frames.map(sha)).size,loop:action!=='down',sha256:sha(fs.readFileSync(path.join(destination,action+'_right.png')))};
    if(action==='move'){
     rec.actions.move.movement= name==='angelina'?'sidesaddle staff flight':'narrow alternating step with crossing feet and planted stance';
     rec.actions.move.kinematics=await page.evaluate(ss=>ss.map(s=>kinematics(s)),actions.move);
    }
   }
   // Existing Godot resources retain their UIDs and editor-saved animation settings.
   const framesPath=path.join(ANIM,name+'_frames.tres'),scenePath=path.join(ANIM,name+'.tscn');
   if(!fs.existsSync(framesPath))fs.writeFileSync(framesPath,tres(name));
   if(!fs.existsSync(scenePath))fs.writeFileSync(scenePath,'[gd_scene load_steps=2 format=3]\n\n[ext_resource type="SpriteFrames" path="res://resources/animation/operator_bosses/'+name+'_frames.tres" id="1"]\n\n[node name="'+folder+'" type="AnimatedSprite2D"]\ntexture_filter = 1\ncentered = false\noffset = Vector2(-'+AX+', -'+AY+')\nsprite_frames = ExtResource("1")\nanimation = &"idle_right"\nautoplay = "idle_right"\n');
   manifest.characters[name]=rec;console.log(name,JSON.stringify(Object.fromEntries(ACTIONS.map(a=>[a,rec.actions[a].unique]))));
  }
  fs.writeFileSync(path.join(SOURCE,'manifest.json'),JSON.stringify(manifest,null,2)+'\n');
  fs.writeFileSync(path.join(PREVIEW,'manifest.json'),JSON.stringify(manifest,null,2));
  writeMovementPreview(manifest);
  const cards=[];for(const [name,[,,label]]of Object.entries(CHARACTERS))for(const a of ACTIONS){for(const dir of ['right','left'])fs.copyFileSync(path.join(OUT,name,a+'_'+dir+'.png'),path.join(PREVIEW,name+'_'+a+'_'+dir+'.png'));cards.push('<article><h3>'+label+' · '+a+'</h3><canvas width="384" height="384" data-n="'+name+'" data-a="'+a+'"></canvas><p>1 / 8</p></article>');}
  fs.writeFileSync(path.join(PREVIEW,'index.html'),'<!doctype html><meta charset="utf-8"><title>四位Boss · 八帧动作</title><style>body{margin:24px;background:#171d26;color:#dae3ed;font:16px sans-serif}section{display:grid;grid-template-columns:repeat(5,1fr);gap:12px}article{background:#28313c;text-align:center;padding:8px}canvas{width:100%;image-rendering:pixelated;background:repeating-conic-gradient(#323e4a 0% 25%,#2d3742 0% 50%) 50%/24px 24px}button,select{padding:8px;margin:8px}</style><h1>四位Boss · 八帧动作</h1><p>待机／移动／攻击／技能／倒地；左右镜像。倒地正常播放后保持末帧，重播仅用于检查。</p><button id="pause">暂停</button><button id="step">逐帧 +1</button><button id="replay">重播倒地</button><select id="direction"><option>right</option><option>left</option></select><label>速度 <input id="speed" type="range" min="1" max="15" value="8"></label><section>'+cards.join('')+'</section><script>let paused=false,step=0,start=performance.now();const images={};for(const c of document.querySelectorAll("canvas"))for(const d of ["right","left"]){let im=new Image();im.src=c.dataset.n+"_"+c.dataset.a+"_"+d+".png";images[c.dataset.n+c.dataset.a+d]=im}pause.onclick=()=>paused=!paused;document.getElementById("step").onclick=()=>{paused=true;step=(step+1)%8};replay.onclick=()=>{start=performance.now();step=0};function tick(t){let f=paused?step:Math.floor((t-start)/1000*speed.value);if(!paused)step=f%8;for(const c of document.querySelectorAll("canvas")){let frame=c.dataset.a==="down"&&!paused?Math.min(7,f):f%8;let im=images[c.dataset.n+c.dataset.a+direction.value];let ctx=c.getContext("2d");ctx.imageSmoothingEnabled=false;ctx.clearRect(0,0,384,384);if(im.complete&&im.naturalWidth)ctx.drawImage(im,frame*'+SIZE+',0,'+SIZE+','+SIZE+',0,0,384,384);c.nextElementSibling.textContent=(frame+1)+" / 8"}requestAnimationFrame(tick)}requestAnimationFrame(tick)</script>');
  console.log('Preview: '+path.join(PREVIEW,'index.html'));
 }finally{if(browser)await browser.close();await new Promise(r=>server.close(r));}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
