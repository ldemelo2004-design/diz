import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {mkdir} from 'node:fs/promises';
const browser=await chromium.launch({headless:true});
await mkdir('artifacts/apex',{recursive:true});
try {
 for(const [width,height] of [[360,780],[390,844],[768,1024],[1440,900]]){
  const page=await browser.newPage({viewport:{width,height},deviceScaleFactor:1});
  const errors=[];page.on('pageerror',error=>errors.push(error.message));
  await page.goto('http://127.0.0.1:4173/diz/',{waitUntil:'networkidle'});
  await page.getByRole('heading',{name:/Gente nova.*Novas histórias/i}).first().waitFor();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'horizontal overflow '+width);
  await page.screenshot({path:'artifacts/apex/home-'+width+'.png',fullPage:true});
  await page.getByRole('button',{name:'Criar conta',exact:true}).first().click();
  await page.getByRole('heading',{name:'Comece por aqui.'}).waitFor();
  assert.ok(await page.getByRole('textbox',{name:'E-mail'}).isVisible());
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'auth overflow '+width);
  await page.screenshot({path:'artifacts/apex/signup-'+width+'.png',fullPage:true});
  assert.deepEqual(errors,[],'browser errors '+width);
  await page.close();
 }
 console.log('PASS public homepage and signup UI at four viewport sizes; no real account creation or authenticated UI asserted');
} finally {await browser.close()}
