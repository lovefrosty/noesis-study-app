// Runs the shipped tutor HTML/JS in an isolated browser with a synthetic native bridge.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_BIN||undefined});
  try{
    const page=await browser.newPage({viewport:{width:340,height:380}}),errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    let saved=null,mode='success',pending,rev=2,summary,nextResponse;
    const reviews=[];
    const source={id:'a'.repeat(64),sha:'a'.repeat(64),page:3},calls=[];
    const crop={rect:{x:18,y:40,width:120,height:75},revision:2,hash:'b'.repeat(64),image:'data:image/jpeg;base64,YWJj'};
    await page.exposeFunction('studyBridge',async({action,...a})=>{
      if(action==='load')return {state:saved,key:'synthetic/r/3',source};
      if(action==='save'){saved=JSON.parse(a.snapshot);return true;}
      if(action==='summary'){summary=a;return true;}
      if(action==='metrics')return {revision:rev,lastEdit:Date.now(),active:true,online:true,writing:false,changes:rev};
      if(action==='circle')return structuredClone(crop);
      if(action==='voice')throw Error('Microphone permission is off.');
      if(action==='recall'){reviews.push(a.records);return true;}
      if(action==='request'){
        calls.push(a);
        if(mode==='timeout')throw Error('Tutor timed out.');
        if(mode==='pending')await new Promise(resolve=>{pending=resolve});
        const result=nextResponse||{title:'Probe',body:'Which operation would undo the added constant?',questions:[]};
        return {source:{documentId:source.id,page:3,contentHash:a.body.context.contentHash},model:'fixture',result};
      }
      return true;
    });
    await page.addInitScript(()=>{window.webkit={messageHandlers:{study:{postMessage:x=>window.studyBridge(x)}}};});
    await page.goto(pathToFileURL(path.resolve(__dirname,'../App/StudyUI/index.html')).href);
    const click=id=>page.locator('#'+id).click();
    const contains=(id,text)=>page.locator('#'+id).getByText(text,{exact:false}).first().waitFor();
    await contains('problem','2x + 3');await click('attach');await page.locator('#preview').waitFor();
    await page.locator('#draft').fill('I am stuck.');mode='timeout';await click('ask');await contains('status','timed out');
    assert.equal(await page.locator('#draft').inputValue(),'I am stuck.');
    assert.equal(saved.problems[0].attachment.hash,crop.hash);
    mode='success';await click('ask');await contains('history','Which operation');
    assert.equal(calls.at(-1).body.context.pageImage,'');
    await click('steps');await contains('history','x = 8 ÷ 2 = 4');
    await page.getByText('Study actions',{exact:true}).click();
    await page.locator('#draft').fill('x = 4');await page.locator('#reason').fill('Subtract 3 from each side, then divide both by 2.');
    nextResponse={title:'Supported correction',body:'The same operations preserve equality.',questions:[]};
    await click('check');await contains('history','Check this idea again tomorrow.');
    assert.deepEqual(saved.problems[0].events.map(e=>e.kind),['question','attempt','reply','solution','correction','explanation','judgment','reviewQueued']);
    const originalID=saved.problems[0].id,session=saved.session;
    await click('voice');await contains('status','You can type');
    await page.locator('#draft').fill('Unfinished explanation');
    await page.reload();await contains('problem','2x + 3');
    assert.equal(await page.locator('#draft').inputValue(),'Unfinished explanation');assert.equal(saved.session,session);
    assert.equal(saved.problems[0].attachment.image,crop.image);
    mode='pending';await click('ask');await page.waitForFunction(()=>document.querySelector('#ask').disabled);
    while(!pending)await new Promise(r=>setTimeout(r,10));
    await click('another');await contains('problem','3x + 4');pending();await page.waitForTimeout(20);
    assert.equal(saved.problems[saved.index].events.length,0);assert.notEqual(saved.problems[saved.index].id,originalID);
    assert.equal((await page.locator('main').innerText()).includes('x = 5'),false);
    await page.evaluate(()=>window.studyEvent('select',0));await contains('problem','2x + 3');
    assert.equal(await page.locator('#draft').inputValue(),'Unfinished explanation');
    assert.equal(saved.problems[0].events.filter(e=>e.kind==='reviewQueued').length,1);
    await page.clock.install({time:new Date(Date.now()+2*86400000)});
    await page.evaluate(()=>window.studyEvent('review',0));await page.locator('#draft').fill('x=4 independently');
    await page.getByText('Study actions',{exact:true}).click();await page.locator('#aid').check();await page.locator('#confidence').selectOption('sure');
    mode='success';await click('check');await contains('history','The same operations');
    assert.equal(saved.problems[saved.index].events[0].kind,'reviewAttempt');assert.equal(saved.problems[saved.index].events[0].assistance,'unaided');
    assert.equal(saved.problems[0].review.completed,true);await page.locator('[data-grade="3"]').click();await page.waitForTimeout(50);
    assert.deepEqual(reviews.map(b=>b.at(-1).kind),['exposure','attempt','review']);assert.equal(summary.session,session);assert.deepEqual(errors,[]);
    console.log('Browser workflows passed: freeze, timeout/retry, probe, reveal, correction, review, microphone denial, restart, stale reply and fresh same-skill problem.');
  }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
