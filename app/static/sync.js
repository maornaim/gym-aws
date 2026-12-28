// Keeps the plan on this device in sync with the server.
// localStorage and IndexedDB stay the first copy, so the app also works without a connection.
const SYNC_STORAGE=`ya-imon-sync-v1-user-${USER_ID}`;
const SYNC_DELAY=800;
const RETRY_DELAY=30000;

class LoginRequired extends Error{}
class PlanRejected extends Error{}

// version: the last server version this device saw, or null before the first sync.
// photos: photo uploads and deletions that the server has not received yet.
let syncState={version:null,dirty:false,photos:{}};
try{syncState={...syncState,...JSON.parse(localStorage.getItem(SYNC_STORAGE)||'{}')}}catch{}

// Identifies this browser tab, also after a reload.
let clientId=null;
try{clientId=sessionStorage.getItem(SYNC_STORAGE)}catch{}
clientId ||= crypto.randomUUID();
try{sessionStorage.setItem(SYNC_STORAGE,clientId)}catch{}

let changeCount=0,syncTimer=null,syncing=false,syncAgain=false;

function storeSyncState(){try{localStorage.setItem(SYNC_STORAGE,JSON.stringify(syncState))}catch{}}
function scheduleSync(delay=SYNC_DELAY){clearTimeout(syncTimer);syncTimer=setTimeout(sync,delay)}
function planChanged(){changeCount++;syncState.dirty=true;storeSyncState();scheduleSync()}
function photoChanged(id,action){changeCount++;syncState.photos[id]={action,change:changeCount};storeSyncState();scheduleSync()}
function hasPendingChanges(){return syncState.dirty||Object.keys(syncState.photos).length>0}

async function request(path,options={}){
  const response=await fetch(path,{...options,headers:{...options.headers,'X-User-Id':USER_ID}});
  if(response.status===401)throw new LoginRequired();
  return response;
}

async function fetchPlan(){
  const response=await request('api/plan');
  if(!response.ok)throw new Error('The plan is not available');
  return response.json();
}

function applyPlan(plan){
  state={sections:plan.sections,tracking:plan.tracking};
  syncState.version=plan.version;syncState.dirty=false;storeSyncState();
  try{localStorage.setItem(STORAGE,JSON.stringify(state))}catch{}
  render();
}

function dataUrlToBlob(dataUrl){
  const bytes=Uint8Array.from(atob(dataUrl.split(',')[1]),c=>c.charCodeAt(0));
  return new Blob([bytes],{type:'image/jpeg'});
}

async function pushPhotos(){
  for(const [id,pending] of Object.entries(syncState.photos)){
    const path='api/photos/'+encodeURIComponent(id);
    const data=pending.action==='put'?await localImageGet(id):null;
    if(pending.action==='delete'||data){
      const response=await request(path,data?{method:'PUT',headers:{'Content-Type':'image/jpeg'},body:dataUrlToBlob(data)}:{method:'DELETE'});
      if(response.status>=500)throw new Error('The photo was not saved');
    }
    // A newer change to the same photo stays in the queue.
    if(syncState.photos[id]?.change===pending.change){delete syncState.photos[id];storeSyncState()}
  }
}

async function pullPlan(){
  const editing=()=>document.querySelector('dialog[open]')||document.activeElement?.matches('input')||dragSession;
  const changesBefore=changeCount,plan=await fetchPlan();
  // First use: the server has no plan yet, so upload the one on this device.
  if(plan.version===0){syncState.version=0;syncState.dirty=true;storeSyncState();syncAgain=true;return}
  if(plan.version===syncState.version)return;
  if(syncState.version!==null){
    if(changeCount!==changesBefore){syncAgain=true;return}
    if(editing()){scheduleSync(RETRY_DELAY);return}
  }
  applyPlan(plan);
}

async function pushPlan(){
  const sentChange=changeCount;
  const response=await request('api/plan',{method:'PUT',headers:{'Content-Type':'application/json'},body:JSON.stringify({version:syncState.version,clientId,sections:state.sections,tracking:state.tracking})});
  if(response.status===409)return resolveConflict();
  if(response.status===400||response.status===413)throw new PlanRejected();
  if(!response.ok)throw new Error('The plan was not saved');
  syncState.version=(await response.json()).version;
  if(changeCount===sentChange)syncState.dirty=false;else syncAgain=true;
  storeSyncState();
}

function askConflict(){return new Promise(resolve=>{
  let keepLocal=null;
  const no=$('#confirm-no'),refuse=()=>{keepLocal=false};
  no.addEventListener('click',refuse,{once:true});
  confirmDialog.addEventListener('close',()=>{no.removeEventListener('click',refuse);resolve(keepLocal)},{once:true});
  askConfirm('התוכנית עודכנה גם במכשיר אחר. להשאיר את מה שמופיע כאן ולוותר על השינויים מהמכשיר האחר?',()=>{keepLocal=true},'שינויים בשני מכשירים');
})}

async function resolveConflict(){
  const plan=await fetchPlan();
  // The last save came from this tab and only its answer was lost, so nothing conflicts.
  if(plan.savedBy===clientId){syncState.version=plan.version;storeSyncState();syncAgain=true;return}
  if(document.querySelector('dialog[open]'))throw new Error('Another dialog is open');
  const keepLocal=await askConflict();
  if(keepLocal===null)throw new Error('The conflict is not resolved');
  if(keepLocal){syncState.version=plan.version;storeSyncState();syncAgain=true}
  else applyPlan(plan);
}

async function sync(){
  if(syncing){syncAgain=true;return}
  syncing=true;clearTimeout(syncTimer);
  try{
    do{
      syncAgain=false;
      await pushPhotos();
      if(syncState.dirty&&syncState.version!==null)await pushPlan();else await pullPlan();
    }while(syncAgain);
    if(!hasPendingChanges())note.textContent='העדכונים שלך שמורים בענן.';
  }catch(error){
    // The home page shows the login, or the plan of the user who is logged in now.
    if(error instanceof LoginRequired)location.href='./';
    else if(error instanceof PlanRejected)note.textContent='השרת לא קיבל את העדכון. השינויים נשמרו רק במכשיר הזה.';
    else{note.textContent='אין חיבור לשרת. השינויים נשמרו במכשיר ויסונכרנו בהמשך.';scheduleSync(RETRY_DELAY)}
  }finally{syncing=false}
}

async function logout(){
  await sync();
  if(hasPendingChanges()){note.textContent='אי אפשר להתנתק לפני שהשינויים מסונכרנים. בדוק את החיבור ונסה שוב.';return}
  try{await fetch('logout',{method:'POST'})}catch{note.textContent='ההתנתקות נכשלה. בדוק את החיבור ונסה שוב.';return}
  localStorage.removeItem(STORAGE);localStorage.removeItem(SYNC_STORAGE);
  try{await localImagesClear()}catch{}
  location.href='login';
}

$('#logout').addEventListener('click',logout);
window.addEventListener('online',()=>scheduleSync(0));
document.addEventListener('visibilitychange',()=>{if(!document.hidden)scheduleSync(0)});
sync();
