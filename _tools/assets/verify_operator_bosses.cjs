/** Pixel-level audit of delivered sheets; writes reproducible evidence outside repo. */
const fs=require('fs'),path=require('path'),assert=require('assert');
const sharp=require('sharp');
const ROOT=path.resolve(__dirname,'../..'),report=[];
const diff=(a,b)=>{let n=0;for(let i=0;i<a.length;i+=4)if(a[i]!==b[i]||a[i+1]!==b[i+1]||a[i+2]!==b[i+2]||a[i+3]!==b[i+3])n++;return n;};
(async()=>{
 const manifest=JSON.parse(fs.readFileSync(path.join(ROOT,'art_source/sources/operator_bosses/manifest.json'),'utf8'));
 const S=manifest.frame_size,W=S*8,body=manifest.body_height_px||64;
 for(const [name,character]of Object.entries(manifest.characters)){
  // Stride limits were reviewed on the 64-texel body; measure in those units at any density.
  const unit=character.scale*64/body;
  const move=character.actions.move,keys=move.kinematics;assert.equal(keys.length,8,'eight posed movement keys');
  const feet=name==='eyjafjalla'?['F_L_shose','F_R_shose']:['F_L_Foot','F_R_Foot'];
  if(name==='angelina'){
   for(const key of keys){
    assert(Math.abs(key.F_Weapon[0]-key.F_Waist[0])<.01,'staff centred under rider');
    assert(Math.abs(key.F_Waist[1]-key.F_Weapon[1]-16)<.01,'seat stays attached to staff');
    assert(key[feet[0]][1]>90&&key[feet[1]][1]>90,'rider feet stay off ground');
   }
  }else{
   const delta=keys.map(k=>k[feet[0]][0]-k[feet[1]][0]);
   assert(Math.min(...delta)<-20&&Math.max(...delta)>20,name+' feet exchange front/back');
   assert(Math.abs(delta[0])*unit<1&&Math.abs(delta[4])*unit<1,name+' two close passing poses');
   const span=Math.max(...delta.map(Math.abs))*unit;
   assert(span>10&&span<13,name+' moderate stride');
   const floor=keys.map(k=>Math.min(k[feet[0]][1],k[feet[1]][1]));
   assert(Math.max(...floor)-Math.min(...floor)<.01,name+' planted foot height is stable');
  }
 }
 for(const name of ['exusiai','eyjafjalla','texas','angelina'])for(const action of ['idle','move','attack','skill','down']){
  const dir=path.join(ROOT,'resources/texture/operator_bosses',name);
  const r=await sharp(path.join(dir,action+'_right.png')).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  const l=await sharp(path.join(dir,action+'_left.png')).ensureAlpha().raw().toBuffer();
  assert.equal(r.info.width,W);assert.equal(r.info.height,S);
  const frames=[];
  for(let f=0;f<8;f++){
   const frame=Buffer.alloc(S*S*4);let occupied=0,minX=S,maxX=-1,minY=S,maxY=-1;
   for(let y=0;y<S;y++)for(let x=0;x<S;x++){
    const src=(y*W+f*S+x)*4,dst=(y*S+x)*4;
    const mirror=(y*W+f*S+S-1-x)*4;
    for(let c=0;c<4;c++){frame[dst+c]=r.data[src+c];assert.equal(r.data[src+c],l[mirror+c],name+' exact mirror');}
    assert(r.data[src+3]===0||r.data[src+3]===255,'binary alpha');
    if(r.data[src+3]){occupied++;minX=Math.min(minX,x);maxX=Math.max(maxX,x);minY=Math.min(minY,y);maxY=Math.max(maxY,y);}
   }
   assert(occupied>100,name+' visible frame');assert(minX>0&&maxX<S-1&&minY>0&&maxY<S-1,name+' no clipping');
   frames.push(frame);
  }
  const steps=frames.map((f,i)=>diff(f,frames[(i+1)%8]));
  const adjacent=steps.slice(0,7).sort((a,b)=>a-b),median=adjacent[3];
  if(action!=='down')assert(steps[7]<=Math.max(20,median*2.5),name+' '+action+' loop seam');
  report.push({name,action,frames:8,changed_pixels_per_transition:steps,loop_seam_pass:action==='down'?'nonloop':true});
 }
 const directory=path.resolve(process.env.OPERATOR_BOSS_PREVIEW||path.join(ROOT,'../_artifacts/operator_bosses'));
 fs.mkdirSync(directory,{recursive:true});
 const out=path.join(directory,'pixel_audit.json');fs.writeFileSync(out,JSON.stringify(report,null,2));
 console.log('20 right/left pairs: 320 visible frames, exact mirrors, binary alpha, no clipping, loop seams passed.');
 console.log('Movement: three narrow strides with two passing poses and alternating feet, stable stance height; rider remains seated above staff.');
})().catch(e=>{console.error(e);process.exitCode=1;});
