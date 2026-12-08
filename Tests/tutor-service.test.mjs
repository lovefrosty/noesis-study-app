import test from 'node:test';
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createHash,randomBytes} from 'node:crypto';
import {createTutorServer} from '../service/tutor.mjs';
const hash=x=>createHash('sha256').update(x).digest('hex');
test('private relay rejects unauthorized and mismatched crops, streams and binds completion to the page',async t=>{
  const token=randomBytes(32).toString('hex'), data=Buffer.from('synthetic crop');
  let calls=0;
  const server=createTutorServer({tokenHashes:new Set([hash(token)]),model:'fixture',dailyLimit:1,
    async *generate(input){calls++;assert.equal(input.messages.at(-1).content[1].source.data,data.toString('base64'));yield 'Divide ';yield 'both sides.';}});
  server.listen(0,'127.0.0.1');await once(server,'listening');
  t.after(()=>server.close());
  const url='http://127.0.0.1:'+server.address().port+'/v1/tutor';
  const body={task:'question',history:[],question:'What next?',study:{goal:'Solve 3x=12'},context:{documentId:'1'.repeat(64),page:1,pageImage:'',image:'data:image/jpeg;base64,'+data.toString('base64'),contentHash:hash(data)}};
  const post=(b,auth)=>fetch(url,{method:'POST',headers:{authorization:'Bearer '+auth},body:JSON.stringify(b)});
  assert.equal((await post(body,'invalid')).status,401);
  assert.equal((await post({...body,context:{...body.context,contentHash:'0'.repeat(64)}},token)).status,400);
  const response=await post(body,token);assert.equal(response.status,200);
  const frames=(await response.text()).trim().split('\n').map(JSON.parse);
  assert.equal(frames[0].delta,'Divide both sides.');
  assert.equal(frames[0].policy.skill,'hint');
  assert.deepEqual(frames[0].policy,frames.at(-1).final.policy);
  assert.deepEqual(frames[0].source,frames.at(-1).final.source);
  assert.equal(frames.at(-1).final.result.body,'Divide both sides.');
  assert.deepEqual(frames.at(-1).final.source,{documentId:body.context.documentId,page:1,contentHash:hash(data)});
  assert.equal((await post(body,token)).status,429);assert.equal(calls,1);
});

import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {PilotLedger,fundedSettings} from '../service/ledger.mjs';
import {openAI} from '../service/openai.mjs';

test('funded pilot keeps identity, revocation and both budget caps across relay restarts',async t=>{
  const dir=mkdtempSync(join(tmpdir(),'noesis-usage-')),file=join(dir,'funding.sqlite');
  const limits={dailyLimit:10,testerCents:4,pilotCents:6,cost:{tutor:4,speech:2}};
  let speechCalls=0;
  const open=async()=>{
    const ledger=new PilotLedger(file);
    const server=createTutorServer({ledger,limits,model:'fixture',async *generate(){yield 'Divide both sides.';},
      async speech({text,voice}){speechCalls++;assert.equal(text,'Divide both sides.');assert.equal(voice,'coral');return Buffer.from([1,2,3]);}});
    server.listen(0,'127.0.0.1');await once(server,'listening');
    return {ledger,post:(route,token,body={})=>fetch('http://127.0.0.1:'+server.address().port+'/v1/'+route,{
      method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify(body)}),
      close:async()=>{await new Promise(resolve=>server.close(resolve));ledger.close();}};
  };
  let relay=await open();
  t.after(async()=>{await relay.close();rmSync(dir,{recursive:true,force:true});});
  const a=relay.ledger.issue(),b=relay.ledger.issue(),c=relay.ledger.issue();
  const spoken={text:'Divide both sides.',voice:'coral'};
  assert.deepEqual(await (await relay.post('pair',a)).json(),{paired:true,speech:true});
  assert.equal((await relay.post('speech',a,{...spoken,voice:'unlisted'})).status,400);
  assert.equal((await relay.post('speech','0'.repeat(32),spoken)).status,401);
  const audio=await relay.post('speech',a,spoken);
  assert.equal(audio.headers.get('content-type'),'audio/mpeg');
  assert.deepEqual([...new Uint8Array(await audio.arrayBuffer())],[1,2,3]);
  assert.equal((await relay.post('speech',a,spoken)).status,200);
  await relay.close();relay=await open();
  assert.equal((await relay.post('speech',a,spoken)).status,429);
  relay.ledger.revoke(hash(a));
  assert.equal((await relay.post('pair',a)).status,401);
  assert.equal((await relay.post('pair',b)).status,200);
  assert.equal((await relay.post('speech',b,spoken)).status,200);
  assert.equal((await relay.post('speech',c,spoken)).status,429);
  assert.equal(speechCalls,3);
});

