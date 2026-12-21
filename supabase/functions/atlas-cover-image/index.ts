const hosts=new Set(["www.litres.ru","litres.ru","cdn.litres.ru","img.litres.ru","akonit.net","content.img-gorod.ru","www.books.am","s.f.kz","www.moscowbooks.ru","libroroom.ru","booqua.de","mirknig.eu","covers.openlibrary.org","books.google.com","books.googleusercontent.com"]);
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store"};
const MAX=4*1024*1024;
function json(body,status=200){return new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}})}
function allowed(raw){try{const u=new URL(raw);return raw.length<=2048&&u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&hosts.has(u.hostname)&&(/\.(?:jpe?g|png|webp)$/i.test(u.pathname)||(["books.google.com","books.googleusercontent.com"].includes(u.hostname)&&u.pathname==="/books/content"))?u:null}catch{return null}}
Deno.serve(async req=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const authorization=req.headers.get("authorization")||"";
  if(!/^Bearer [^ ]+$/.test(authorization))return json({error:"Unauthorized"},401);
  const auth=await fetch(Deno.env.get("SUPABASE_URL")+"/auth/v1/user",{headers:{authorization,apikey:Deno.env.get("SUPABASE_ANON_KEY")||""},signal:AbortSignal.timeout(5000)});
  if(!auth.ok)return json({error:"Unauthorized"},401);
  const user=await auth.json();if(!user.id)return json({error:"Unauthorized"},401);
  const body=await req.text();if(body.length>3000)return json({error:"Invalid request"},400);
  const raw=JSON.parse(body).url;let u=typeof raw==="string"?allowed(raw):null;
  if(!u)return json({error:"Unsupported cover URL"},400);
  const signal=AbortSignal.timeout(9000);
  let response;
  for(let i=0;i<4;i++){
   response=await fetch(u,{redirect:"manual",signal,headers:{Accept:"image/jpeg,image/png,image/webp"}});
   if(![301,302,303,307,308].includes(response.status))break;
   const location=response.headers.get("location");await response.body?.cancel();
   u=location?allowed(new URL(location,u).href):null;if(!u)return json({error:"Unsupported redirect"},400);
  }
  if(!response?.ok||!response.body)return json({error:"Cover unavailable"},422);
  if(Number(response.headers.get("content-length"))>MAX){await response.body.cancel();return json({error:"Cover too large"},413)}
  const type=(response.headers.get("content-type")||"").split(";")[0].trim().toLowerCase();
  if(!["image/jpeg","image/png","image/webp"].includes(type)){await response.body.cancel();return json({error:"Not a supported image"},415)}
  const reader=response.body.getReader(),chunks=[];let total=0;
  while(true){const {done,value}=await reader.read();if(done)break;total+=value.length;if(total>MAX){await reader.cancel();return json({error:"Cover too large"},413)}chunks.push(value)}
  const bytes=new Uint8Array(total);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.length}
  const jpeg=bytes[0]===255&&bytes[1]===216&&bytes[2]===255,png=bytes[0]===137&&bytes[1]===80&&bytes[2]===78&&bytes[3]===71,webp=String.fromCharCode(...bytes.slice(0,4))==="RIFF"&&String.fromCharCode(...bytes.slice(8,12))==="WEBP";
  if(!(type==="image/jpeg"&&jpeg||type==="image/png"&&png||type==="image/webp"&&webp))return json({error:"Invalid image"},415);
  let binary="";for(let i=0;i<bytes.length;i+=16384)binary+=String.fromCharCode(...bytes.subarray(i,i+16384));
  return json({data:"data:"+type+";base64,"+btoa(binary)});
 }catch{return json({error:"Cover unavailable"},422)}
});