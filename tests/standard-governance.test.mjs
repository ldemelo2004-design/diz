import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('permanent engineering rules and latest product requirements are present',()=>{
 const constitution=read('AGENTS.md'),rules=read('docs/PREVENTION_RULES.md');
 for(const path of ['ENGINEERING_CONSTITUTION','PRODUCT_REQUIREMENTS','PREVENTION_RULES','COMPONENT_CONTRACTS','SYSTEM_DEPENDENCY_MAP','RELEASE_GATES']){assert.ok(constitution.includes(path+'.md'));assert.ok(read('docs/'+path+'.md').length>100)}
 for(let n=1;n<=40;n++)assert.ok(rules.includes('PREVENT-'+String(n).padStart(3,'0')),'missing permanent rule '+n);
});
test('do not reintroduce separate live preference editors or obsolete profile route',()=>{
 const main=read('src/main.tsx'),video=read('src/video.tsx'),geo=read('src/geo.tsx');
 assert.ok(main.includes('FilterSheet scope="live"'));assert.ok(video.includes('FilterSheet scope="live"'));
 assert.ok(!main.includes("profilePage==='edit'"));assert.ok(!video.includes('Preferências de vídeo</button>'));
 assert.ok(geo.includes('Exibir localização no perfil'));assert.ok(!geo.includes('Exibir minha cidade no perfil'));
});
