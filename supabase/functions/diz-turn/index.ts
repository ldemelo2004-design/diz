// DIZ-only TURN credentials. Requires a private, operator-authorized coturn service.
const origin="https://ldemelo2004-design.github.io";
Deno.serve(async(req)=>{
 const cors={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin","Cache-Control":"no-store","Content-Type":"application/json"};
 const send=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:cors});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST"||req.headers.get("origin")!==origin)return send({code:"NOT_ALLOWED"},405);
 const auth=req.headers.get("authorization")||"";
 if(!auth.startsWith("Bearer "))return send({code:"UNAUTHORIZED"},401);
 const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_ANON_KEY")||"";
 if(!url||!key)return send({code:"UNAVAILABLE"},503);
 try{
  const headers={authorization:auth,apikey:key,"Content-Type":"application/json"};
  const authRes=await fetch(url+"/auth/v1/user",{headers,signal:AbortSignal.timeout(8000)});
  if(!authRes.ok)return send({code:"UNAUTHORIZED"},401);
  const user=await authRes.json();if(typeof user.id!=="string")return send({code:"UNAUTHORIZED"},401);
  const secret=Deno.env.get("DIZ_TURN_SHARED_SECRET"),urls=(Deno.env.get("DIZ_TURN_URLS")||"").split(",").map(s=>s.trim()).filter(Boolean);
  if(!secret||!urls.length||urls.length>4||urls.some(s=>!/^turns?:[a-zA-Z0-9.-]+(?::[0-9]{1,5})?(?:\\?transport=(?:udp|tcp))?$/.test(s)))return send({code:"TURN_NOT_CONFIGURED"},503);
  const grant=await fetch(url+"/rest/v1/rpc/absolute_turn_grant",{method:"POST",headers,body:"{}",signal:AbortSignal.timeout(8000)});
  if(!grant.ok)return send({code:"NOT_ELIGIBLE"},403);
  const expires=Math.floor(Date.now()/1000)+600,username=expires+":"+user.id;
  const keyData=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-1"},false,["sign"]);
  const raw=await crypto.subtle.sign("HMAC",keyData,new TextEncoder().encode(username));
  const credential=btoa(String.fromCharCode(...new Uint8Array(raw)));
  return send({iceServers:[{urls,username,credential}],expiresAt:expires});
 }catch{return send({code:"UNAVAILABLE"},503)}
});
