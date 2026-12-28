const DEFAULTS=[
  {id:'back',name:'גב',size:'שריר גדול',exercises:[
    {id:'pullup',name:'מתח / פולי',reps:'מקסימום בכל סט',sets:'3',rest:'3.5–4 דקות',image:'images/pullup.jpeg'},
    {id:'row',name:'חתירה במוט רחב לכיוון הבטן',reps:'8–10',sets:'3',rest:'2 דקות',image:'images/row.png'}]},
  {id:'chest',name:'חזה',size:'שריר גדול',exercises:[
    {id:'bench',name:'בנץ׳',reps:'6–8',sets:'3',rest:'3 דקות',image:'images/bench.jpeg'},
    {id:'incline',name:'אינקליין בנץ׳',reps:'8',sets:'3',rest:'2 דקות',image:'images/incline.jpeg'}]},
  {id:'shoulders',name:'כתפיים',size:'שריר בינוני',exercises:[
    {id:'overhead',name:'כתף קדמית — אוברהד (מעל הראש)',reps:'8',sets:'3',rest:'2 דקות',image:'images/overhead.jpeg'},
    {id:'fly',name:'כתף אמצעית — פרפר',reps:'8',sets:'3',rest:'2 דקות',image:'images/fly.jpeg'}]},
  {id:'triceps',name:'יד אחורית',size:'שריר בינוני',exercises:[
    {id:'triceps',name:'טרייספס',reps:'8',sets:'4',rest:'2 דקות',image:'images/triceps.jpeg'}]},
  {id:'biceps',name:'יד קדמית',size:'',exercises:[
    {id:'wbar',name:'מוט W / שתי משקולות',reps:'8',sets:'3',rest:'2 דקות',image:'images/wbar.jpeg'},
    {id:'hammers',name:'פטישים',reps:'8',sets:'3',rest:'2 דקות',image:'images/hammers.jpeg'}]},
  {id:'abs',name:'בטן',size:'',exercises:[
    {id:'mat',name:'תרגילי מזרן',reps:'20 × 3',sets:'3',rest:'2 דקות',image:null}]}
];
// Every user has a separate copy in the browser, so users who share a device do not mix.
const USER_ID=document.documentElement.dataset.userId;
const STORAGE=`ya-imon-plan-v3-user-${USER_ID}`;
const OLD_WEIGHTS='ya-imon-weights-v1';
const clone=x=>JSON.parse(JSON.stringify(x));
let state;
try{state=JSON.parse(localStorage.getItem(STORAGE)||'null')}catch{state=null}
if(!state||!Array.isArray(state.sections)){
  state={sections:clone(DEFAULTS),tracking:{}};
  try{const old=JSON.parse(localStorage.getItem(OLD_WEIGHTS)||'{}');for(const [id,weight] of Object.entries(old))state.tracking[id]={weight:String(weight),reps:''}}catch{}
  try{localStorage.setItem(STORAGE,JSON.stringify(state))}catch{}
}
state.tracking ||= {};
for(const [id,value] of Object.entries(state.tracking)){
  if(!Array.isArray(value))state.tracking[id]=[{weight:value?.weight??'',reps:value?.reps??''}];
}
const expandedRows=new Set();

