import { createClient } from "npm:@supabase/supabase-js@2.120.0";
const origin="https://ahmariina.github.io";
const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json","Cache-Control":"no-store","Vary":"Origin"};
const response=(status,body)=>new Response(JSON.stringify(body),{status,headers});
const opts={auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}};
async function eraseOwnedMedia(bucket,uid){
  async function walk(prefix,depth=0){
    if(depth>8)throw Error("media-depth");
    for(let page=0;page<200;page++){
      const {data,error}=await bucket.list(prefix,{limit:100,offset:0,sortBy:{column:"name",order:"asc"}});
      if(error)throw error;
      if(!data?.length)return;
      const files=[];
      for(const item of data){
        if(!item.name||item.name.includes("/")||item.name==="."||item.name==="..")throw Error("invalid-object");
        const path=prefix+"/"+item.name;
        if(item.id===null&&item.metadata===null)await walk(path,depth+1);
        else files.push(path);
      }
      if(files.length){const {error}=await bucket.remove(files);if(error)throw error;}
    }
    throw Error("media-limit");
  }
  await walk(uid);
}
Deno.serve(async req=>{
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
  if(req.method!=="POST")return response(405,{error:"method"});
  if(req.headers.get("origin")&&req.headers.get("origin")!==origin)return response(403,{error:"origin"});
  const token=(req.headers.get("authorization")||"").match(/^Bearer (\S+)$/i)?.[1];
  if(!token)return response(401,{error:"session"});
  let verifier,confirmed=false,mediaStarted=false;
  try{
    const url=Deno.env.get("SUPABASE_URL"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=Deno.env.get("SUPABASE_ANON_KEY");
    if(!url||!service||!anon)return response(503,{error:"unavailable"});
    const admin=createClient(url,service,opts);
    const {data:userData,error:userError}=await admin.auth.getUser(token);
    const user=userData?.user;
    if(userError||!user?.email||!/^[-a-f0-9]{36}$/i.test(user.id))return response(401,{error:"session"});
    const body=await req.json().catch(()=>null);
    if(!body||body.confirm!=="DELETE"||typeof body.password!=="string"||!body.password.length||body.password.length>1024)return response(400,{error:"confirmation"});
    verifier=createClient(url,anon,opts);
    const {data:verified,error:verifyError}=await verifier.auth.signInWithPassword({email:user.email,password:body.password});
    if(verifyError||verified?.user?.id!==user.id||!verified.session)return response(403,{error:"password"});
    confirmed=true;
    mediaStarted=true;
    await eraseOwnedMedia(admin.storage.from("atlas-media"),user.id);
    const {error}=await admin.auth.admin.deleteUser(user.id,false);
    if(error)throw error;
    return response(200,{deleted:true});
  }catch(e){return response(503,{error:mediaStarted?"deletion_incomplete":"unavailable"});}
  finally{if(confirmed&&verifier){try{await verifier.auth.signOut({scope:"local"});}catch(e){}}}
});
