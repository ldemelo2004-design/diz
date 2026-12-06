import React,{useEffect,useState} from 'react';
import {nexus} from './nexus';
type Status={following?:boolean;follows_you?:boolean;friends?:boolean;conversation_id?:string|null;can_contact?:boolean;request_pending?:boolean};
type Request={id:string;display_name:string;username:string;incoming:boolean;updated_at:string};
type Notice={id:string;kind:'follow'|'request'|'accepted';display_name:string;read_at:string|null;created_at:string};
type Blocked={id:string;display_name:string;username:string};
export function SocialProfile({id,onInbox}:{id:string;onInbox:()=>void}){
 const [status,S]=useState<Status|null>(null),[busy,B]=useState(false),[error,E]=useState('');
 useEffect(()=>{let active=true;S(null);nexus<Status>('nexus_social','status',{target_id:id}).then(r=>{if(active)S(r)}).catch(()=>{if(active)E('Não foi possível consultar a conexão.')});return()=>{active=false}},[id]);
 async function act(action:string){if(busy)return;B(true);E('');try{const r=await nexus<Status>('nexus_social',action,{target_id:id});if(r.conversation_id&&action==='contact'){onInbox();return}S(prev=>({...prev,...r}))}catch{E('Não foi possível concluir. A solicitação pode estar em período de espera.')}finally{B(false)}}
 return <section className="social-actions"><div className="live-actions"><button className="button secondary" disabled={busy||!status} onClick={()=>void act(status?.following?'unfollow':'follow')}>{status?.following?'Deixar de seguir':'Seguir'}</button><button className="button primary" disabled={busy||!status||!!status?.request_pending} onClick={()=>void act('contact')}>{status?.request_pending?'Solicitação enviada':status?.can_contact?'Conversar':'Solicitar conversa'}</button></div>{status?.friends?<p className="social-caption">Vocês se seguem mutuamente.</p>:status?.follows_you?<p className="social-caption">Segue você</p>:null}{error&&<p role="alert">{error}</p>}</section>
}
export function Requests({onAccepted}:{onAccepted:()=>void}){
 const [rows,R]=useState<Request[]>([]),[open,O]=useState(false),[busy,B]=useState(false),[error,E]=useState('');
 async function load(){try{R(await nexus<Request[]>('nexus_social','requests'));E('')}catch{E('Não foi possível carregar solicitações.')}}
 useEffect(()=>{void load();const t=setInterval(()=>{if(document.visibilityState==='visible')void load()},20000);return()=>clearInterval(t)},[]);
 async function act(action:string,id:string){if(busy)return;B(true);E('');try{await nexus('nexus_social',action,{request_id:id});await load();if(action==='accept')onAccepted()}catch{E('A solicitação não pôde ser atualizada.')}finally{B(false)}}
 return <section className="request-panel"><button className="request-toggle" onClick={()=>O(v=>!v)} aria-expanded={open}><span>Solicitações de conversa</span><span>{rows.filter(r=>r.incoming).length||''} {open?'⌃':'⌄'}</span></button>{open&&<div className="request-list">{rows.length?rows.map(r=><article key={r.id} className="request-row"><strong>{r.display_name}</strong><small>@{r.username} · {r.incoming?'Recebida':'Enviada'}</small><div>{r.incoming?<><button disabled={busy} className="button primary" onClick={()=>void act('accept',r.id)}>Aceitar</button><button disabled={busy} className="button secondary" onClick={()=>void act('decline',r.id)}>Recusar</button></>:<button disabled={busy} className="button secondary" onClick={()=>void act('cancel',r.id)}>Cancelar</button>}</div></article>):<p>Nenhuma solicitação pendente.</p>}</div>}{error&&<p role="alert">{error}</p>}</section>
}
export function Notifications({onClose}:{onClose:()=>void}){
 const [rows,R]=useState<Notice[]>([]),[error,E]=useState(''),[loading,L]=useState(true);
 async function load(){try{R(await nexus<Notice[]>('nexus_social','notifications'));E('')}catch{E('Não foi possível carregar notificações.')}finally{L(false)}}
 useEffect(()=>{void load()},[]);
 async function mark(){try{await nexus('nexus_social','read_notifications');await load()}catch{E('Não foi possível marcar como lidas.')}}
 const labels={follow:'começou a seguir você.',request:'solicitou uma conversa.',accepted:'aceitou sua solicitação.'};
 return <div className="scrim" onClick={onClose}><section role="dialog" aria-modal="true" aria-label="Notificações" className="sheet" onClick={e=>e.stopPropagation()}><div className="handle"/><h2>Notificações</h2>{loading?<p>Carregando…</p>:rows.length?rows.map(r=><article className={'notification-row '+(!r.read_at?'unread':'')} key={r.id}><span><strong>{r.display_name}</strong> {labels[r.kind]}</span><small>{new Date(r.created_at).toLocaleString()}</small></article>):<p>Nenhuma notificação.</p>}{error&&<p role="alert">{error}</p>}<button className="button secondary" disabled={!rows.some(r=>!r.read_at)} onClick={()=>void mark()}>Marcar todas como lidas</button><button className="textbutton" onClick={onClose}>Fechar</button></section></div>
}
export function BlockedAccounts(){
 const [rows,R]=useState<Blocked[]>([]),[open,O]=useState(false),[error,E]=useState(''),[busy,B]=useState(false);
 async function load(){try{R(await nexus<Blocked[]>('nexus_social','blocked'));E('')}catch{E('Não foi possível carregar os bloqueios.')}}
 async function unblock(id:string){if(busy||!confirm('Desbloquear esta pessoa?'))return;B(true);try{await nexus('nexus_social','unblock',{target_id:id});await load()}catch{E('Não foi possível desbloquear.')}finally{B(false)}}
 return <section><button className="request-toggle" aria-expanded={open} onClick={()=>{O(v=>!v);if(!open)void load()}}>Contas bloqueadas <span>{open?'⌃':'⌄'}</span></button>{open&&<div className="request-list">{rows.length?rows.map(r=><article key={r.id} className="request-row"><strong>{r.display_name}</strong><small>@{r.username}</small><button className="button secondary" disabled={busy} onClick={()=>void unblock(r.id)}>Desbloquear</button></article>):<p>Nenhuma conta bloqueada.</p>}{error&&<p role="alert">{error}</p>}</div>}</section>
}
