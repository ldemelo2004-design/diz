import React,{createContext,useCallback,useContext,useEffect,useRef,useState} from 'react';
import {nexus} from './nexus';
type PresenceState={online:ReadonlySet<string>;watch:(id:string)=>()=>void;refresh:()=>void};
const PresenceContext=createContext<PresenceState|null>(null);
// One batch worker for all mounted indicators, no per-avatar network polling.
export function PresenceProvider({children}:{children:React.ReactNode}){
 const registry=useRef(new Map<string,number>()),active=useRef(true),pending=useRef(false),again=useRef(false),timer=useRef<ReturnType<typeof setTimeout>|null>(null),version=useRef(0);
 const [online,S]=useState<ReadonlySet<string>>(new Set());
 const refresh=useCallback(()=>{
  if(!active.current||document.visibilityState!=='visible')return;
  if(timer.current)clearTimeout(timer.current);
  timer.current=setTimeout(async()=>{timer.current=null;if(pending.current){again.current=true;return}pending.current=true;const v=++version.current;
   const ids=[...registry.current.keys()];const found=new Set<string>();
   try{for(let i=0;i<ids.length;i+=100){const batch=ids.slice(i,i+100);const list=await nexus<string[]>('god_presence','status',{ids:batch});if(!Array.isArray(list))throw Error('Invalid presence');for(const id of list)if(batch.includes(id))found.add(id)}
    if(active.current&&version.current===v)S(found);
   }catch{if(active.current&&version.current===v)S(new Set())}
   finally{pending.current=false;if(again.current){again.current=false;refresh()}}
  },100);
 },[]);
 const watch=useCallback((id:string)=>{registry.current.set(id,(registry.current.get(id)||0)+1);refresh();return()=>{const count=registry.current.get(id)||0;if(count<=1)registry.current.delete(id);else registry.current.set(id,count-1);refresh()}},[refresh]);
 useEffect(()=>{active.current=true;const interval=setInterval(refresh,25000);document.addEventListener('visibilitychange',refresh);window.addEventListener('online',refresh);return()=>{active.current=false;version.current++;if(timer.current)clearTimeout(timer.current);clearInterval(interval);document.removeEventListener('visibilitychange',refresh);window.removeEventListener('online',refresh)}},[refresh]);
 return <PresenceContext.Provider value={{online,watch,refresh}}>{children}</PresenceContext.Provider>
}
export function PresenceBadge({id,children}:{id?:string;children:React.ReactNode}){const ctx=useContext(PresenceContext);const watch=ctx?.watch;useEffect(()=>{if(id&&watch)return watch(id)},[id,watch]);const online=!!id&&!!ctx?.online.has(id);return <span className="god-presence-avatar">{children}{online&&<span className="god-presence-dot" role="img" aria-label="Online"/>}</span>}
export function usePresenceLease(actor:string){
 const [confirmed,C]=useState(0),[clock,T]=useState(Date.now()),[network,N]=useState(navigator.onLine);
 const client=useRef(crypto.randomUUID()),leaving=useRef(false),inflight=useRef<Promise<unknown>|null>(null);
 useEffect(()=>{let active=true;leaving.current=false;
  function beat(){if(!active||leaving.current||inflight.current||document.visibilityState!=='visible'||!navigator.onLine)return;const call=nexus('god_presence','heartbeat',{client_id:client.current}).then(()=>{if(active){C(Date.now());T(Date.now())}}).catch(()=>{});inflight.current=call;void call.finally(()=>{if(inflight.current===call)inflight.current=null})}
  beat();const interval=setInterval(beat,30000);document.addEventListener('visibilitychange',beat);window.addEventListener('online',beat);
  return()=>{active=false;clearInterval(interval);document.removeEventListener('visibilitychange',beat);window.removeEventListener('online',beat)};
 },[actor]);
 useEffect(()=>{const tick=()=>{T(Date.now());N(navigator.onLine)};const t=setInterval(tick,5000);window.addEventListener('online',tick);window.addEventListener('offline',tick);return()=>{clearInterval(t);window.removeEventListener('online',tick);window.removeEventListener('offline',tick)}},[]);
 const leave=useCallback(async()=>{leaving.current=true;C(0);try{await inflight.current;await nexus('god_presence','leave',{client_id:client.current})}catch{/* expiry is authoritative fallback */}},[]);
 return {leave,online:network&&confirmed>0&&clock-confirmed<75000,network};
}
