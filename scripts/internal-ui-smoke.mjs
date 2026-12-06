import assert from 'node:assert/strict';
import {chromium} from 'playwright';
// Test-only browser fixture. Every request to the hosted backend is intercepted;
// no test users, credentials, messages or mutations ever reach Supabase.
const project='wbathqdmfrivlgoiqlli';
const id='10000000-0000-4000-8000-000000000001';
const other='10000000-0000-4000-8000-000000000002';
const now=Math.floor(Date.now()/1000);
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const user={id,aud:'authenticated',role:'authenticated',email:'fixture@example.invalid',app_metadata:{provider:'email',providers:['email']},user_metadata:{},created_at:new Date().toISOString()};
const session={access_token:enc({alg:'HS256',typ:'JWT'})+'.'+enc({sub:id,aud:'authenticated',role:'authenticated',exp:now+3600})+'.fixture-not-a-real-signature',refresh_token:'fixture-not-a-real-token',token_type:'bearer',expires_in:3600,expires_at:now+3600,user};
const profile={id,username:'fixture',display_name:'Perfil de teste',age:25,bio:'Descrição',avatar_url:null,gender:'unspecified',languages:['pt'],interests:['music'],intention:'conversation',revision:1};
let filter={min_age:18,max_age:90,gender:'any',language:'',interest:'',online_only:false,revision:1},conflict=true,saves=0;
const browser=await chromium.launch({headless:true});
const context=await browser.newContext({viewport:{width:360,height:780},serviceWorkers:'block'});
const errors=[];
await context.routeWebSocket('wss://'+project+'.supabase.co/**',ws=>ws.close());
await context.addInitScript(({key,session})=>localStorage.setItem(key,JSON.stringify(session)),{key:'diz.auth.'+project,session});
await context.route('https://'+project+'.supabase.co/**',async route=>{
 const req=route.request(),url=new URL(req.url()),path=url.pathname;
 const headers={'access-control-allow-origin':'*','access-control-allow-methods':'GET,POST,PATCH,DELETE,OPTIONS','access-control-allow-headers':'*','content-type':'application/json'};
 const send=(value,status=200)=>route.fulfill({status,headers,body:JSON.stringify(value)});
 if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
 if(path==='/auth/v1/user')return send(user);
 if(path==='/rest/v1/diz_profiles')return send(profile);
 if(path==='/rest/v1/diz_filters')return send({min_age:18,max_age:90,revision:1});
 const rpc=path.split('/').pop(),data=req.postDataJSON()||{},action=data.p_action;
 if(rpc==='apex_moderation')return send({admin:false,restricted:false,sanctions:[]});
 if(rpc==='nexus_profile')return send(action==='heartbeat'?{ok:true}:{profile,privacy:{show_online:true,allow_unknown:false,revision:0}});
 if(rpc==='nexus_discover'){
  if(action==='get')return send(filter);
  if(action==='save'){saves++;if(conflict){conflict=false;filter={...filter,revision:2};return send({code:'40001',message:'Revision conflict',details:null,hint:null},409)}filter={...data.p_data,revision:3};return send(filter)}
  return send([]);
 }
 if(rpc==='diz_live')return send({state:'idle',server_now:new Date().toISOString()});
 if(rpc==='nexus_social')return send([]);
 if(rpc==='nexus_photos')return send([]);
 if(rpc==='nexus_messages'&&action==='list')return send([{id:'10000000-0000-4000-8000-000000000003',partner_id:other,display_name:'Conversa de teste',username:'fixture_other',last_body:'Olá',last_at:new Date().toISOString(),unread:1}]);
 if(rpc==='apex_tools'&&action==='thread_preferences')return send({code:'XX000',message:'Fixture preference service unavailable'},500);
 return send({code:'TEST_UNHANDLED',message:'Unhandled fixture request '+path},500);
});
try{
 const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));
 await page.goto('http://127.0.0.1:4173/diz/');
 await page.getByRole('navigation',{name:'Navegação principal'}).waitFor({timeout:15000});
 assert.ok(await page.getByRole('heading',{name:/Uma conversa.*muda tudo/i}).isVisible());
 await page.getByRole('button',{name:'Descobrir',exact:true}).click();
 await page.getByRole('button',{name:'Filtros',exact:true}).click();
 const dialog=page.getByRole('dialog',{name:'Filtros'});
 await dialog.getByLabel('Idade mínima').fill('23');
 await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();
 await dialog.getByText(/Revise suas escolhas/).waitFor();
 assert.equal(await dialog.getByLabel('Idade mínima').inputValue(),'23');
 await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();
 await dialog.waitFor({state:'hidden'});
 assert.equal(saves,2);assert.equal(filter.min_age,23);
 await page.getByRole('button',{name:'Filtros',exact:true}).click();
 assert.equal(await dialog.getByLabel('Idade mínima').inputValue(),'23');
 await dialog.getByRole('button',{name:'Fechar',exact:true}).click();
 await page.getByRole('button',{name:'Conversas',exact:true}).click();
 await page.getByText('Conversa de teste',{exact:true}).waitFor();
 await page.getByRole('button',{name:'Perfil',exact:true}).click();
 await page.getByRole('button',{name:'Editar perfil',exact:true}).click();
 await page.getByLabel('Nome',{exact:true}).waitFor();
 assert.equal(await page.getByLabel('Nome',{exact:true}).inputValue(),'Perfil de teste');
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'internal horizontal overflow');
 assert.deepEqual(errors,[]);
 console.log('PASS: isolated UI fixture — account loading, filter conflict recovery and persistence, inbox survives preference failure, profile navigation');
}finally{await context.close();await browser.close()}
