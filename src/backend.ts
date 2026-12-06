import {createClient} from '@supabase/supabase-js';
import {isAllowedProject} from './domain.mjs';
import {DIZ_PROJECT_REF,DIZ_SUPABASE_URL,DIZ_PUBLISHABLE_KEY} from './diz-config.mjs';
const url=import.meta.env.VITE_DIZ_SUPABASE_URL||DIZ_SUPABASE_URL;
const ref=import.meta.env.VITE_DIZ_PROJECT_REF||DIZ_PROJECT_REF;
const key=import.meta.env.VITE_DIZ_SUPABASE_PUBLISHABLE_KEY||DIZ_PUBLISHABLE_KEY;
const allowed=ref===DIZ_PROJECT_REF&&isAllowedProject(url,ref)&&key===DIZ_PUBLISHABLE_KEY;
const boundedFetch:typeof fetch=async(input,init)=>{const upstream=init?.signal??(input instanceof Request?input.signal:null);const controller=new AbortController();const abort=()=>controller.abort();if(upstream?.aborted)abort();else upstream?.addEventListener('abort',abort,{once:true});const timer=setTimeout(abort,20000);try{return await fetch(input,{...init,signal:controller.signal})}finally{clearTimeout(timer);upstream?.removeEventListener('abort',abort)}};
export const db=allowed?createClient(url,key,{global:{fetch:boundedFetch},auth:{storageKey:'diz.auth.'+ref,detectSessionInUrl:true,autoRefreshToken:true,persistSession:true}}):null;
export function requireDb(){if(!db)throw new Error('O serviço DIZ. ainda não foi configurado.');return db;}
