import test from 'node:test';
import assert from 'node:assert/strict';
import {roomKey,validRoom,recordVisit,normalizeVisits,visibleVisits,roomStorageKey} from '../src/room-history.mjs';
const city=(id,label='Homônima',region='SP',country='Brasil')=>({level:'city',country,region,place_id:id,label});
test('canonical identity separates homonymous cities and normalizes scopes',()=>{
 assert.notEqual(roomKey(city('one')),roomKey(city('two')));
 assert.equal(roomKey(city('one','Changed label')),roomKey(city('one')));
 const c={level:'country',country:'Brasil',region:'SP',place_id:'x',label:'wrong'};
 assert.deepEqual(validRoom(c),{level:'country',country:'Brasil',region:'',place_id:null,label:'Brasil'});
 assert.equal(validRoom({...city(''),place_id:null}),null);
});
test('recent history is bounded, deduplicated, newest-first, and hides only the current room',()=>{
 let v=[];for(let i=1;i<=6;i++)v=recordVisit(v,city(String(i)),i);
 assert.deepEqual(v.map(x=>x.room.place_id),['6','5','4','3','2']);
 v=recordVisit(v,city('3'),7);
 assert.deepEqual(v.map(x=>x.room.place_id),['3','6','5','4','2']);
 assert.deepEqual(visibleVisits(v,city('3')).map(x=>x.room.place_id),['6','5','4','2']);
 assert.equal(v.length,5);
 assert.deepEqual(normalizeVisits(JSON.parse(JSON.stringify(v))),v);
 assert.equal(normalizeVisits([null,{room:city(''),visitedAt:1},...v,v[0]]).length,5);
 assert.notEqual(roomStorageKey('a','history'),roomStorageKey('b','history'));
 assert.notEqual(roomStorageKey('a','history'),roomStorageKey('a','selection'));
});
