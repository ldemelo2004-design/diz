import {createClient} from "npm:@supabase/supabase-js@2.89.0";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Cache-Control":"no-store"};
function response(body:unknown,status=200){return new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}})}
Deno.serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST")return response({code:"METHOD"},405);
 const token=req.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];if(!token)return response({code:"UNAUTHORIZED"},401);
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_ANON_KEY"),secret=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||new URL(url).hostname!=="wbathqdmfrivlgoiqlli.supabase.co"||!key||!secret)return response({code:"CONFIG"},503);
 const options={auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}};
 const auth=createClient(url,key,options);const admin=createClient(url,secret,options);
 try{
  const {data:{user},error}=await auth.auth.getUser(token);
  if(error||!user?.email)return response({code:"UNAUTHORIZED"},401);
  const body=await req.json();
  if(body?.confirmation!=="EXCLUIR"||typeof body.password!=="string"||body.password.length<1||body.password.length>1024)return response({code:"CONFIRMATION_REQUIRED"},400);
  const login=await auth.auth.signInWithPassword({email:user.email,password:body.password});
  if(login.error||login.data.user?.id!==user.id||!login.data.session)return response({code:"REAUTHENTICATION_REQUIRED"},403);
  // Never accept a target ID from the caller. Inventory uses server-side ownership, not a guessed path.
  for(let attempt=0;attempt<20;attempt++){
   const {data:objects,error:listError}=await admin.rpc("diz_account_owned_objects",{p_user:user.id});
   if(listError||!Array.isArray(objects))return response({code:"INVENTORY_FAILED"},503);
   if(!objects.length){
    const revoked=await admin.auth.admin.signOut(login.data.session.access_token,"global");
    if(revoked.error)return response({code:"REVOCATION_FAILED"},503);
    const removed=await admin.auth.admin.deleteUser(user.id,false);
    if(removed.error)return response({code:"DELETE_FAILED"},503);
    return response({deleted:true});
   }
   const groups=new Map<string,string[]>();for(const o of objects){if(typeof o.bucket_id!=="string"||typeof o.name!=="string")return response({code:"INVENTORY_FAILED"},503);groups.set(o.bucket_id,[...(groups.get(o.bucket_id)||[]),o.name]);}
   for(const [bucket,paths] of groups){const {error:removeError}=await admin.storage.from(bucket).remove(paths);if(removeError)return response({code:"MEDIA_CLEANUP_FAILED"},503)}
  }
  return response({code:"CLEANUP_INCOMPLETE"},503);
 }catch{return response({code:"DELETE_FAILED"},503)}
});
