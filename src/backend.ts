import {createClient} from '@supabase/supabase-js';
import {isAllowedProject} from './domain.mjs';
const url=import.meta.env.VITE_DIZ_SUPABASE_URL || '';
const ref=import.meta.env.VITE_DIZ_PROJECT_REF || '';
const key=import.meta.env.VITE_DIZ_SUPABASE_PUBLISHABLE_KEY || '';
const allowed=isAllowedProject(url,ref)&&key.startsWith('sb_publishable_');
export const db=allowed?createClient(url,key,{auth:{storageKey:'diz.auth.'+ref,detectSessionInUrl:true}}):null;
export function requireDb(){if(!db)throw new Error('O serviço DIZ. ainda não foi configurado.');return db;}
