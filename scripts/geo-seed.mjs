// Reproduce the versioned catalog SQL offline after fetching pinned public CSVs.
// Usage: node scripts/geo-seed.mjs <municipios.csv> <estados.csv> <world-cities.csv> <output-dir>
import {readFile,mkdir,writeFile} from 'node:fs/promises';import {join} from 'node:path';
const [br,states,world,out]=process.argv.slice(2);if(!out)throw Error('Pass 4 paths');
const csv=line=>{let out=[],v='',q=false;for(let i=0;i<line.length;i++){let c=line[i];if(c==='"'){if(q&&line[i+1]==='"'){v+='"';i++}else q=!q}else if(c===','&&!q){out.push(v);v=''}else v+=c}out.push(v);return out};
const read=async p=>(await readFile(p,'utf8')).trim().split(/\r?\n/).slice(1).map(csv);
const q=x=>"'"+String(x).replace(/'/g,"''")+"'",fold=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
const regions=new Map((await read(states)).map(a=>[a[0],a[2]])),b=await read(br),w=(await read(world)).filter(a=>a[1]!=='Brazil'&&a[1]!=='Brasil');
if(b.length!==5571||w.length!==31889||b.some(a=>!regions.has(a[5])||!/^\d{7}$/.test(a[0])||!Number.isFinite(+a[2])||!Number.isFinite(+a[3]))||w.some(a=>a.length!==4||!/^\d+$/.test(a[3])))throw Error('Unexpected source version');
await mkdir(out,{recursive:true});
await writeFile(join(out,'absolute_seed_brazil_5571.sql'),'insert into diz_private.absolute_places(id,country,region,city,search_name,lat,lon,source) values\n'+b.map(a=>'('+[q('ibge:'+a[0]),q('Brasil'),q(regions.get(a[5])),q(a[1]),q(fold(a[1])),+a[2],+a[3],q('IBGE-derived')].join(',')+')').join(',\n')+' on conflict(id) do nothing;');
for(let i=0;i<w.length;i+=6500)await writeFile(join(out,'absolute_seed_world_'+String(i/6500+1).padStart(2,'0')+'.sql'),'insert into diz_private.absolute_places(id,country,region,city,search_name,source) values\n'+w.slice(i,i+6500).map(a=>'('+[q('geonames:'+a[3]),q(a[1]),q(a[2]),q(a[0]),q(fold(a[0])),q('GeoNames')].join(',')+')').join(',\n')+' on conflict(id) do nothing;');
