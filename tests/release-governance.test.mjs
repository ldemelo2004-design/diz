import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('release guard is mandatory and Pages cannot deploy without actual SQL',()=>{
 const agents=read('AGENTS.md'),pages=read('.github/workflows/pages.yml'),sql=read('.github/workflows/sql-regression.yml');
 assert.ok(agents.includes('DIZ_TOTAL_INTEGRITY_PROMPT.md'));
 assert.ok(read('docs/DIZ_TOTAL_INTEGRITY_PROMPT.md').includes('Every fix needs a regression test'));
 assert.match(pages,/sql:\s*\n\s*uses: \.\/\.github\/workflows\/sql-regression\.yml/);
 assert.match(pages,/needs: \[build, sql\]/);
 assert.match(sql,/workflow_call:/);
 assert.match(sql,/python3 scripts\/isolated-room-regression\.py/);
 assert.ok(!/continue-on-error:\s*true/.test(pages+sql));
});
test('current single account and four tabs remain canonical',()=>{
 const main=read('src/main.tsx'),rooms=read('src/rooms.tsx');
 assert.match(main,/const tabs:Tab\[\]=\['Início','Descobrir','Salas','Conversas'\]/);
 assert.ok(main.includes('aria-label="Central Minha conta"'));
 assert.ok(!main.includes('aria-label="Menu da conta"'));
 assert.doesNotMatch(main,/<Feed(?:\s|\/|>)/,'retired Feed component must not be rendered');
 assert.doesNotMatch(main,/from\s+['"]\.\/feed['"]/,'retired Feed module must not be imported');
 assert.ok(rooms.includes('aria-label="Sala selecionada"'));
 assert.ok(rooms.includes('aria-label="Recentes"'));
 assert.doesNotMatch(rooms,/aria-label="Categorias de salas"|diz-room-star|Favoritar:|Adicionar salas/);
 assert.match(rooms,/joinedCallback\.current\(room\)/);
});