const $=s=>document.querySelector(s);
const workout=$('#workout'),note=$('#save-note'),exerciseDialog=$('#exercise-dialog'),photoDialog=$('#photo-dialog'),confirmDialog=$('#confirm-dialog'),pasteDialog=$('#paste-dialog');
let active=null,formSection=null,formExercise=null,pendingImage=null,pasteTarget=null,confirmAction=null;
function save(){try{localStorage.setItem(STORAGE,JSON.stringify(state));note.textContent='העדכונים שלך נשמרו במכשיר הזה.';return true}catch{note.textContent='השמירה במכשיר נכשלה. בדוק מקום פנוי ואפשרות אחסון באתר.';return false}finally{planChanged()}}
function el(tag,cls,text){const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n}
function getExercise(id){for(const s of state.sections){const x=s.exercises.find(e=>e.id===id);if(x)return {section:s,exercise:x}}return null}
function createButton(label,cls,callback){const b=el('button',cls,label);b.type='button';b.addEventListener('click',callback);return b}
function render(){workout.replaceChildren();for(const section of state.sections){
  const area=el('section');area.dataset.section=section.id;area.classList.toggle('section-collapsed',!!section.collapsed);
  const head=el('div','group-head'),h=el('h2');const toggle=createButton(section.name,'section-toggle',()=>{section.collapsed=!section.collapsed;area.classList.toggle('section-collapsed',section.collapsed);toggle.setAttribute('aria-expanded',String(!section.collapsed));arrow.textContent=section.collapsed?' ▾':' ▴';save()});toggle.setAttribute('aria-expanded',String(!section.collapsed));const arrow=el('span','section-arrow',section.collapsed?' ▾':' ▴');arrow.setAttribute('aria-hidden','true');toggle.append(arrow);h.append(toggle);
  const groupDrag=reorderButton(`הזז קבוצת ${section.name}`,area,'section');head.append(h,groupDrag,createButton('+ הוסף תרגיל','add-button',()=>openExerciseForm(section.id)));area.append(head);
  if(!section.exercises.length)area.append(el('p','empty-section','אין עדיין תרגילים. לחץ על ״הוסף תרגיל״ כדי להתחיל.'));
  for(const exercise of section.exercises){const card=el('article','exercise-card');card.dataset.id=exercise.id;
    const top=el('div','card-top');const name=createButton(exercise.name,'exercise-name',()=>openPhoto(exercise.id));name.setAttribute('aria-label',`${exercise.name} — פתיחת תמונה`);
    const actions=el('div','card-actions');actions.append(createButton('ערוך','small-button',()=>openExerciseForm(section.id,exercise.id)),createButton('מחק','small-button',()=>askConfirm(`האם למחוק את התרגיל ${exercise.name}?`,async()=>{section.exercises=section.exercises.filter(e=>e.id!==exercise.id);delete state.tracking[exercise.id];save();try{await imageDelete(exercise.id)}catch{}render()})));
    top.append(name,actions);const dragBar=el('div','drag-bar');dragBar.append(reorderButton(`הזז תרגיל ${exercise.name}`,card,'exercise'));card.append(dragBar,top);
    const stats=el('div','plan-stats');for(const [title,value] of [['חזרות בתוכנית',exercise.reps],['סטים',exercise.sets],['מנוחה',exercise.rest]]){const item=el('div');item.append(el('span','',title),el('strong','',value));stats.append(item)}card.append(stats);
    renderTracking(card,exercise);area.append(card)
  }workout.append(area)
}}
const musclesDialog=$('#muscles-dialog'),renameMuscleDialog=$('#rename-muscle-dialog');let renameMuscleId=null;
function renderMusclesList(){
  const list=$('#muscles-list');list.replaceChildren();
  for(const section of state.sections){
    const row=el('div','muscle-list-row');row.dataset.muscle=section.id;row.append(el('span','muscle-list-name',section.name));
    row.append(createButton('ערוך','small-button',()=>{renameMuscleId=section.id;$('#rename-muscle-form').elements.muscleName.value=section.name;renameMuscleDialog.showModal()}));
    row.append(createButton('מחק','small-button',()=>askConfirm(`האם למחוק את השריר ${section.name}? המחיקה תסיר גם את התרגילים והנתונים שלו.`,()=>{
      state.sections=state.sections.filter(x=>x.id!==section.id);
      for(const exercise of section.exercises){delete state.tracking[exercise.id];expandedRows.delete(exercise.id);imageDelete(exercise.id).catch(()=>{})}
      save();render();renderMusclesList();
    })));list.append(row);
  }
  if(!state.sections.length)list.append(el('p','empty-section','הרשימה ריקה. אפשר להוסיף שריר חדש למטה.'));
}
$('#manage-muscles').addEventListener('click',()=>{renderMusclesList();musclesDialog.showModal()});
$('#add-muscle-form').addEventListener('submit',e=>{
  e.preventDefault();const name=e.currentTarget.elements.muscleName.value.trim();if(!name)return;
  const section={id:'muscle-'+crypto.randomUUID(),name,exercises:[],collapsed:false};state.sections.push(section);save();render();renderMusclesList();e.currentTarget.reset();musclesDialog.close();
  [...workout.children].find(x=>x.dataset.section===section.id)?.scrollIntoView({behavior:'smooth',block:'center'});
});
$('#rename-muscle-form').addEventListener('submit',e=>{
  e.preventDefault();const section=state.sections.find(x=>x.id===renameMuscleId),name=e.currentTarget.elements.muscleName.value.trim();if(!section||!name)return;
  section.name=name;save();render();renderMusclesList();renameMuscleDialog.close();
});
function renderTracking(card,exercise){
  const container=el('div','tracking-list');card.append(container);
  function draw(){
    container.replaceChildren();
    const rows=state.tracking[exercise.id] ||= [{weight:'',reps:''}];
    rows.forEach((row,index)=>{
      if(index>0&&!expandedRows.has(exercise.id))return;
      const track=el('div','tracking tracking-row');track.dataset.row=index;
      for(const [key,title,unit] of [['weight','משקל שבוצע','קילו'],['reps','חזרות שבוצעו','']]){
        const label=el('label','',title),wrap=el('div','input-wrap'),input=el('input');
        input.type='text';input.inputMode=key==='weight'?'decimal':'numeric';input.autocomplete='off';
        input.setAttribute('aria-label',`${title} עבור ${exercise.name}, שורה ${index+1}`);input.value=row[key]??'';
        input.addEventListener('input',()=>{let value=input.value.replace(/[^0-9.,]/g,'').replace(',','.').slice(0,7);if(key==='reps')value=value.replace(/\./g,'');input.value=value;row[key]=value;save()});
        wrap.append(input);if(unit)wrap.append(el('span','unit',unit));label.append(wrap);track.append(label);
      }
      if(rows.length>1){const remove=createButton('−','remove-row',()=>{rows.splice(index,1);save();draw()});remove.setAttribute('aria-label',`הסר שורה ${index+1} עבור ${exercise.name}`);track.append(remove)}
      container.append(track);
    });
    const controls=el('div','row-controls');
    controls.append(createButton('+ הוסף שורה','row-action',()=>{rows.push({weight:'',reps:''});expandedRows.add(exercise.id);save();draw()}));
    if(rows.length>1){const opened=expandedRows.has(exercise.id);const toggle=createButton(opened?'הסתר שורות ▴':`עוד ${rows.length-1} שורות ▾`,'row-action',()=>{opened?expandedRows.delete(exercise.id):expandedRows.add(exercise.id);draw()});toggle.setAttribute('aria-expanded',String(opened));controls.append(toggle)}
    container.append(controls);
  }
  draw();
}
let dragSession=null,suppressClickUntil=0;
document.addEventListener('click',e=>{if(Date.now()<suppressClickUntil){e.preventDefault();e.stopImmediatePropagation()}},true);
function reorderButton(label,item,kind){
  const handle=createButton('⠿  הזז','reorder-handle',()=>{});handle.setAttribute('aria-label',label);handle.title='לחץ שנייה וגרור למעלה או למטה';
  handle.addEventListener('contextmenu',e=>e.preventDefault());
  handle.addEventListener('touchstart',e=>e.preventDefault(),{passive:false});
  handle.addEventListener('pointerdown',e=>{
    if(e.button!==0||dragSession)return;e.preventDefault();
    const session={item,handle,kind,pointerId:e.pointerId,startY:e.clientY,startX:e.clientX,y:e.clientY,active:false,parent:item.parentElement};dragSession=session;
    handle.classList.add('holding');handle.setPointerCapture(e.pointerId);
    session.timer=setTimeout(()=>{
      if(dragSession!==session)return;
      session.active=true;handle.classList.remove('holding');
      const box=item.getBoundingClientRect();session.offset=session.y-box.top;
      const ghost=item.cloneNode(true);ghost.removeAttribute('id');ghost.querySelectorAll('[id]').forEach(x=>x.removeAttribute('id'));ghost.setAttribute('aria-hidden','true');ghost.classList.add('dragging');
      ghost.style.width=box.width+'px';ghost.style.left=box.left+'px';ghost.style.top=box.top+'px';session.ghost=ghost;document.body.append(ghost);
      item.classList.add('drag-source');document.body.classList.add('is-reordering');
      session.marker=el('div','drop-marker');session.marker.textContent='שחרר כאן';document.body.append(session.marker);
      note.textContent='גרור למעלה או למטה ושחרר במקום הרצוי';
      const tick=now=>{
        if(dragSession!==session||!session.active)return;
        const elapsed=Math.min(32,session.lastTick?now-session.lastTick:16);session.lastTick=now;
        const edge=Math.min(115,innerHeight*.18);let speed=0;
        if(session.y<edge)speed=-Math.min(1,(edge-session.y)/edge)*850;
        else if(session.y>innerHeight-edge)speed=Math.min(1,(session.y-innerHeight+edge)/edge)*850;
        if(speed)window.scrollBy(0,speed*elapsed/1000);
        place(session);session.raf=requestAnimationFrame(tick);
      };session.raf=requestAnimationFrame(tick);place(session);
    },1000);
  });
  return handle;
}
function place(session){
  session.ghost.style.top=(session.y-session.offset)+'px';
  const peers=[...session.parent.children].filter(x=>x!==session.item&&(session.kind==='section'?x.matches('section[data-section]'):x.matches('.exercise-card')));
  session.next=peers.find(x=>{const b=x.getBoundingClientRect();return session.y<b.top+b.height/2})||null;
  const rect=session.next?session.next.getBoundingClientRect():(peers.at(-1)||session.item).getBoundingClientRect();
  const y=session.next?rect.top-5:rect.bottom+5;
  session.marker.style.top=y+'px';session.marker.style.left=rect.left+'px';session.marker.style.width=rect.width+'px';
}
document.addEventListener('pointermove',e=>{
  const s=dragSession;if(!s||s.pointerId!==e.pointerId)return;s.y=e.clientY;
  if(!s.active){if(Math.hypot(e.clientY-s.startY,e.clientX-s.startX)>10)endReorder({...e,pointerId:e.pointerId,type:'pointercancel'});return}
  e.preventDefault();place(s);
},{passive:false});
document.addEventListener('touchmove',e=>{if(dragSession)e.preventDefault()},{passive:false});
function endReorder(e){
  const s=dragSession;if(!s||s.pointerId!==e.pointerId)return;clearTimeout(s.timer);cancelAnimationFrame(s.raf);dragSession=null;
  s.handle.classList.remove('holding');
  if(s.handle.hasPointerCapture(s.pointerId))s.handle.releasePointerCapture(s.pointerId);
  if(!s.active)return;
  suppressClickUntil=Date.now()+350;s.ghost.remove();s.marker.remove();s.item.classList.remove('drag-source');document.body.classList.remove('is-reordering');
  if(e.type!=='pointercancel'){
    s.parent.insertBefore(s.item,s.next);
    if(s.kind==='section'){const ids=[...workout.children].map(x=>x.dataset.section);state.sections.sort((a,b)=>ids.indexOf(a.id)-ids.indexOf(b.id))}
    else{const section=state.sections.find(x=>x.id===s.parent.dataset.section);const ids=[...s.parent.querySelectorAll('.exercise-card')].map(x=>x.dataset.id);section.exercises.sort((a,b)=>ids.indexOf(a.id)-ids.indexOf(b.id))}
    save();
  }else note.textContent='ההזזה בוטלה. הסדר נשאר כפי שהיה.';
}
document.addEventListener('pointerup',endReorder);document.addEventListener('pointercancel',endReorder);
window.addEventListener('blur',()=>{if(dragSession)endReorder({pointerId:dragSession.pointerId,type:'pointercancel'})});
function openExerciseForm(sectionId,exerciseId=null){formSection=sectionId;formExercise=exerciseId;pendingImage=null;const found=exerciseId?getExercise(exerciseId):null;const x=found?.exercise;
  $('#exercise-title').textContent=x?`ערוך תרגיל · ${x.name}`:'הוסף תרגיל';const f=$('#exercise-form');f.elements.name.value=x?.name||'';f.elements.reps.value=x?.reps||'';f.elements.sets.value=x?.sets||'';f.elements.rest.value=x?.rest||'';
  $('#form-photo-status').textContent=x?'אפשר לעדכן את התמונה גם בלחיצה על שם התרגיל':'אפשר להוסיף גם אחרי שמירת התרגיל';exerciseDialog.showModal()
}
$('#exercise-form').addEventListener('submit',async e=>{e.preventDefault();const f=e.currentTarget,section=state.sections.find(s=>s.id===formSection);if(!section)return;
  if(!f.elements.name.value.trim()||!f.elements.reps.value.trim()||!f.elements.sets.value.trim()||!f.elements.rest.value.trim())return;
  let x=formExercise?section.exercises.find(y=>y.id===formExercise):null;if(!x){x={id:'custom-'+crypto.randomUUID(),image:null,imageMode:'none'};section.exercises.push(x)}
  x.name=f.elements.name.value.trim();x.reps=f.elements.reps.value.trim();x.sets=f.elements.sets.value.trim();x.rest=f.elements.rest.value.trim();
  if(pendingImage){try{await imagePut(x.id,pendingImage);x.imageMode='custom'}catch{note.textContent='התמונה לא נשמרה. נסה תמונה אחרת.'}}
  save();exerciseDialog.close();render()
});
function askConfirm(message,action,title='אישור מחיקה'){$('#confirm-title').textContent=title;$('#confirm-message').textContent=message;confirmAction=action;confirmDialog.showModal()}
$('#confirm-no').addEventListener('click',()=>{confirmAction=null;confirmDialog.close()});
$('#confirm-yes').addEventListener('click',async()=>{const action=confirmAction;confirmAction=null;confirmDialog.close();if(action)await action()});
for(const b of document.querySelectorAll('[data-close]'))b.addEventListener('click',()=>document.getElementById(b.dataset.close).close());
for(const dialog of [exerciseDialog,photoDialog,confirmDialog,pasteDialog,musclesDialog,renameMuscleDialog])dialog.addEventListener('click',e=>{if(e.target===dialog)dialog.close()});
const DB_NAME=`ya-imon-images-v1-user-${USER_ID}`;
let dbPromise;
function db(){if(dbPromise)return dbPromise;dbPromise=new Promise((resolve,reject)=>{const req=indexedDB.open(DB_NAME,1);req.onupgradeneeded=()=>req.result.createObjectStore('photos');req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error)});return dbPromise}
async function localImageGet(id){const database=await db();return new Promise((resolve,reject)=>{const req=database.transaction('photos').objectStore('photos').get(id);req.onsuccess=()=>resolve(req.result||null);req.onerror=()=>reject(req.error)})}
async function localImagePut(id,data){const database=await db();return new Promise((resolve,reject)=>{const req=database.transaction('photos','readwrite').objectStore('photos').put(data,id);req.onsuccess=()=>resolve();req.onerror=()=>reject(req.error)})}
async function localImageDelete(id){const database=await db();return new Promise((resolve,reject)=>{const req=database.transaction('photos','readwrite').objectStore('photos').delete(id);req.onsuccess=()=>resolve();req.onerror=()=>reject(req.error)})}
async function localImagesClear(){const database=await db();return new Promise((resolve,reject)=>{const req=database.transaction('photos','readwrite').objectStore('photos').clear();req.onsuccess=()=>resolve();req.onerror=()=>reject(req.error)})}
async function imagePut(id,data){await localImagePut(id,data);photoChanged(id,'put')}
async function imageDelete(id){await localImageDelete(id);photoChanged(id,'delete')}
async function imageGet(id){
  if(!syncState.photos[id]){
    try{const response=await request('api/photos/'+encodeURIComponent(id));if(response.ok)return URL.createObjectURL(await response.blob())}catch{}
  }
  return localImageGet(id);
}
async function photoSource(exercise){if(exercise.imageMode==='none')return null;if(exercise.imageMode==='custom'){try{return await imageGet(exercise.id)}catch{return null}}return exercise.image||null}
async function openPhoto(id){active=id;const found=getExercise(id);if(!found)return;photoDialog.showModal();$('#photo-title').textContent=found.exercise.name;const source=await photoSource(found.exercise);const img=$('#photo');img.hidden=!source;$('#no-photo').hidden=!!source;if(source){img.src=source;img.alt=`תמונה של ${found.exercise.name}`}else img.removeAttribute('src')}
$('#edit-photo').addEventListener('click',async()=>{const found=getExercise(active);if(!found)return;const source=await photoSource(found.exercise);if(!source){photoDialog.close();openPasteDialog({kind:'exercise',id:active});return}
  askConfirm('האם למחוק את התמונה הנוכחית?',async()=>{const id=active;const f=getExercise(id);if(!f)return;f.exercise.imageMode='none';try{await imageDelete(id)}catch{}save();photoDialog.close();openPasteDialog({kind:'exercise',id})})
});
function openPasteDialog(target){pasteTarget=target;$('#paste-title').textContent=target.kind==='form'?'תמונה לתרגיל':'תמונה חדשה';$('#paste-status').textContent='';$('#paste-zone').textContent='אפשר גם לגעת כאן לחיצה ארוכה ולבחור ״הדבק״';pasteDialog.showModal()}
$('#form-photo-button').addEventListener('click',async()=>{
  const existing=formExercise&&getExercise(formExercise)?.exercise;
  if(existing&&await photoSource(existing)){
    await openPhoto(existing.id);
    return;
  }
  openPasteDialog({kind:'form'});
});
function isImage(file){return file&&file.type&&file.type.startsWith('image/')}
async function consumeFile(file){if(!isImage(file)){$('#paste-status').textContent='לא נמצאה תמונה. נסה שוב או בחר קובץ תמונה.';return}
  try{const data=await shrinkImage(file);if(pasteTarget.kind==='form'){pendingImage=data;$('#form-photo-status').textContent='התמונה מוכנה לשמירה עם התרגיל'}else{const found=getExercise(pasteTarget.id);if(!found)return;await imagePut(found.exercise.id,data);found.exercise.imageMode='custom';save();pasteDialog.close();if(active===found.exercise.id)await openPhoto(found.exercise.id);return}pasteDialog.close()}
  catch{$('#paste-status').textContent='לא הצלחתי לשמור את התמונה. נסה תמונה אחרת.'}
}
function shrinkImage(file){return new Promise((resolve,reject)=>{const reader=new FileReader();reader.onerror=()=>reject(reader.error);reader.onload=()=>{const image=new Image();image.onerror=()=>reject(new Error('image'));image.onload=()=>{const factor=Math.min(1,1200/Math.max(image.width,image.height));const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(image.width*factor));canvas.height=Math.max(1,Math.round(image.height*factor));canvas.getContext('2d').drawImage(image,0,0,canvas.width,canvas.height);resolve(canvas.toDataURL('image/jpeg',.82))};image.src=reader.result};reader.readAsDataURL(file)})}
$('#paste-zone').addEventListener('paste',e=>{const file=Array.from(e.clipboardData?.items||[]).find(x=>x.type.startsWith('image/'))?.getAsFile();if(file){e.preventDefault();consumeFile(file)}});
$('#paste-button').addEventListener('click',async()=>{if(!navigator.clipboard?.read){$('#paste-status').textContent='גע במקום ההדבקה לחיצה ארוכה ובחר ״הדבק״.';$('#paste-zone').focus();return}try{for(const item of await navigator.clipboard.read()){const type=item.types.find(t=>t.startsWith('image/'));if(type){await consumeFile(await item.getType(type));return}}$('#paste-status').textContent='אין תמונה מועתקת כרגע.'}catch{$('#paste-status').textContent='גע במקום ההדבקה לחיצה ארוכה ובחר ״הדבק״.';$('#paste-zone').focus()}});
$('#choose-photo').addEventListener('click',()=>$('#photo-file').click());
$('#photo-file').addEventListener('change',e=>{if(e.target.files[0])consumeFile(e.target.files[0]);e.target.value=''});
render();
if('serviceWorker' in navigator&&(location.protocol==='https:'||location.hostname==='localhost'))window.addEventListener('load',()=>navigator.serviceWorker.register('./sw.js').catch(()=>{}));
