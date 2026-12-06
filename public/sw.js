// Static offline fallback only. No API, token, private media, message or HTML navigation cache.
const CACHE='diz-apex-static-v1';
const OFFLINE=new URL('offline.html',self.registration.scope).href;
self.addEventListener('install',event=>{event.waitUntil(caches.open(CACHE).then(cache=>cache.add(OFFLINE)))});
self.addEventListener('activate',event=>{event.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('diz-apex-static-')&&k!==CACHE).map(k=>caches.delete(k)))))});
self.addEventListener('fetch',event=>{
 const r=event.request,u=new URL(r.url);
 if(r.method!=='GET'||u.origin!==self.location.origin||!u.href.startsWith(self.registration.scope)||u.search)return;
 if(r.mode==='navigate'){event.respondWith(fetch(r).catch(()=>caches.match(OFFLINE)));return}
 // Do not cache media, private requests, or navigation responses.
});
