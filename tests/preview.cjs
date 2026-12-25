const {webkit}=require('playwright')
const assert=require('node:assert/strict')
const {pathToFileURL}=require('node:url')
async function test(){
 const browser=await webkit.launch()
 try{
  const p=await browser.newPage({viewport:{width:900,height:850}})
  p.setDefaultTimeout(5000)
  const errors=[]
  p.on('pageerror',e=>errors.push(e.message))
  await p.goto(pathToFileURL(process.cwd()+'/app/index.html').href)
  for(let i=0;i<3;i++){
   assert.ok(await p.locator('#geometry').isVisible())
   await p.click('.cta')
  }
  await p.click('.foot')
  await p.fill('#email','demo@example.com')
  await p.fill('#pwd','temporary')
  await p.fill('#again','temporary')
  await p.click('.cta')
  await p.waitForSelector('#model')
  await p.click('aside button:nth-child(2)')
  await p.click('#domain')
  await p.click('#menu button:last-child')
  await p.fill('textarea','幂等性')
  await p.waitForSelector('#answer:has-text("重复")')
  await p.click('nav button:nth-child(2)')
  await p.fill('#filter','幂等性')
  assert.equal(await p.locator('#rows button').count(),1)
  await p.click('#rows button')
  assert.equal(await p.inputValue('textarea'),'幂等性')
  await p.click('nav button:last-child')
  await p.fill('#url','https://example.org/v1')
  await p.fill('#key','test')
  await p.fill('#model','sample')
  p.on('dialog',d=>d.accept())
  await p.route('https://example.org/v1/chat/completions',route=>route.fulfill({
   headers:{'Access-Control-Allow-Origin':'*'},json:{choices:[{message:{content:'测试响应'}}]}
  }))
  await p.click('.cta')
  await p.fill('textarea','测试')
  await p.waitForSelector('#answer:has-text("测试响应")')
  await p.click('aside button:last-child')
  await p.fill('#lens input','80')
  await p.waitForSelector('#meaning:has-text("套印")')
  assert.deepEqual(errors,[])
 }finally{await browser.close()}
}
test().catch(e=>{console.error(e);process.exitCode=1})
