import React,{useEffect,useRef,useState} from 'react';
import {requireDb} from './backend';
import {nexus} from './nexus';
const bucket='diz-profile-photos';
type Slot={slot:number;path:string};
export function SecurePhoto({path,alt='',className,fallback}:{path?:string|null;alt?:string;className?:string;fallback?:React.ReactNode}){
 const [url,U]=useState('');const [loadedPath,LP]=useState<string|null>(null);const [failed,F]=useState(false);
 useEffect(()=>{let live=true,pending=false;U('');LP(null);F(false);if(!path||!/^([a-f0-9-]{36})\/([a-f0-9-]{36})\.jpg$/.test(path))return;
 async function load(){if(!path||pending)return;pending=true;try{const {data,error}=await requireDb().storage.from(bucket).createSignedUrl(path,60);if(live){if(error||!data){U('');F(true)}else{U(data.signedUrl);LP(path);F(false)}}}catch{if(live){U('');F(true)}}finally{pending=false}}
 void load();const timer=setInterval(()=>{if(document.visibilityState==='visible')void load()},45000);document.addEventListener('visibilitychange',load);return()=>{live=false;clearInterval(timer);document.removeEventListener('visibilitychange',load)}
 },[path]);
 return url&&!failed&&loadedPath===path?<img className={className} src={url} alt={alt} referrerPolicy="no-referrer" loading="lazy" onError={()=>F(true)}/>:<>{fallback}</>;
}
export async function compress(file:File):Promise<Blob>{
 if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>20*1024*1024)throw Error('Escolha uma imagem JPG, PNG ou WebP de até 20 MB.');
 const url=URL.createObjectURL(file);
 try{const img=new Image();img.src=url;await img.decode();if(!img.naturalWidth||!img.naturalHeight||img.naturalWidth*img.naturalHeight>50000000)throw Error('Imagem muito grande.');
 const ratio=Math.min(1,1080/Math.max(img.naturalWidth,img.naturalHeight));const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(img.naturalWidth*ratio));canvas.height=Math.max(1,Math.round(img.naturalHeight*ratio));const ctx=canvas.getContext('2d');if(!ctx)throw Error('Processamento de imagem indisponível.');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(img,0,0,canvas.width,canvas.height);
 for(let quality=.85;quality>=.43;quality-=.07){const blob=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/jpeg',quality));if(blob&&blob.size<=524288)return blob}
 throw Error('A imagem não pôde ser comprimida para o limite permitido.');
 }finally{URL.revokeObjectURL(url)}
}
export function ProfilePhotos({actor,onChanged}:{actor:string;onChanged:()=>void}){
 const [slots,S]=useState<Slot[]>([]),[busy,B]=useState<number|null>(null),[error,E]=useState(''),[status,T]=useState(''),[ready,R]=useState(false);
 const input=useRef<HTMLInputElement>(null),chosen=useRef(0);
 async function load(){const rows=await nexus<Slot[]>('nexus_photos','get');S(rows);R(true);E('');return rows}
 useEffect(()=>{void load().catch(()=>E('Não foi possível carregar as fotos.'))},[actor]);
 function choose(slot:number){if(busy!==null)return;chosen.current=slot;input.current?.click()}
 async function upload(file:File){const slot=chosen.current;if(busy!==null)return;B(slot);E('');T('Preparando imagem…');let path='';try{const blob=await compress(file);path=actor+'/'+crypto.randomUUID()+'.jpg';T('Enviando imagem…');const {error}=await requireDb().storage.from(bucket).upload(path,blob,{contentType:'image/jpeg',cacheControl:'30',upsert:false});if(error)throw error;
 const result=await nexus<{old_path:string|null}>('nexus_photos','set',{slot,path});await load();onChanged();T('Foto salva.');
 if(result.old_path){const removed=await requireDb().storage.from(bucket).remove([result.old_path]);if(removed.error)E('Foto atualizada; a limpeza do arquivo antigo ainda está pendente.')}
 }catch(e){T('');E(e instanceof Error?e.message:'Não foi possível confirmar o envio. Confira sua conexão.');if(path){try{const rows=await load();if(!rows.some(s=>s.path===path))await requireDb().storage.from(bucket).remove([path]);onChanged()}catch{}}}finally{B(null)}}
 async function remove(slot:number){if(busy!==null||!confirm('Remover esta foto?'))return;B(slot);E('');T('');try{const result=await nexus<{old_path:string|null}>('nexus_photos','remove',{slot});await load();onChanged();T('Foto removida.');if(result.old_path){const x=await requireDb().storage.from(bucket).remove([result.old_path]);if(x.error)E('Foto retirada do perfil; a limpeza do arquivo ainda está pendente.')}}catch{E('Não foi possível confirmar a exclusão.');try{await load();onChanged()}catch{}}finally{B(null)}}
 return <section className="photo-editor"><h2>Suas fotos</h2><p>Uma foto principal e até três destaques.</p><input ref={input} type="file" hidden accept="image/jpeg,image/png,image/webp" onChange={e=>{const f=e.target.files?.[0];e.target.value='';if(f)void upload(f)}}/><div className="photo-grid">{[0,1,2,3].map(slot=>{const photo=slots.find(s=>s.slot===slot);return <article key={slot}><button className="photo-tile" disabled={!ready||busy!==null} onClick={()=>choose(slot)} aria-label={photo?'Substituir foto '+(slot+1):'Adicionar foto '+(slot+1)}><SecurePhoto path={photo?.path} fallback={<span>+</span>}/><span className="photo-label">{slot===0?'Principal':'Destaque '+slot}</span></button>{photo&&<button className="textbutton photo-remove" disabled={busy!==null} onClick={()=>void remove(slot)}>Remover</button>}</article>})}</div><p role="status">{status}</p>{error&&<p className="notice" role="alert">{error}</p>}{!ready&&error&&<button className="textbutton" onClick={()=>void load().catch(()=>E('Não foi possível carregar as fotos.'))}>Tentar novamente</button>}</section>
}
export function ProfileGallery({id}:{id:string}){const [slots,S]=useState<Slot[]>([]);useEffect(()=>{let alive=true;S([]);nexus<Slot[]>('nexus_photos','get',{target_id:id}).then(rows=>{if(alive)S(rows)}).catch(()=>{});return()=>{alive=false}},[id]);return slots.some(s=>s.slot!==0)?<div className="profile-gallery">{slots.filter(s=>s.slot!==0).map(s=><SecurePhoto key={s.path} path={s.path} alt="Foto em destaque" fallback={<span className="photo-tile"/>}/>)}</div>:null}
