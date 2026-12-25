/* Atlas: cache only known public application files; never user data or auth callbacks. */
const CACHE='atlas-static-v49';
const ROOT=new URL(self.registration.scope);
const url=p=>new URL(p,ROOT).href;
const HOME=url('index.html'),OFFLINE=url('offline.html');
const STATIC=new Set([OFFLINE,url('connection.html'),url('icon.svg?v=3'),url('icon-180.png?v=3'),url('icon-192.png?v=3'),url('icon-512.png?v=3'),url('manifest.webmanifest?v=3')]);
const HOME_PATHS=new Set([ROOT.pathname,ROOT.pathname+'index.html']);
const SDK=url('vendor/supabase-js-2.120.0.js');
async function network(req,ms=8500,complete=false){const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),ms);try{const res=await fetch(req,{signal:controller.signal});if(complete&&res.ok)await res.clone().arrayBuffer();return res}finally{clearTimeout(timer)}}
function validHtml(res){return res.ok&&res.type==='basic'&&/text\/html/i.test(res.headers.get('content-type')||'')}
async function store(cache,key,res){try{await cache.put(key,res.clone())}catch(e){}}

async function precache(cache,key,required=false){const res=await network(new Request(key,{cache:'reload',credentials:'omit'}),12000,true);if(!res.ok||(key===HOME&&!validHtml(res))||(key===SDK&&!/javascript/i.test(res.headers.get('content-type')||''))){if(required)throw Error('Required Atlas file unavailable');return}if(required)await cache.put(key,res);else await store(cache,key,res)}
self.addEventListener('install',event=>{event.waitUntil((async()=>{const cache=await caches.open(CACHE);await Promise.all([precache(cache,HOME,true),precache(cache,SDK,true)]);await Promise.allSettled([...STATIC].map(p=>precache(cache,p)));await self.skipWaiting()})())});
self.addEventListener('activate',event=>{event.waitUntil((async()=>{await self.clients.claim();for(const key of await caches.keys())if(key.startsWith('atlas-static-')&&key!==CACHE)await caches.delete(key)})())});
self.addEventListener('fetch',event=>{const req=event.request,u=new URL(req.url);if(req.method!=='GET'||req.headers.has('authorization'))return;
 if(u.origin===ROOT.origin&&req.mode==='navigate'&&HOME_PATHS.has(u.pathname)){
  // Always pass actual auth callback URLs through the network, never cache them.
  const publicNav=!u.search||/^\?retry=\d+$/.test(u.search);
  event.respondWith((async()=>{const cache=await caches.open(CACHE);try{const res=await network(new Request(req,{cache:'no-cache'}),6500,true);if(validHtml(res)){if(!u.search)await store(cache,HOME,res);return res}if(res.status<500)return res;throw Error('Host unavailable')}catch(e){if(publicNav){const shell=await cache.match(HOME);if(shell)return shell}return await cache.match(OFFLINE)||new Response('<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><body style="background:#11121b;color:white;font:16px system-ui;padding:30px"><h1>Atlas</h1><p>Не удалось открыть приложение. Проверь подключение и попробуй снова.</p><a style="color:#c6b7ff" href="./?retry=1">Повторить</a></body>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8'}})}})());return
 }
 if(u.origin===ROOT.origin&&STATIC.has(u.href)){event.respondWith((async()=>{const cache=await caches.open(CACHE);try{const res=await network(req);if(res.ok&&res.type==='basic')await store(cache,req,res);return res}catch(e){return await cache.match(req)||Response.error()}})());return}
 // Immutable, version-pinned local SDK: use cache immediately, never wait for an external CDN.
 if(u.href===SDK&&req.destination==='script'){event.respondWith((async()=>{const cache=await caches.open(CACHE);const cached=await cache.match(SDK);if(cached)return cached;try{const res=await network(req,12000,true);if(res.ok&&res.type==='basic'&&/javascript/i.test(res.headers.get('content-type')||''))await store(cache,SDK,res);return res}catch(e){return Response.error()}})())}
});

/* Web Push: never display private comment text on the lock screen. */
self.addEventListener('push',event=>{
 let p={};try{p=event.data?.json()||{}}catch(e){}
 const title=typeof p.title==='string'?p.title.slice(0,100):'Atlas';
 const body=typeof p.body==='string'?p.body.slice(0,200):'Открой приложение, чтобы посмотреть уведомления.';
 const kind=['comment','update','test','founder_stats'].includes(p.kind)?p.kind:'notice';
 const id=typeof p.id==='string'&&/^[a-f0-9-]{36}$/i.test(p.id)?p.id:'';
 event.waitUntil(self.registration.showNotification(title,{body,icon:url('icon-192.png?v=3'),badge:url('icon-192.png?v=3'),tag:id?'atlas-'+kind+'-'+id:undefined,data:{kind,id}}));
});
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{
 const founder=event.notification.data?.kind==='founder_stats';
 const target=new URL(founder?'./#founder-stats':'./#notifications',ROOT).href;
 const windows=await self.clients.matchAll({type:'window',includeUncontrolled:true});
 const client=windows.find(c=>{const u=new URL(c.url);return u.origin===ROOT.origin&&HOME_PATHS.has(u.pathname)});
 if(client){try{await client.focus();client.postMessage({type:founder?'atlas-founder-stats-open':'atlas-notifications-open'});return}catch(e){}}
 await self.clients.openWindow(target)
 })());
});
