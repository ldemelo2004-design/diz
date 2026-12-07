// Room identity matches the canonical server scope; city IDs distinguish homonyms.
/** @typedef {{level:'country'|'region'|'city',country:string,region:string,place_id:string|null,label:string}} Room */
/** @typedef {{room:Room,visitedAt:number}} Visit */
/** @param {Room} room */
export function roomKey(room){return JSON.stringify(room.level==='city'?['city',room.place_id]:room.level==='region'?['region',room.country,room.region]:['country',room.country])}
/** @param {unknown} value @returns {Room|null} */
export function validRoom(value){
 if(!value||typeof value!=='object')return null;
 const r=/** @type {Partial<Room>} */(value);
 if(typeof r.country!=='string'||!r.country.trim()||r.country.length>200||typeof r.label!=='string'||!r.label.trim()||r.label.length>200)return null;
 if(r.level==='country')return {level:'country',country:r.country,region:'',place_id:null,label:r.country};
 if(r.level==='region'&&typeof r.region==='string'&&r.region.trim()&&r.region.length<=200)return {level:'region',country:r.country,region:r.region,place_id:null,label:r.region};
 if(r.level==='city'&&typeof r.place_id==='string'&&r.place_id.trim()&&r.place_id.length<=200&&typeof r.region==='string'&&r.region.length<=200)return {level:'city',country:r.country,region:r.region,place_id:r.place_id,label:r.label};
 return null;
}
/** @param {unknown} value @returns {Visit[]} */
export function normalizeVisits(value){
 if(!Array.isArray(value))return [];
 const result=[],seen=new Set();
 for(const item of value.slice(0,100)){const room=validRoom(item?.room);if(!room||!Number.isFinite(item.visitedAt)||item.visitedAt<=0)continue;result.push({room,visitedAt:item.visitedAt});}
 result.sort((a,b)=>b.visitedAt-a.visitedAt);
 return result.filter(v=>{const k=roomKey(v.room);if(seen.has(k))return false;seen.add(k);return true}).slice(0,5);
}
/** @param {Visit[]} visits @param {Room} room @param {number} [now] @returns {Visit[]} */
export function recordVisit(visits,room,now=Date.now()){
 const valid=validRoom(room);if(!valid)return normalizeVisits(visits);
 return [{room:valid,visitedAt:now},...normalizeVisits(visits).filter(v=>roomKey(v.room)!==roomKey(valid))].slice(0,5);
}
/** @param {Visit[]} visits @param {Room|null} selected */
export function visibleVisits(visits,selected){return normalizeVisits(visits).filter(v=>!selected||roomKey(v.room)!==roomKey(selected));}
/** @param {string} actor @param {'selection'|'history'} kind */
export function roomStorageKey(actor,kind){return 'diz.rooms.'+actor+'.one.v1.'+kind;}