test('rejects disallowed answers before content can reach display or speech, retaining the reservation',async t=>{
  const token=randomBytes(32).toString('hex'),data=Buffer.from('synthetic');
  const server=createTutorServer({tokenHashes:new Set([hash(token)]),model:'fixture',dailyLimit:1,
    async *generate(){yield 'The final answer is ';yield '42.';}});
  server.listen(0,'127.0.0.1');await once(server,'listening');t.after(()=>server.close());
  const url='http://127.0.0.1:'+server.address().port+'/v1/tutor';
  const body={action:'hint',task:'question',history:[],question:'A hint?',study:{goal:'Find the value'},
    context:{documentId:'2'.repeat(64),page:3,pageImage:'',image:'data:image/jpeg;base64,'+data.toString('base64'),contentHash:hash(data)}};
  const post=()=>fetch(url,{method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify(body)});
  const frames=(await (await post()).text()).trim().split('\n').map(JSON.parse);
  assert.equal(frames.length,1);assert.ok(frames[0].error);
  assert.doesNotMatch(JSON.stringify(frames),/42|delta|final/i);
  assert.equal((await post()).status,429);
});

test('funded startup requires complete nonzero budgets and a persistent absolute path',()=>{
  assert.throws(()=>fundedSettings({}),/LEDGER/);
  const env={NOESIS_LEDGER:'/private/relay.sqlite',NOESIS_TESTER_DAILY_CALLS:'10',NOESIS_TESTER_CAP_CENTS:'20',
    NOESIS_PILOT_CAP_CENTS:'40',NOESIS_TURN_RESERVE_CENTS:'4',NOESIS_SPEECH_RESERVE_CENTS:'2'};
  for(const key of Object.keys(env).slice(1))assert.throws(()=>fundedSettings({...env,[key]:'0'}));
  assert.equal(fundedSettings(env).pilotCents,40);
});

test('OpenAI provider sends a scoped low-detail Responses input and capped speech via an injected transport',async()=>{
  const paths=[];
  const provider=openAI('synthetic-fixture','fixture-model',async(url,req)=>{
    paths.push(new URL(url).pathname);
    const body=JSON.parse(req.body);
    assert.equal(req.redirect,'error');
    if(url.endsWith('/responses')){
      assert.equal(body.store,false);assert.equal(body.max_output_tokens,1800);assert.equal(body.input[0].content[1].detail,'low');
      assert.equal(body.instructions,'Hint only.');
      const events=[{type:'response.output_text.delta',delta:'Divide both sides.'},{type:'response.completed'}];
      return new Response(events.map(e=>'data: '+JSON.stringify(e)+'\n\n').join(''));
    }
    assert.equal(body.voice,'onyx');assert.equal(body.model,'gpt-4o-mini-tts');
    return new Response(new Uint8Array([1]),{headers:{'Content-Type':'audio/mpeg'}});
  });
  const gen=provider.generate({system:'Hint only.',messages:[{role:'user',content:[
    {type:'text',text:'A hint?'},{type:'image',source:{data:'AA=='}}]}]});
  const chunks=[];for await(const chunk of gen)chunks.push(chunk);
  assert.equal(chunks.join(''),'Divide both sides.');
  assert.deepEqual([...await provider.speech({text:'Divide both sides.',voice:'onyx'})],[1]);
  assert.deepEqual(paths,['/v1/responses','/v1/audio/speech']);
});

test('selected reference and same-problem history reach requested turns only within bounded fields',async t=>{
  const token=randomBytes(32).toString('hex'),data=Buffer.from('crop');
  const captures=[];
  const server=createTutorServer({tokenHashes:new Set([hash(token)]),model:'fixture',
    async *generate(input){captures.push(input.messages.at(-1).content[0].text);yield input.structured?'{"title":"Continue","body":""}':'Look at the coefficient.';}});
  server.listen(0,'127.0.0.1');await once(server,'listening');t.after(()=>server.close());
  const study={goal:'Find the coefficient.',reference:{text:'scaling',locator:'page 2'},evidence:['attempted yesterday']};
  const post=async(action,fields)=>fetch('http://127.0.0.1:'+server.address().port+'/v1/tutor',{method:'POST',headers:{authorization:'Bearer '+token},
    body:JSON.stringify({task:'question',action,question:'What next?',history:[],study:fields,
      context:{documentId:'2'.repeat(64),page:1,pageImage:'',image:'data:image/jpeg;base64,'+data.toString('base64'),contentHash:hash(data)}})});
  assert.equal((await post('hint',{...study,evidence:['x'.repeat(201)]})).status,400);
  const requested=await post('hint',study);assert.match(await requested.text(),/Look at the coefficient/);
  const observed=await post('observe',study);assert.match(await observed.text(),/Continue/);
  assert.match(captures[0],/scaling/);assert.match(captures[0],/attempted yesterday/);
  assert.doesNotMatch(captures[1],/scaling|attempted yesterday/);
});
