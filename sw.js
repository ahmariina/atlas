/* ATLAS: cache only public, explicitly listed static assets. */
const CACHE='atlas-static-v1';
const ROOT=new URL(self.registration.scope);
const url=p=>new URL(p,ROOT).href;
const OFFLINE=url('offline.html');
const STATIC=new Set([OFFLINE,url('icon.svg?v=3'),url('icon-180.png?v=3'),url('icon-192.png?v=3'),url('icon-512.png?v=3'),url('manifest.webmanifest?v=3')]);
const HOME=new Set([ROOT.pathname,ROOT.pathname+'index.html']);
self.addEventListener('install',event=>{event.waitUntil((async()=>{const cache=await caches.open(CACHE);await cache.add(new Request(OFFLINE,{cache:'reload',credentials:'omit'}));await Promise.allSettled([...STATIC].filter(x=>x!==OFFLINE).map(x=>cache.add(new Request(x,{cache:'reload',credentials:'omit'}))));await self.skipWaiting()})())});
self.addEventListener('activate',event=>{event.waitUntil((async()=>{for(const key of await caches.keys())if(key.startsWith('atlas-static-')&&key!==CACHE)await caches.delete(key);await self.clients.claim()})())});
self.addEventListener('fetch',event=>{const req=event.request,u=new URL(req.url);if(req.method!=='GET'||u.origin!==ROOT.origin||req.headers.has('authorization'))return;
 // Never cache HTML with authentication callbacks, Supabase API responses, or user media.
 if(req.mode==='navigate'&&HOME.has(u.pathname)){event.respondWith((async()=>{try{return await fetch(req,{cache:'no-store'})}catch(e){const cache=await caches.open(CACHE);return await cache.match(OFFLINE)||new Response('ATLAS: для загрузки библиотеки нужен интернет.',{status:503,headers:{'Content-Type':'text/plain; charset=utf-8'}})}})());return}
 if(STATIC.has(u.href)){event.respondWith((async()=>{const cache=await caches.open(CACHE);try{const response=await fetch(req,{cache:'no-cache'});if(response.ok&&response.type==='basic')await cache.put(req,response.clone());return response}catch(e){return await cache.match(req)||Response.error()}})())}
});
