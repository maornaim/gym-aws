const CACHE='ya-imon-v10';
const ASSETS=['./','./index.html','./styles.css','./app.js','./sync.js','./manifest.webmanifest','./icon.svg','./icon-180.png','./icon-512.png','./images/pullup.jpeg','./images/row.png','./images/bench.jpeg','./images/incline.jpeg','./images/overhead.jpeg','./images/fly.jpeg','./images/triceps.jpeg','./images/wbar.jpeg','./images/hammers.jpeg'];
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(ASSETS)).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
  if(e.request.method!=='GET')return;
  // Only the app shell is cached. Data and login pages always come from the server.
  const path=new URL(e.request.url).pathname;
  if(path.startsWith('/api/')||['/login','/register','/logout','/health','/ready'].includes(path))return;
  e.respondWith(fetch(e.request).then(response=>{
    if(response.ok&&!response.redirected&&new URL(e.request.url).origin===self.location.origin){
      const copy=response.clone();caches.open(CACHE).then(cache=>cache.put(e.request,copy));
    }
    return response;
  }).catch(()=>caches.match(e.request)));
});
