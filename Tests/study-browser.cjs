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
    let toolbar={voice:false,practice:false};
    let saved=null,mode='success',pending,rev=2,summary,nextResponse,microphone=false,dictationID;
    const reviews=[],utterances=[];
    let speech={enabled:false,choice:'default',choices:[{id:'default',label:'System voice'},{id:'gentle',label:'Gentle'}]};

    const source={id:'a'.repeat(64),sha:'a'.repeat(64),page:3},calls=[];
    const crop={rect:{x:18,y:40,width:120,height:75},revision:2,hash:'b'.repeat(64),image:'data:image/jpeg;base64,YWJj'};
    await page.exposeFunction('studyBridge',async({action,...a})=>{
      if(action==='load')return {tools:toolbar,state:saved,key:'synthetic/l/inserted',source,speech};
      if(action==='speechOptions'){Object.assign(speech,a);return true;}
      if(action==='listen'){utterances.push(a);return true;}
      if(action==='save'){saved=JSON.parse(a.snapshot);return true;}
      if(action==='summary'){summary=a;return true;}
      if(action==='metrics')return {revision:rev,lastEdit:await page.evaluate(()=>Date.now()),active:true,online:true,writing:false,changes:rev};
      if(action==='readReferenceSelection')return {text:'Equal operations preserve equality.',locator:'Handout page 2'};
      if(action==='circle')return structuredClone(crop);
      if(action==='capture'||action==='captureForTurn')return {...crop,image:'data:image/jpeg;base64,ZGVm',hash:'c'.repeat(64),revision:rev};
      if(action==='voice'){if(!microphone)throw Error('Microphone permission is off.');dictationID=a.id;return true;}
      if(action==='recall'){reviews.push(a.records);return true;}
      if(action==='request'){
        calls.push(a);
        if(mode==='timeout')throw Error('Tutor timed out.');
        if(mode==='pending')await new Promise(resolve=>{pending=resolve});
        const result=nextResponse||{title:'Probe',body:'Which operation would undo the added constant?',questions:[]};
        const policy=require('../App/StudyUI/tutor-policy.js').planTurn(a.body).receipt;
        return {source:{documentId:source.id,page:3,contentHash:a.body.context.contentHash},policy,model:'fixture',result};
      }
      return true;
    });
    await page.addInitScript(()=>{window.webkit={messageHandlers:{study:{postMessage:x=>window.studyBridge(x)}}};});
    await page.clock.install();
    await page.goto(pathToFileURL(path.resolve(__dirname,'../App/StudyUI/index.html')).href);
    const click=id=>page.locator('#'+id).click();
    const contains=(id,text)=>page.locator('#'+id).getByText(text,{exact:false}).first().waitFor();
    await contains('problem','2x + 3');
    await page.clock.fastForward(125000);await page.evaluate(()=>studyEvent('tick',true));
    assert.equal(calls.length,0);
    assert.equal(await page.locator('#quickVoice').isVisible(),false);
    assert.equal(await page.locator('#steps').isVisible(),false);
    assert.equal(await page.locator('#speakReplies').isVisible(),false);
    await page.locator('#draft').fill('A draft to keep');
    toolbar={voice:true,practice:true};
    await page.evaluate(v=>window.studyEvent('tools',v),toolbar);
    assert.equal(await page.locator('#draft').inputValue(),'A draft to keep');
    assert.equal(await page.locator('#quickVoice').isVisible(),true);
    assert.equal(await page.locator('#steps').isVisible(),true);
    await click('attach');await page.locator('#preview').waitFor();assert.equal(await page.locator('#attach').innerText(),'Change selection');
    await page.locator('#draft').fill('I am stuck.');mode='timeout';await click('ask');await contains('status','timed out');
    assert.equal(await page.locator('#draft').inputValue(),'I am stuck.');
    assert.equal(saved.problems[0].attachment.hash,crop.hash);
    mode='success';await click('ask');await contains('history','Which operation');
    assert.equal(calls.at(-1).body.context.pageImage,'');
    assert.deepEqual(utterances,[]);
    await page.getByText('Study actions',{exact:true}).click();
    await click('attachReference');await contains('referencePreview','Handout page 2');
    await page.locator('#speechVoice').selectOption('gentle');
    await page.locator('#speakReplies').check();
    await click('steps');await contains('history','x = 8 ÷ 2 = 4');
    await page.waitForFunction(()=>document.getElementById('listen').textContent==='Stop speaking');
    assert.equal(utterances.at(-1).text,saved.problems[0].solution);
    await click('listen');
    await page.locator('#draft').fill('x = 4');await page.locator('#reason').fill('Subtract 3 from each side, then divide both by 2.');
    nextResponse={title:'Supported correction',body:'The same operations preserve equality.',questions:[]};
    await click('check');await contains('history','Check this idea again tomorrow.');
    assert.deepEqual(calls.at(-1).body.study.reference,{text:'Equal operations preserve equality.',locator:'Handout page 2'});
    assert.equal(saved.problems[0].events.find(e=>e.kind==='judgment').evidence.reference.locator,'Handout page 2');
    assert.deepEqual(saved.problems[0].events.map(e=>e.kind),['question','attempt','reply','solution','correction','explanation','judgment','reviewQueued']);
    const originalID=saved.problems[0].id,session=saved.session;
    await click('voice');await contains('status','You can type');
    await page.locator('#draft').fill('Unfinished explanation');
    await page.reload();await contains('problem','2x + 3');
    assert.equal(await page.locator('#draft').inputValue(),'Unfinished explanation');assert.equal(saved.session,session);
    assert.equal(await page.locator('#speakReplies').isChecked(),true);
    assert.equal(await page.locator('#speechVoice').inputValue(),'gentle');
    assert.equal(saved.problems[0].attachment.image,crop.image);
    mode='pending';await click('ask');await page.waitForFunction(()=>document.querySelector('#ask').disabled);
    while(!pending)await new Promise(r=>setTimeout(r,10));
    const priorSpeech=utterances.length;
    await click('another');await contains('problem','3x + 4');pending();await page.waitForTimeout(20);
    assert.equal(utterances.length,priorSpeech);
    assert.equal(saved.problems[saved.index].events.length,0);assert.notEqual(saved.problems[saved.index].id,originalID);
    assert.equal((await page.locator('main').innerText()).includes('x = 5'),false);
    await page.evaluate(()=>window.studyEvent('select',0));await contains('problem','2x + 3');
    assert.equal(await page.locator('#draft').inputValue(),'Unfinished explanation');
    assert.equal(saved.problems[0].events.filter(e=>e.kind==='reviewQueued').length,1);
    await page.clock.setSystemTime(new Date(Date.now()+2*86400000));
    await page.evaluate(()=>window.studyEvent('review',0));assert.notEqual(await page.locator('#problem').innerText(),saved.problems[0].prompt);
    await page.locator('#draft').fill('x=6 independently');nextResponse={title:'Step supported',body:'The same operations preserve equality.'};
    await page.getByText('Study actions',{exact:true}).click();await page.locator('#aid').check();await page.locator('#confidence').selectOption('sure');
    mode='success';await click('check');await contains('history','The same operations');
    assert.equal(saved.problems[saved.index].events[0].kind,'reviewAttempt');assert.equal(saved.problems[saved.index].events[0].assistance,'unaided');
    assert.equal(saved.problems[0].review.completed,true);await page.locator('[data-grade="3"]').click();await page.waitForTimeout(50);
    assert.deepEqual(reviews.map(b=>b.at(-1).kind),['exposure','attempt','review']);assert.equal(summary.session,session);assert.deepEqual(errors,[]);
    await page.locator('#draft').fill('Explain my step');
    nextResponse={title:'Tutor',body:'Look at both sides. What changed?'};
    async function streamingAsk(){
      mode='pending';pending=null;await click('ask');
      while(!pending)await new Promise(r=>setTimeout(r,10));
      const turn=calls.at(-1).turn,problem=saved.problems[saved.index].id;
      const partial={turn,problem,text:'Look at both sides. What'};
      const before=utterances.length;
      await page.evaluate(v=>studyEvent('partial',v),partial);
      assert.equal(utterances.length,before);
      await page.evaluate(v=>studyEvent('partial',v),{...partial,confirmed:true});
      assert.equal(utterances.length,before);
      assert.equal((await page.locator('#status').innerText()).includes('Look at both sides'),false);
      const policy=require('../App/StudyUI/tutor-policy.js').planTurn(calls.at(-1).body).receipt;
      await page.evaluate(v=>studyEvent('partial',v),{...partial,confirmed:true,policy,text:nextResponse.body});
      await contains('listen','Stop speaking');
      assert.equal(utterances.at(-1).text.trim(),'Look at both sides.');
    }
    await streamingAsk();
    const first=utterances.at(-1);
    pending();await contains('history','Look at both sides.');
    await page.waitForFunction(()=>!document.getElementById('ask').disabled);
    assert.equal(utterances.at(-1).after,first.id);
    assert.equal(first.text+utterances.at(-1).text,nextResponse.body);
    await page.locator('#draft').fill('Another question');
    await streamingAsk();const count=utterances.length;
    await click('voice');await contains('status','You can type');pending();
    await page.waitForFunction(()=>!document.getElementById('ask').disabled);
    assert.equal(utterances.length,count);
    await page.locator('#draft').fill('Can you explain the next step?');
    await page.locator('#interruptible').check();
    await streamingAsk();const interrupted=utterances.at(-1);
    await page.evaluate(id=>studyEvent('learnerSpeaking',id),interrupted.id);
    await contains('status','Speech stopped');
    pending();await page.waitForFunction(()=>!document.getElementById('ask').disabled);
    assert.equal(utterances.at(-1).id,interrupted.id);
    microphone=true;mode='success';
    await click('quickVoice');const callsAtStart=calls.length;
    await page.evaluate(id=>studyEvent('dictation',{id,text:'Why subtract three?',done:false}),dictationID);
    assert.equal(calls.length,callsAtStart);
    await page.evaluate(id=>studyEvent('dictation',{id,text:'Why subtract three?',done:true}),dictationID);
    await page.evaluate(id=>studyEvent('dictation',{id,text:'Why subtract three?',done:true}),dictationID);
    assert.equal(calls.length,callsAtStart+1);
    assert(calls.at(-1).body.question.includes('Why subtract three?'));
    // A hypothesis is silent and transient until the learner asks the prepared question.
    mode='success';const hypothesis='Why change both sides?';
    nextResponse={title:'Hint available',body:'Possible question: '+hypothesis+'\nBoth sides represent the same value.'};
    await click('attach');await page.waitForFunction(()=>!selecting && !!p().attachment);
    rev++;const beforeHint=utterances.length,originalDraft='my unfinished question';
    await page.locator('#draft').fill(originalDraft);
    await click('observe');
    await page.clock.fastForward(125000);
    // The observer samples changed ink, so return a different crop from the frozen attachment.
    await page.evaluate(()=>studyEvent('tick',true));
    await contains('prediction','Possible question');
    assert.equal(utterances.length,beforeHint);
    assert.equal(saved.problems[saved.index].events.some(e=>e.text===hypothesis),false);
    await page.locator('#prediction summary').click();
    const callsBefore=calls.length;await click('suggestion');
    await contains('history','Both sides represent the same value.');
    assert.equal(calls.length,callsBefore);
    assert.equal(utterances.at(-1).text,'Both sides represent the same value.');
    assert.equal(await page.locator('#draft').inputValue(),originalDraft);
    const shown=saved.problems[saved.index].events.at(-1).evidence;
    assert.equal(shown.policy.skill,'observe');assert.equal(shown.crop.hash,'c'.repeat(64));
    const spokenBefore=utterances.length;
    nextResponse={title:'Tutor',body:'The final answer is 8.'};await click('explain');
    await contains('status','selected help level');assert.equal(utterances.length,spokenBefore);
    const beforeRetry=saved.problems[saved.index].events.length;
    nextResponse={title:'Tutor',body:'The same operation on each side keeps the balance.'};
    mode='pending';pending=null;await click('explain');
    await page.waitForFunction(()=>document.querySelector('#ask').disabled);
    while(!pending)await new Promise(r=>setTimeout(r,10));
    assert.equal(calls.at(-1).body.context.contentHash,'c'.repeat(64));assert.equal(await page.locator('#crop').getAttribute('src'),calls.at(-1).body.context.image);assert.equal(saved.problems[saved.index].attachment.hash,crop.hash);
    await click('clear');pending();await contains('status','selection changed');
    assert.equal(saved.problems[saved.index].events.length,beforeRetry);assert.equal(utterances.length,spokenBefore);
    await page.locator('#draft').fill('Why is the closest point a projection?');
    assert.equal(await page.locator('#demo').isVisible(),true);
    mode='ok';
    nextResponse={title:'Tutor',body:'d² = Δx² + Δy². The squared gaps measure displacement along each axis.'};
    await click('formula');
    await contains('history','squared gaps');
    const formula=saved.problems[saved.index].events.at(-1);
    assert.equal(formula.evidence.policy.skill,'formula');assert.equal(formula.assistance,'assisted');
    const beforeSample=calls.length;
    await page.evaluate(()=>studyEvent('geometrySample',true));
    await contains('problem','horizontal axis');
    await page.locator('#draft').fill('My projection draft');
    await page.evaluate(()=>studyEvent('geometrySample',true));
    assert.equal(await page.locator('#draft').inputValue(),'My projection draft');
    assert.equal(await page.locator('#demo').isVisible(),true);
    assert.equal(calls.length,beforeSample);
    for(const width of [250,320,375,768]){
      await page.setViewportSize({width,height:650});
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),'Tutor overflow at '+width);
    }
    assert.deepEqual(errors,[]);
    console.log('Speech checks passed: opt-in, selected voice, source-bound first sentence, exact continuation, dictation interruption and stale-turn suppression.');
    console.log('Browser workflows passed: freeze, timeout/retry, probe, reveal, correction, review, microphone denial, restart, stale reply and fresh same-skill problem.');
  }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
