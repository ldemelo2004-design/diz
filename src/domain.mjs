export function ageOn(birth, today = new Date().toISOString().slice(0,10)) {
 if(!/^\d{4}-\d{2}-\d{2}$/.test(birth)||!/^\d{4}-\d{2}-\d{2}$/.test(today)) return NaN;
 const b = new Date(birth+'T00:00:00Z'), t = new Date(today+'T00:00:00Z');
 if(!Number.isFinite(+b)||!Number.isFinite(+t)||b.toISOString().slice(0,10)!==birth||b>t) return NaN;
 return t.getUTCFullYear()-b.getUTCFullYear()-(today.slice(5)<birth.slice(5)?1:0);
}
export function normalizeFilter(min,max) {
 if (!Number.isInteger(min)||!Number.isInteger(max)||min<18||max>90||min>max) throw new Error('Faixa etária inválida.');
 return {min_age:min,max_age:max};
}
export function secondsLeft(deadline, now=Date.now()) { const end=Date.parse(deadline);return Number.isFinite(end)&&Number.isFinite(now)?Math.max(0,Math.ceil((end-now)/1000)):0; }
export function canMinimize(state,sessionId) { return !!sessionId && ['active','extended','reconnecting'].includes(state); }
export function acceptRevision(current,incoming) { return !current||incoming.revision>=current.revision?incoming:current; }
export function isAllowedProject(url,ref) { try {const u=new URL(url);return /^[a-z0-9]{20}$/.test(ref)&&u.protocol==='https:'&&u.hostname===ref+'.supabase.co'&&!u.username&&!u.password&&!u.port&&u.pathname==='/'&&!u.search&&!u.hash;}catch{return false;} }

// Serialize mutations and reads; a click must not be dropped during an in-flight poll.
export function createSerialExecutor(){let tail=Promise.resolve();return {run(task){const next=tail.then(task);tail=next.catch(()=>{});return next;}}}

export function requestVersion(){let value=0;return {next:()=>++value,current:()=>value,is:(candidate)=>candidate===value};}
export function isRevisionConflict(error){return !!error&&(error.code==='40001'||/revision conflict/i.test(String(error.message||'')));}
