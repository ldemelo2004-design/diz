import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {mkdir} from 'node:fs/promises';
// Test-only browser fixture. Every request to the hosted backend is intercepted;
// no test users, credentials, messages or mutations ever reach Supabase.
const project='wbathqdmfrivlgoiqlli';
const id='10000000-0000-4000-8000-000000000001';
const other='10000000-0000-4000-8000-000000000002';
const now=Math.floor(Date.now()/1000);
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const user={id,aud:'authenticated',role:'authenticated',email:'fixture@example.invalid',app_metadata:{provider:'email',providers:['email']},user_metadata:{},created_at:new Date().toISOString()};
const session={access_token:enc({alg:'HS256',typ:'JWT'})+'.'+enc({sub:id,aud:'authenticated',role:'authenticated',exp:now+3600})+'.fixture-not-a-real-signature',refresh_token:'fixture-not-a-real-token',token_type:'bearer',expires_in:3600,expires_at:now+3600,user};
let fixtureRoomMessages=[],roomJoinAttempts=0,failRoomJoin=false;const profile={id,username:'fixture',display_name:'Perfil de teste',age:25,bio:'Descrição',avatar_url:null,gender:'unspecified',languages:['pt'],interests:['music'],intention:'conversation',revision:1};
const threadId='10000000-0000-4000-8000-000000000003';const archivedId='10000000-0000-4000-8000-000000000071',requestId='10000000-0000-4000-8000-000000000072',outgoingId='10000000-0000-4000-8000-000000000073';let archiveState=new Set([archivedId]);let requestRows=[{id:requestId,sender:other,recipient:id,display_name:'Solicitação recebida teste',username:'incoming',incoming:true,updated_at:new Date().toISOString()},{id:outgoingId,sender:id,recipient:other,display_name:'Solicitação enviada teste',username:'outgoing',incoming:false,updated_at:new Date().toISOString()}];let fixtureMessages=Array.from({length:28},(_,i)=>({seq:i+1,author:i%2?id:other,body:'Mensagem '+(i+1)+' — '+('texto de teste '.repeat(6)),created_at:new Date(now*1000+i*1000).toISOString(),reactions:[]}));
let filter={min_age:18,max_age:90,gender:'any',language:'',interest:'',online_only:false,revision:1},conflict=true,saves=0;
const city={id:'ibge:3537305',country:'Brasil',region:'São Paulo',city:'Penápolis',has_distance:true};let locationFixture={place:null,visible:false,revision:0},geoSaved={scope:'discover',country:'',region:'',place_id:null,radius_km:null,revision:0};
let photos={identity:null,gallery:[]},uploaded=0,fixtureImage=null,extra={genders:[],languages:[],interests:[],intention:'',language_mode:'any',interest_mode:'any'};
let liveFixture={base:{min_age:18,max_age:90,revision:0},geo:{scope:'text',country:'',region:'',place_id:null,radius_km:null,revision:0},extra:{...extra}};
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
 if(path==='/rest/v1/diz_profiles')return send(url.searchParams.get('id')==='eq.'+other?{...profile,id:other,username:'fixture_other',display_name:'Conversa de teste'}:profile);
 if(path==='/rest/v1/diz_filters')return send({min_age:18,max_age:90,revision:1});
 if(path.startsWith('/storage/v1/object/diz-profile-photos/')&&req.method()==='POST'){const b=req.postDataBuffer();assert.ok(b&&b.length>10);uploaded++;return send({Key:path.slice('/storage/v1/object/'.length)})}
 if(path.startsWith('/storage/v1/object/sign/')&&req.method()==='GET')return route.fulfill({status:fixtureImage?200:404,headers:{...headers,'content-type':'image/png'},body:fixtureImage||''});
 if(path.startsWith('/storage/v1/object/sign/diz-profile-photos/'))return send({signedURL:'/object/sign/diz-profile-photos/fixture.jpg?token=fixture'});
 const rpc=path.split('/').pop(),data=req.postDataJSON()||{},action=data.p_action;
 if(rpc==='apex_moderation')return send({admin:false,restricted:false,sanctions:[]});
 if(rpc==='sovereign_username'){if(action==='check')return send({available:data.p_data.username!=='fixture_other'});profile.username=data.p_data.username;profile.revision++;return send({username:profile.username})}
 if(rpc==='geo_rooms'){if(action==='join'){roomJoinAttempts++;if(failRoomJoin){failRoomJoin=false;return send({code:'XX000',message:'Fixture join failure'},500)}return send({key:'fixture',label:'Brasil'})}if(action==='heartbeat')return send({present:true});if(action==='list')return send({messages:fixtureRoomMessages,online:1});if(action==='send'){fixtureRoomMessages.push({id:1,author:id,display_name:profile.display_name,body:data.p_data.body,created_at:new Date().toISOString(),edited_at:null,reply_to:null,reply_body:null});return send({id:1})}if(action==='delete'){fixtureRoomMessages=[];return send({})}if(action==='leave')return send({});}
 if(rpc==='nexus_profile')return send(action==='heartbeat'?{ok:true}:{profile,privacy:{show_online:true,allow_unknown:false,revision:0}});
 if(rpc==='god_presence')return send(action==='status'?(data.p_data.ids||[]).filter(v=>v===other):{ok:true});
 if(rpc==='nexus_discover'){
  if(action==='online'){assert.equal(data.p_data.query,'');return send([{...profile,id:other,username:'online_fixture',display_name:'Pessoa online de teste',online:true}])}
  if(action==='search')return send([{...profile,id:other,username:'discovered_fixture',display_name:'Pessoa descoberta teste',online:false}]);
  if(action==='get')return send(filter);
  if(action==='save'){saves++;if(conflict){conflict=false;filter={...filter,revision:2};return send({code:'40001',message:'Revision conflict',details:null,hint:null},409)}filter={...data.p_data,revision:3};return send(filter)}
  return send([]);
 }
 if(rpc==='diz_live')return send({state:'idle',server_now:new Date().toISOString()});
 if(rpc==='nexus_social'&&action==='request_summary')return send({incoming:requestRows.filter(r=>r.incoming).length,rows:requestRows});if(rpc==='nexus_social'&&action==='requests')return send(requestRows);if(rpc==='nexus_social'&&['accept','decline','cancel'].includes(action)){const row=requestRows.find(r=>r.id===data.p_data.request_id);assert.ok(row);requestRows=requestRows.filter(r=>r.id!==row.id);return send({ok:true,conversation_id:action==='accept'?threadId:null})}if(rpc==='nexus_social')return send(action==='counts'?{followers:0,following:0,unread:1}:action==='notifications'?[{id:'fixture-notice',kind:'message',actor_id:other,subject:threadId,display_name:'Conversa de teste',read_at:null,created_at:new Date().toISOString()}]:[]);
 if(rpc==='absolute_video'&&action==='filter_get')return send({min_age:18,max_age:90,revision:0});
 if(path==='/functions/v1/diz-turn')return send({code:'TURN_NOT_CONFIGURED'},503);
 if(rpc==='absolute_geo'){if(action==='countries')return send(['Brasil']);if(action==='regions')return send(['São Paulo']);if(action==='cities')return send([city]);if(action==='place_get')return send(city);if(action==='profile_get')return send(locationFixture);if(action==='profile_save'){locationFixture={place:city,visible:data.p_data.visible,revision:locationFixture.revision+1};return send(locationFixture)}if(action==='filter_get')return send({...geoSaved,scope:data.p_data.scope});if(action==='filter_save'){geoSaved={...data.p_data,revision:geoSaved.revision+1};return send(geoSaved)}}
 if(rpc==='ascension_filters'){
  const scope=data.p_data.scope;if(scope==='live'){if(action==='get')return send(liveFixture);if(action==='save'){liveFixture={base:{...data.p_data.base,revision:liveFixture.base.revision+1},geo:{...data.p_data.geo,revision:liveFixture.geo.revision+1},extra:data.p_data.extra};return send(liveFixture)}}if(action==='get')return send({base:filter,geo:{...geoSaved,scope},extra});
  if(action==='save'){saves++;if(conflict){conflict=false;filter={...filter,revision:2};return send({code:'40001',message:'Revision conflict',details:null,hint:null},409)}filter={...data.p_data.base,revision:filter.revision+1};geoSaved={...data.p_data.geo,revision:geoSaved.revision+1};extra=data.p_data.extra||extra;return send({base:filter,geo:geoSaved,extra})}}
 if(rpc==='ascension_catalog'){if(action==='countries')return send(['Brasil','United States']);if(action==='regions')return send(data.p_data.country==='Brasil'?['São Paulo']:['New York']);if(action==='cities')return send({items:data.p_data.country==='Brasil'?[city]:[],next:null});if(action==='place_get')return send(city)}
 if(rpc==='ascension_photos'){if(action==='get')return send(photos);if(action==='set'){const d=data.p_data;let old_path=null;if(d.kind==='identity'){old_path=photos.identity;photos.identity=d.path;profile.avatar_url=d.path}else{old_path=photos.gallery.find(x=>x.slot===d.slot)?.path||null;photos.gallery=[...photos.gallery.filter(x=>x.slot!==d.slot),{slot:d.slot,path:d.path}]}return send({old_path,photos})}}
 if(rpc==='nexus_photos')return send([]);
 if(rpc==='absolute_message_extra'){if(action==='status')return send({typing:false,read_seq:null});if(action==='cleanup')return send([]);return send({ok:true})}
 if(rpc==='nexus_messages'&&action==='read')return send(fixtureMessages);
 if(rpc==='nexus_messages'&&['archive','unarchive'].includes(action)){if(action==='archive')archiveState.add(data.p_data.conversation_id);else archiveState.delete(data.p_data.conversation_id);return send([])}
 if(rpc==='nexus_messages'&&(action==='list'||action==='thread_get')){const rows=[{id:threadId,display_name:'Conversa de teste'},{id:archivedId,display_name:'Conversa guardada'}].map(row=>({...row,partner_id:other,username:'fixture_other',avatar_url:null,archived:archiveState.has(row.id),last_body:'Olá',last_at:new Date(now*1000).toISOString(),unread:1}));return send(action==='thread_get'?(rows.find(row=>row.id===data.p_data.conversation_id)||null):rows.filter(row=>row.archived===!!data.p_data.archived))}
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
 const dialog=page.getByRole('dialog',{name:'Filtros'});await dialog.getByLabel('Idade mínima').waitFor();assert.equal(await dialog.getByRole('button',{name:'Português',exact:true}).count(),0);assert.equal(await dialog.getByText('Interesses',{exact:true}).count(),0);
 await dialog.getByLabel('Idade mínima').fill('23');
 await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();
 await dialog.getByText(/Revise suas escolhas/).waitFor();
 assert.equal(await dialog.getByLabel('Idade mínima').inputValue(),'23');
 await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();
 await dialog.waitFor({state:'hidden'});
 assert.equal(saves,2);assert.equal(filter.min_age,23);assert.deepEqual(extra.languages,[]);assert.deepEqual(extra.interests,[]);
 await page.getByRole('button',{name:'Filtros',exact:true}).click();
 await dialog.getByLabel('Idade mínima').waitFor();assert.equal(await dialog.getByLabel('Idade mínima').inputValue(),'23');
 await dialog.getByRole('button',{name:'Fechar',exact:true}).click();
 await page.getByRole('button',{name:'Conversas',exact:true}).click();
 await page.getByText('Conversa de teste',{exact:true}).waitFor();
 await page.getByText('Conversa de teste',{exact:true}).click();
 const log=page.getByRole('log',{name:'Mensagens'});await log.getByText(/Mensagem 28 —/).waitFor();
 assert.equal(await page.getByText('Solicitações de conversa',{exact:false}).count(),0,'requests must not appear inside a thread');
 await log.evaluate(e=>{e.scrollTop=0;e.dispatchEvent(new Event('scroll'))});
 fixtureMessages.push({seq:29,author:other,body:'Nova mensagem sem interromper leitura',created_at:new Date().toISOString(),reactions:[]});
 await page.evaluate(()=>window.dispatchEvent(new Event('diz:inbox')));
 await log.getByText('Nova mensagem sem interromper leitura',{exact:true}).waitFor();
 assert.ok(await log.evaluate(e=>e.scrollTop<100),'incoming message interrupted old history');
 await page.getByRole('button',{name:'Ir para mensagens recentes'}).click();
 assert.ok(await log.evaluate(e=>e.scrollHeight-e.clientHeight-e.scrollTop<60),'jump to latest failed');
 const composer=page.locator('.native-thread .composer input');await composer.fill('Rascunho que deve sobreviver');await page.getByRole('button',{name:'Ver perfil',exact:true}).click();const publicProfile=page.getByRole('dialog',{name:'Perfil de Conversa de teste'});await publicProfile.waitFor();await publicProfile.getByRole('button',{name:'Voltar',exact:true}).click();assert.equal(await composer.inputValue(),'Rascunho que deve sobreviver');
 await page.locator('.thread-top .back').click();await page.getByText('Conversa de teste',{exact:true}).click();await composer.waitFor();assert.equal(await composer.inputValue(),'Rascunho que deve sobreviver');
 await mkdir('artifacts/native',{recursive:true});await page.screenshot({path:'artifacts/native/360-thread.png'});
 await page.locator('.thread-top .back').click();
 await page.getByText('Conversa de teste',{exact:true}).waitFor();assert.equal(await page.getByText('Conversa guardada',{exact:true}).count(),0);assert.equal(await page.getByText('Solicitação recebida teste',{exact:true}).count(),0);
 await page.getByLabel('Pesquisar conversas',{exact:true}).fill('Conversa');await page.getByRole('button',{name:'Conversas arquivadas',exact:true}).click();await page.getByRole('heading',{name:'Arquivadas',exact:true}).waitFor();await page.getByText('Conversa guardada',{exact:true}).waitFor();assert.equal(await page.getByText('Conversa de teste',{exact:true}).count(),0);assert.equal(await page.getByLabel('Pesquisar conversas',{exact:true}).count(),0);await page.screenshot({path:'artifacts/native/360-archive.png'});
 await page.getByText('Conversa guardada',{exact:true}).click();await page.locator('.native-thread').waitFor();await page.locator('.thread-top .back').click();await page.getByRole('heading',{name:'Arquivadas',exact:true}).waitFor();await page.getByRole('button',{name:'Opções de Conversa guardada',exact:true}).click();await page.getByRole('dialog',{name:'Opções de Conversa guardada'}).getByRole('button',{name:'Desarquivar',exact:true}).click();await page.getByText('Nenhuma conversa arquivada.',{exact:true}).waitFor();assert.equal(archiveState.has(archivedId),false);
 await page.getByRole('button',{name:'Voltar',exact:true}).click();assert.equal(await page.getByLabel('Pesquisar conversas',{exact:true}).inputValue(),'Conversa');await page.getByText('Conversa guardada',{exact:true}).waitFor();
 await page.getByRole('button',{name:'Solicitações de conversa',exact:true}).click();await page.getByRole('heading',{name:'Solicitações',exact:true}).waitFor();await page.getByText('Solicitação recebida teste',{exact:true}).waitFor();assert.equal(await page.getByText('Conversa de teste',{exact:true}).count(),0);assert.equal(await page.getByText('Solicitação enviada teste',{exact:true}).count(),0);await page.screenshot({path:'artifacts/native/360-requests-received.png'});await page.getByRole('button',{name:'Enviadas',exact:true}).click();await page.getByText('Solicitação enviada teste',{exact:true}).waitFor();assert.equal(await page.getByText('Solicitação recebida teste',{exact:true}).count(),0);await page.screenshot({path:'artifacts/native/360-requests-sent.png'});await page.getByRole('button',{name:'Cancelar solicitação',exact:true}).click();await page.getByText('Nenhuma solicitação enviada.',{exact:true}).waitFor();await page.getByRole('button',{name:/^Recebidas/}).click();await page.getByRole('button',{name:'Aceitar',exact:true}).click();await page.locator('.native-thread').waitFor();await page.locator('.thread-top .back').click();assert.equal(requestRows.length,0);await page.getByText('Conversa de teste',{exact:true}).waitFor();assert.equal(await page.locator('.conversation-request-badge').count(),0);
 await page.getByLabel('Pesquisar conversas',{exact:true}).fill('');await page.screenshot({path:'artifacts/native/360-conversations.png'});
 await page.getByRole('button',{name:'Notificações',exact:true}).click();const notificationSheet=page.getByRole('dialog',{name:'Notificações'});await notificationSheet.getByRole('button',{name:'Fechar',exact:true}).click();await notificationSheet.waitFor({state:'hidden'});
 await page.getByRole('button',{name:'Notificações',exact:true}).click();await page.getByRole('dialog',{name:'Notificações'}).getByRole('button',{name:/Conversa de teste enviou uma mensagem/}).click();await page.locator('.native-thread').waitFor();await page.locator('.thread-top .back').click();
 await page.getByRole('button',{name:'Minha conta',exact:true}).click();const account=page.getByRole('main',{name:'Central Minha conta'});await account.getByRole('heading',{name:'Minha conta',exact:true}).waitFor();assert.equal(await page.getByRole('dialog',{name:'Menu da conta'}).count(),0);assert.equal(await account.getByRole('button',{name:'Configurações',exact:true}).count(),0);assert.equal(await account.getByRole('button',{name:'Minha localização',exact:true}).count(),1);assert.equal(await account.getByRole('button',{name:'Sair da conta',exact:true}).count(),1);await page.screenshot({path:'artifacts/native/360-account.png'});await account.getByRole('button',{name:'Voltar',exact:true}).click();assert.equal(await page.getByRole('button',{name:'Conversas',exact:true}).getAttribute('aria-current'),'page');await page.getByRole('button',{name:'Minha conta',exact:true}).click();await account.getByRole('button',{name:'Informações pessoais',exact:true}).click();
 await page.getByLabel('Nome',{exact:true}).waitFor();await page.getByLabel('Nome de usuário',{exact:true}).fill('fixture_usuario_longo_12345678901234567890');await page.getByRole('button',{name:'Alterar usuário',exact:true}).click();await page.getByText('Usuário atualizado.',{exact:true}).waitFor();assert.equal(profile.username,'fixture_usuario_longo_12345678901234567890');
 assert.equal(await page.getByRole('button',{name:'Editar perfil',exact:true}).count(),0);await account.locator('.apex-back').click();await account.getByRole('button',{name:'Ver como visitante',exact:true}).click();const ownPreview=page.getByRole('dialog',{name:'Prévia pública'});await ownPreview.waitFor();assert.equal(await ownPreview.getByRole('button',{name:'Editar foto de perfil'}).count(),0);await ownPreview.getByRole('button',{name:'Voltar',exact:true}).click();await ownPreview.waitFor({state:'hidden'});
 await account.getByRole('button',{name:'Informações pessoais',exact:true}).click();await page.getByLabel('Sobre mim',{exact:true}).waitFor();assert.equal(await page.getByLabel('Nome',{exact:true}).inputValue(),'Perfil de teste');await account.locator('.apex-back').click();await account.getByRole('button',{name:'Fotos e destaques',exact:true}).click();await page.getByRole('heading',{name:'Fotos em destaque'}).waitFor();
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'internal horizontal overflow');
 assert.equal(await page.getByRole('button',{name:'Configurações',exact:true}).count(),0);const highlights=account.locator('.featured-grid>article');await highlights.nth(1).waitFor({state:'visible'});assert.equal(await highlights.count(),2,'exactly two highlight slots after photo RPC resolves');assert.equal(await account.getByLabel('Nome',{exact:true}).count(),0);await account.locator('.apex-back').click();await account.getByRole('button',{name:'Minha localização',exact:true}).click();
 await page.getByRole('button',{name:'Selecionar país',exact:true}).waitFor();
 await page.getByRole('button',{name:'Selecionar país',exact:true}).click();await page.getByRole('button',{name:'Brasil',exact:true}).click();
 await page.getByRole('button',{name:'Selecionar região',exact:true}).click();await page.getByRole('button',{name:'São Paulo',exact:true}).click();
 await page.getByRole('button',{name:'Selecionar cidade',exact:true}).click();await page.getByLabel('Buscar cidade',{exact:true}).fill('Penápolis');await page.getByRole('button',{name:/Penápolis São Paulo · Brasil/}).click();
 await page.getByRole('checkbox',{name:/Exibir localização no perfil/}).check();
 await page.getByRole('button',{name:'Salvar localização',exact:true}).click();
 await page.getByText('Localização salva.',{exact:true}).waitFor();assert.equal(locationFixture.place.id,city.id);assert.equal(locationFixture.visible,true);await page.getByRole('button',{name:'Descobrir',exact:true}).click();await page.getByRole('button',{name:'Filtros',exact:true}).click();await dialog.getByRole('button',{name:'Por distância',exact:true}).click();await dialog.getByLabel('Distância aproximada').selectOption('25');assert.equal(await dialog.getByRole('button',{name:'Selecionar cidade'}).count(),0);await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();await dialog.waitFor({state:'hidden'});assert.equal(geoSaved.radius_km,25);assert.equal(geoSaved.place_id,null);assert.equal(geoSaved.country,'');await page.getByRole('button',{name:'Minha conta',exact:true}).click();await account.getByRole('button',{name:'Minha localização',exact:true}).click();await page.getByRole('button',{name:'Selecionar cidade',exact:true}).waitFor();
 await page.screenshot({path:'artifacts/native/360-location.png'});
 assert.equal(await page.getByRole('button',{name:/Conta e segurança/}).count(),0);
 await account.locator('.apex-back').click();await account.getByRole('heading',{name:'Minha conta',exact:true}).waitFor();assert.equal(await account.getByRole('button',{name:'Conta e segurança',exact:true}).count(),1);
 await page.getByRole('button',{name:'Aparência e temas',exact:true}).click();await page.getByRole('button',{name:/Pulse Violeta/}).click();await page.waitForFunction(()=>document.documentElement.dataset.identity==='pulse');await page.screenshot({path:'artifacts/native/360-pulse-appearance.png'});await page.getByRole('button',{name:/Original Mineral/}).click();await page.waitForFunction(()=>document.documentElement.dataset.identity==='original');await page.locator('.apex-back').click();const discoverySettings=page.getByRole('button',{name:'Preferências de descoberta',exact:true});assert.equal(await discoverySettings.count(),1);const descriptionId=await discoverySettings.getAttribute('aria-describedby');assert.ok(descriptionId);assert.equal(await page.evaluate(id=>document.getElementById(id)?.textContent,descriptionId),'Gênero, idade e localização');await discoverySettings.click();await dialog.getByLabel('Idade máxima').waitFor();await dialog.getByLabel('Idade máxima').fill('37');await dialog.getByRole('button',{name:'Aplicar',exact:true}).click();await dialog.waitFor({state:'hidden'});assert.equal(filter.max_age,37);const liveSettings=page.getByRole('button',{name:'Preferências do ao vivo',exact:true});assert.equal(await liveSettings.count(),1);await liveSettings.click();const settingsLive=page.getByRole('dialog',{name:'Preferências do ao vivo'});await settingsLive.getByLabel('Idade máxima').waitFor();await settingsLive.getByRole('button',{name:'Fechar',exact:true}).click();await settingsLive.waitFor({state:'hidden'});await page.getByRole('button',{name:'Sons e vibração',exact:true}).click();await page.getByRole('checkbox',{name:'Vibração ao tocar'}).uncheck();assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('diz.feedback.v1')).haptics),false);await page.locator('.apex-back').click();await account.getByRole('button',{name:'Informações pessoais',exact:true}).click();await page.getByLabel('Sobre mim',{exact:true}).fill('Rascunho preservado');await account.locator('.apex-back').click();await account.getByRole('button',{name:'Gerenciar foto de perfil',exact:true}).click();
 assert.equal(await page.getByRole('button',{name:/Foto de perfil Imagem de identificação/}).count(),0);
 await page.getByRole('button',{name:'Editar foto de perfil',exact:true}).click();
 const avatarMenu=page.getByRole('dialog',{name:'Opções da foto de perfil'});await avatarMenu.waitFor();await avatarMenu.getByRole('button',{name:'Cancelar',exact:true}).click();await avatarMenu.waitFor({state:'hidden'});
 const imageBytes=await page.evaluate(()=>{const c=document.createElement('canvas');c.width=500;c.height=300;const ctx=c.getContext('2d');ctx.fillStyle='#d9a44c';ctx.fillRect(0,0,500,300);ctx.fillStyle='#335cff';ctx.fillRect(0,0,250,300);return c.toDataURL('image/png').split(',')[1]});
 fixtureImage=Buffer.from(imageBytes,'base64');
 await page.locator('.edit-profile-identity input[type=file]').first().setInputFiles({name:'fixture.png',mimeType:'image/png',buffer:fixtureImage});
 const crop=page.getByRole('dialog',{name:'Editar recorte'});await crop.getByRole('button',{name:'Concluir'}).waitFor();await crop.locator('canvas').waitFor();
 await crop.getByRole('button',{name:'Girar 90°'}).click();await crop.getByRole('button',{name:'Espelhar'}).click();await page.screenshot({path:'artifacts/native/360-crop.png'});
 await crop.getByRole('button',{name:'Concluir'}).click();await crop.waitFor({state:'hidden'});assert.ok(photos.identity);assert.equal(photos.gallery.length,0);assert.equal(await account.getByLabel('Sobre mim',{exact:true}).count(),0);
 await page.getByRole('heading',{name:'Fotos em destaque'}).waitFor();await highlights.nth(1).waitFor({state:'visible'});
 const editAvatar=page.locator('.edit-profile-identity').getByRole('button',{name:'Editar foto de perfil',exact:true});await editAvatar.click();await avatarMenu.waitFor();await avatarMenu.getByRole('button',{name:'Cancelar',exact:true}).click();await avatarMenu.waitFor({state:'hidden'});
 assert.ok(await page.evaluate(()=>{const root=document.querySelector('.diz-account-page[data-screen=photos]'),avatar=root?.querySelector('.edit-profile-identity'),gallery=root?.querySelector(':scope>.ascension-media');return !!avatar&&!!gallery&&!!(avatar.compareDocumentPosition(gallery)&Node.DOCUMENT_POSITION_FOLLOWING)&&!root.querySelector('.nexus-editor')}),'photo editor order and personal editor isolation');
 await page.evaluate(()=>document.querySelector('.diz-account-page').scrollTop=0);await page.screenshot({path:'artifacts/native/360-edit-profile.png'});
 await page.locator('.diz-account-page[data-screen=photos] > .ascension-media input[type=file]').first().setInputFiles({name:'fixture.png',mimeType:'image/png',buffer:Buffer.from(imageBytes,'base64')});
 await crop.locator('canvas').waitFor();await crop.getByRole('button',{name:'4:5',exact:true}).click();await crop.getByRole('button',{name:'Concluir'}).click();await crop.waitFor({state:'hidden'});assert.equal(photos.gallery.length,1);assert.ok(photos.identity);assert.equal(uploaded,2);await account.locator('.apex-back').click();await account.getByRole('button',{name:'Informações pessoais',exact:true}).click();await page.getByLabel('Sobre mim',{exact:true}).waitFor();assert.equal(await page.getByLabel('Sobre mim',{exact:true}).inputValue(),'Rascunho preservado','draft survives account category navigation');await account.locator('.apex-back').click();await account.getByRole('button',{name:'Fotos e destaques',exact:true}).click();
 await page.getByRole('button',{name:'Opções do destaque 1',exact:true}).click();const photoMenu=page.getByRole('dialog',{name:'Opções do destaque 1'});await photoMenu.getByRole('button',{name:'Cancelar',exact:true}).click();await photoMenu.waitFor({state:'hidden'});await page.screenshot({path:'artifacts/native/360-gallery.png'});
 await page.getByRole('button',{name:'Descobrir',exact:true}).click();await page.getByRole('button',{name:'Filtros',exact:true}).waitFor();assert.equal(await page.getByRole('button',{name:'Pessoas online',exact:true}).count(),0);await page.getByText('Pessoa descoberta teste, 25',{exact:true}).waitFor();await page.screenshot({path:'artifacts/native/360-online.png'});
 await page.getByRole('button',{name:'Salas',exact:true}).click();
 const featured=page.getByRole('article',{name:'Sala selecionada'}),recents=page.getByRole('region',{name:'Recentes'}),roomPicker=page.getByRole('dialog',{name:'Escolher sala'});
 const historyKey='diz.rooms.'+id+'.one.v1.history',selectionKey='diz.rooms.'+id+'.one.v1.selection';
 const history=()=>page.evaluate(k=>JSON.parse(localStorage.getItem(k)||'[]'),historyKey);
 await featured.getByText('Penápolis',{exact:true}).waitFor();
 assert.equal(await page.getByRole('group',{name:'Categorias de salas'}).count(),0);
 assert.equal(await page.getByRole('button',{name:'Salvas',exact:true}).count(),0);
 assert.equal(await page.locator('.diz-room-star').count(),0);
 assert.equal(await featured.count(),1);assert.equal(roomJoinAttempts,0);assert.deepEqual(await history(),[]);assert.equal(await page.getByRole('button',{name:'Buscar sala',exact:true}).count(),1);await recents.getByText('As salas que você visitar aparecem aqui.',{exact:true}).waitFor();assert.equal(await featured.getByRole('group',{name:'Salas relacionadas'}).getByRole('button').count(),2);assert.equal(await page.locator('.diz-room-art,.diz-atlas-destination,.diz-atlas-empty').count(),0);assert.equal(await featured.locator('.diz-square-main').count(),1);
 await page.screenshot({path:'artifacts/native/360-rooms-one.png'});
 await featured.getByRole('button',{name:/Entrar na sala /}).click();
 await page.getByRole('button',{name:'Enviar mensagem',exact:true}).waitFor();await page.getByLabel('Mensagem da sala').fill('Mensagem de teste');await page.getByRole('button',{name:'Enviar mensagem',exact:true}).click();await page.getByText('Mensagem de teste',{exact:true}).waitFor();
 const roomMsg=page.locator('.diz-room-message').filter({hasText:'Mensagem de teste'});await roomMsg.getByRole('button',{name:'Opções da mensagem'}).click();await roomMsg.getByRole('button',{name:'Responder',exact:true}).click();await page.getByText('Respondendo: Mensagem de teste',{exact:true}).waitFor();await page.getByRole('button',{name:'Cancelar resposta ou edição'}).click();
 await page.getByLabel('Mensagem da sala').fill('Rascunho da sala');await roomMsg.getByRole('button',{name:'Opções da mensagem'}).click();await roomMsg.getByRole('button',{name:'Editar mensagem'}).click();assert.equal(await page.getByLabel('Mensagem da sala').inputValue(),'Mensagem de teste');await page.getByRole('button',{name:'Cancelar resposta ou edição'}).click();assert.equal(await page.getByLabel('Mensagem da sala').inputValue(),'Rascunho da sala');await page.getByLabel('Mensagem da sala').fill('');
 await page.getByRole('button',{name:'Minha conta',exact:true}).click();await account.getByRole('heading',{name:'Minha conta',exact:true}).waitFor();await account.getByRole('button',{name:'Voltar',exact:true}).click();await page.getByText('Mensagem de teste',{exact:true}).waitFor();await page.getByLabel('Mensagem da sala').waitFor();await page.screenshot({path:'artifacts/native/360-rooms.png'});
 await page.getByRole('button',{name:'Voltar às salas'}).click();assert.equal((await history()).length,1);assert.equal(await recents.locator('.diz-room-open').count(),0);
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'País',exact:true}).click();
 assert.equal(await roomPicker.getByRole('button',{name:'Selecionar região'}).count(),0);assert.equal(await roomPicker.getByRole('button',{name:'Selecionar cidade'}).count(),0);
 await roomPicker.getByRole('button',{name:'Selecionar país'}).click();await roomPicker.getByRole('button',{name:'United States',exact:true}).click();
 await roomPicker.getByRole('button',{name:'Selecionar sala',exact:true}).click();await roomPicker.waitFor({state:'hidden'});
 await featured.getByText('United States',{exact:true}).waitFor();
 assert.equal(roomJoinAttempts,1);assert.equal((await history()).length,1);assert.equal(locationFixture.place.id,city.id);assert.equal(filter.max_age,37);assert.equal(geoSaved.radius_km,25);
 failRoomJoin=true;await featured.getByRole('button',{name:/Entrar na sala /}).click();await page.getByText('Não foi possível entrar na sala.',{exact:false}).waitFor();assert.equal((await history()).length,1);
 await page.getByRole('button',{name:'Reconectar',exact:true}).click();await page.waitForFunction(k=>JSON.parse(localStorage.getItem(k)||'[]')[0]?.room.country==='United States',historyKey);
 await page.getByRole('button',{name:'Voltar às salas'}).click();assert.equal((await history()).length,2);
 await recents.getByRole('button',{name:/Penápolis/}).click();await page.waitForFunction(k=>JSON.parse(localStorage.getItem(k)||'[]')[0]?.room.place_id==='ibge:3537305',historyKey);await page.getByRole('button',{name:'Voltar às salas'}).click();
 assert.equal((await history()).length,2);await featured.getByText('United States',{exact:true}).waitFor();
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'Estado',exact:true}).click();assert.equal(await roomPicker.getByRole('button',{name:'Selecionar cidade'}).count(),0);await roomPicker.getByRole('button',{name:'Selecionar região'}).click();await roomPicker.getByRole('button',{name:'New York',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar sala',exact:true}).click();await featured.getByText('New York',{exact:true}).waitFor();
 await featured.getByRole('button',{name:/Entrar na sala /}).click();await page.waitForFunction(k=>JSON.parse(localStorage.getItem(k)||'[]')[0]?.room.region==='New York',historyKey);await page.getByRole('button',{name:'Voltar às salas'}).click();assert.equal((await history()).length,3);
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'Cidade',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar país'}).click();await roomPicker.getByRole('button',{name:'Brasil',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar região'}).click();await roomPicker.getByRole('button',{name:'São Paulo',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar cidade'}).click();await roomPicker.getByLabel('Buscar cidade').fill('Penápolis');await roomPicker.getByRole('button',{name:/Penápolis São Paulo · Brasil/}).click();await roomPicker.getByRole('button',{name:'Selecionar sala',exact:true}).click();await featured.getByText('Penápolis',{exact:true}).waitFor();assert.equal((await history()).length,3);
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'País',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar sala',exact:true}).click();await featured.getByText('Brasil',{exact:true}).waitFor();
 await page.reload();await page.getByRole('navigation',{name:'Navegação principal'}).waitFor({timeout:15000});await page.getByRole('button',{name:'Salas',exact:true}).click();await featured.getByText('Brasil',{exact:true}).waitFor();assert.equal((await history()).length,3);
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'Usar localização do perfil'}).click();await featured.getByText('Penápolis',{exact:true}).waitFor();assert.equal(await page.evaluate(k=>JSON.parse(localStorage.getItem(k)),selectionKey),null);assert.equal((await history()).length,3);
 await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.getByRole('button',{name:'Selecionar cidade'}).click();await roomPicker.getByLabel('Buscar cidade').waitFor();await page.keyboard.press('Escape');await roomPicker.getByLabel('Buscar cidade').waitFor({state:'hidden'});await page.keyboard.press('Escape');await roomPicker.waitFor({state:'hidden'});
 await page.screenshot({path:'artifacts/native/360-rooms-recents.png'});
 await featured.getByRole('button',{name:'Acessar sala São Paulo',exact:true}).click();await page.waitForFunction(k=>JSON.parse(localStorage.getItem(k)||'[]')[0]?.room.region==='São Paulo'&&JSON.parse(localStorage.getItem(k)||'[]')[0]?.room.level==='region',historyKey);await page.getByRole('button',{name:'Voltar às salas'}).click();await featured.getByText('Penápolis',{exact:true}).waitFor();assert.equal(await featured.getByRole('button',{name:'Acessar sala São Paulo',exact:true}).count(),0);await recents.getByRole('button',{name:/São Paulo Sala estadual/}).waitFor();assert.equal((await history()).length,4);assert.equal(await page.evaluate(k=>JSON.parse(localStorage.getItem(k)),selectionKey),null);

 await page.getByRole('button',{name:'Início',exact:true}).click();
 await page.getByRole('button',{name:'Preferências do ao vivo',exact:true}).click();const live=page.getByRole('dialog',{name:'Preferências do ao vivo'});await live.getByLabel('Idade máxima').fill('41');await live.getByRole('button',{name:'Aplicar',exact:true}).click();await live.waitFor({state:'hidden'});assert.equal(liveFixture.base.max_age,41);
 await page.getByRole('button',{name:'Vídeo',exact:true}).click();const vd=page.getByRole('dialog',{name:'Vídeo ao vivo'});await vd.getByRole('button',{name:'Preferências do ao vivo',exact:true}).click();await live.getByLabel('Idade máxima').waitFor();assert.equal(await live.getByLabel('Idade máxima').inputValue(),'41');await page.screenshot({path:'artifacts/native/360-shared-live-filter.png'});await live.getByRole('button',{name:'Fechar',exact:true}).click();await live.waitFor({state:'hidden'});await vd.getByRole('checkbox',{name:/Autorizo câmera/}).check();await vd.getByRole('button',{name:'Encontrar',exact:true}).click();await vd.getByText(/Servidor TURN protegido indisponível/).waitFor();
 await vd.getByRole('button',{name:'Voltar',exact:true}).click();
 await mkdir('artifacts/native',{recursive:true});
 for(const width of [320,360,375,390,412,430,480,600,768,1024,1280,1440,1920]){
  await page.setViewportSize({width,height:width<600?760:900});
  for(const tab of ['Início','Descobrir','Salas','Conversas']){
   const nav=page.getByRole('navigation',{name:'Navegação principal'});await nav.getByRole('button',{name:tab,exact:true}).click();
   await page.waitForTimeout(260);
   const geometry=await page.evaluate(()=>{const app=document.querySelector('.app'),main=document.querySelector('.appmain'),nav=document.querySelector('.tabbar'),header=document.querySelector('.appheader');const a=app.getBoundingClientRect(),m=main.getBoundingClientRect(),n=nav.getBoundingClientRect(),h=header.getBoundingClientRect();return {pageOverflow:document.documentElement.scrollWidth>innerWidth+1,appOverflow:a.left<-.5||a.right>innerWidth+.5,navOverflow:n.left<a.left-.5||n.right>a.right+.5,overlap:m.bottom>n.top+1||m.top<h.bottom-1,navHeight:n.height,touch:[...nav.querySelectorAll('button')].every(b=>b.getBoundingClientRect().height>=48)}});
   assert.equal(geometry.pageOverflow,false,'page overflow '+tab+' '+width);assert.equal(geometry.appOverflow,false,'shell overflow '+tab+' '+width);assert.equal(geometry.navOverflow,false,'nav overflow '+tab+' '+width);assert.equal(geometry.overlap,false,'scaffold overlap '+tab+' '+width);assert.ok(geometry.touch,'navigation touch area '+tab+' '+width);
   await page.screenshot({path:'artifacts/native/'+width+'-'+tab.normalize('NFD').replace(/[^a-zA-Z]/g,'')+'.png'});
  }
 }
 // Audit the account directory independently of the four base tabs, in both approved identities.
 for(const themeName of ['original','pulse']){
  await page.getByRole('button',{name:'Minha conta',exact:true}).click();
  await account.getByRole('button',{name:'Aparência e temas',exact:true}).click();
  await page.getByRole('button',{name:themeName==='original'?/Original Mineral/:/Pulse Violeta/}).click();
  await page.waitForFunction(t=>document.documentElement.dataset.identity===t,themeName);
  await account.locator('.apex-back').click();
  for(const width of [320,360,390,430,768,1024]){
   await page.setViewportSize({width,height:width<600?760:900});
   await account.getByRole('heading',{name:'Minha conta',exact:true}).waitFor();
   const rows=await account.locator('.apex-setting-row').evaluateAll(es=>es.map(e=>document.getElementById(e.getAttribute('aria-labelledby'))?.textContent));
   assert.equal(rows.length,12,'expected account options');assert.equal(new Set(rows).size,rows.length,'duplicate account option');
   assert.equal(await page.getByRole('navigation',{name:'Navegação principal'}).getByRole('button').count(),4);
   assert.ok(await account.evaluate(e=>{const r=e.getBoundingClientRect();return e.scrollWidth<=e.clientWidth+1&&r.left>=-1&&r.right<=innerWidth+1&&[...e.querySelectorAll('.apex-setting-row')].every(b=>b.getBoundingClientRect().height>=44)}),'account geometry '+themeName+' '+width);
   await page.screenshot({path:'artifacts/native/account-'+themeName+'-'+width+'.png'});
  }
  await account.getByRole('button',{name:'Voltar',exact:true}).click();
  await page.getByRole('button',{name:'Salas',exact:true}).click();await featured.getByText('Penápolis',{exact:true}).waitFor();
  for(const [width,height] of [[320,568],[360,780],[390,844],[430,932],[768,1024],[1440,900]]){
   await page.setViewportSize({width,height});
   assert.ok(await featured.evaluate(e=>e.scrollWidth<=e.clientWidth+1),'rooms feature overflow '+themeName+' '+width);assert.ok(await page.locator('.diz-rooms-square').evaluate(e=>e.scrollWidth<=e.clientWidth+1&&[...e.querySelectorAll('button')].every(b=>b.getBoundingClientRect().height>=44)),'rooms directory overflow/touch geometry '+themeName+' '+width);
   await page.screenshot({path:'artifacts/native/rooms-'+themeName+'-'+width+'.png'});
   await page.getByRole('button',{name:'Buscar sala',exact:true}).click();await roomPicker.waitFor();
   assert.ok(await roomPicker.evaluate(e=>{const r=e.getBoundingClientRect();return r.top>=-1&&r.bottom<=innerHeight+1&&e.scrollWidth<=e.clientWidth+1}),'rooms picker overflow '+themeName+' '+width);
   await roomPicker.getByRole('button',{name:'Fechar',exact:true}).click();await roomPicker.waitFor({state:'hidden'});
  }
 }
 await page.setViewportSize({width:320,height:480});await page.getByRole('button',{name:'Descobrir',exact:true}).click();await page.getByRole('button',{name:'Filtros',exact:true}).click();const shortDialog=page.getByRole('dialog',{name:'Filtros'});await shortDialog.waitFor();assert.ok(await shortDialog.evaluate(d=>{const r=d.getBoundingClientRect();return r.top>=0&&r.bottom<=innerHeight+1}),'short-screen modal overflow');await shortDialog.getByLabel('Idade mínima').waitFor();const handle=shortDialog.getByRole('button',{name:'Arrastar para fechar'});const pos=await handle.boundingBox();assert.ok(pos);await page.mouse.move(pos.x+pos.width/2,pos.y+pos.height/2);await page.mouse.down();await page.mouse.move(pos.x+pos.width/2,pos.y+pos.height/2+125,{steps:12});await page.mouse.up();await shortDialog.waitFor({state:'hidden'});await page.getByRole('button',{name:'Filtros',exact:true}).click();await shortDialog.getByLabel('Idade mínima').waitFor();await page.keyboard.press('Escape');await shortDialog.waitFor({state:'hidden'});
 assert.deepEqual(errors,[]);
 console.log('PASS: isolated UI fixture, city persistence, fail-closed video, 52 responsive screen checks, crop confirmation and separate photo flows, message scroll preservation, draft recovery and exact notification routing, short modal and Escape');
}finally{await context.close();await browser.close()}
