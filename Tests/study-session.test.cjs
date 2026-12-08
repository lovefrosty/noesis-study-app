const {test}=require('node:test');
const assert=require('node:assert/strict');
require('../App/StudyUI/session.js');
const S=globalThis.NoesisStudy;
const sID='a'.repeat(64),source={id:sID,sha:sID,page:7},rect={x:22,y:50,width:120,height:80};
const crop={image:'data:image/jpeg;base64,YWJj',hash:'b'.repeat(64),rect};
function clock(){
  let now=0,captures=0,sends=0,signals=0;
  const s=S.create('doc/r/7'), gate=new S.Observation(()=>now);
  assert.equal(s.paused,true);
  s.paused=false; // The learner enabled observation for this test.
  const args={s,rev:1,active:true,online:true,region:rect,busy:false,lastEdit:10,
    capture:async()=>{captures++;return crop},send:async()=>{sends++;return {title:'Hint available',body:'Why subtract from both sides?'}},
    valid:()=>true,signal:()=>signals++};
  return {s,args,gate,at:n=>{now=n},counts:()=>[captures,sends,signals]};
}
test('sampling respects the first two minutes, active changes, empties and crop digest',async()=>{
  const c=clock();c.at(119999);await c.gate.sample(c.args);assert.deepEqual(c.counts(),[0,0,0]);
  c.at(120000);
  for(const override of [{active:false},{online:false},{busy:true},{region:null},{lastEdit:null}])await c.gate.sample({...c.args,...override});
  c.s.paused=true;await c.gate.sample(c.args);c.s.paused=false;assert.deepEqual(c.counts(),[0,0,0]);
  await c.gate.sample(c.args);assert.deepEqual(c.counts(),[1,1,1]);
  c.at(240000);await c.gate.sample(c.args);assert.deepEqual(c.counts(),[1,1,1]);
  await c.gate.sample({...c.args,rev:2});assert.deepEqual(c.counts(),[2,1,1]);
  c.at(360000);await c.gate.sample({...c.args,rev:3,lastEdit:355000,capture:async()=>null});assert.deepEqual(c.counts(),[2,1,1]);
  assert.equal(JSON.stringify(c.s).includes(crop.image),false);
});
test('one pending observer; switching the problem discards its hint',async()=>{
  const c=clock();c.at(120000);
  let finish,entered;const waiting=new Promise(r=>entered=r);
  const result=new Promise(r=>finish=r);
  const run=c.gate.sample({...c.args,send:()=>{entered();return result}});await waiting;
  await c.gate.sample(c.args);assert.equal(c.counts()[0],1);
  S.add(c.s,S.algebra(1));finish({title:'Hint available',body:'stale'});await run;assert.equal(c.counts()[2],0);
});
test('an obsolete ink revision or pause suppresses pending hint',async()=>{
  for(const invalidate of ['edit','pause']){
    const c=clock();c.at(120000);let current=true;
    await c.gate.sample({...c.args,valid:()=>current,send:async()=>{if(invalidate==='edit')current=false;else c.s.paused=true;return {title:'Hint available',body:'stale'}}});
    assert.equal(c.counts()[2],0);
  }
});
test('observation uses only the selected crop and omits conversation history',()=>{
  const state=S.create('page-key'), tag=S.stamp(state,44);
  S.record(state,tag,'question','Previous question');
  const request=S.payload(state,tag,'observe',source,crop,'',{changes:985});
  assert.deepEqual(request.history,[]);
  assert.equal(request.context.image,crop.image);
  assert.equal(request.context.pageImage,'');
  assert.equal(JSON.parse(request.context.text).changes,99);
  S.add(state,S.algebra(1));
  assert.throws(()=>S.payload(state,tag,'ask',source,crop,'stale'));
});
test('original response, solution exposure, correction, judgment and later review preserve provenance',()=>{
  const s=S.create('doc/r/7'),t=S.stamp(s,3);
  S.record(s,t,'attempt','x=7',{operation:'submit-1'});S.record(s,t,'attempt','x=7',{operation:'submit-1'});
  S.record(s,t,'solution',S.current(s).solution);S.record(s,t,'correction','x=4');S.record(s,t,'explanation','Subtract 3 from both sides.');
  S.record(s,t,'judgment','Supported correction');const p=S.current(s);const id=p.events.at(-1).id;
  S.review(s,t,id,100);const review=p.review;S.review(s,t,id,5000);
  assert.equal(review,p.review);assert.equal(review.due,86400100);
  assert.equal(p.events[0].text,'x=7');assert.equal(p.events.length,5);assert.equal(S.assisted(p),true);
  S.add(s,S.algebra(1));assert.notEqual(S.current(s).prompt,p.prompt);assert.equal(S.current(s).events.length,0);assert.equal(S.assisted(S.current(s)),false);
});
test('saved learning graph retains practice, original work, assistance and later review provenance',()=>{
  const state=S.create('local-writing-pad'), t=S.stamp(state,4);
  S.record(state,t,'attempt','First attempt',{operation:'try1',assistance:'unaided'});
  S.record(state,t,'solution','Shown steps');
  S.record(state,t,'judgment','Supported correction',{submission:'try1'});
  const original=S.current(state), [attempt,,judgment]=original.events;
  S.review(state,t,judgment.id,100);
  S.practice(state,S.algebra(1),t);
  const graph=S.learningGraph(JSON.parse(JSON.stringify(state)));
  assert.ok(graph.nodes.some(n=>n.id===attempt.id && n.assistance==='unaided'));
  for(const [from,to,kind] of [[judgment.id,attempt.id,'assesses'],[judgment.id,original.review.id,'scheduled'],[S.current(state).id,original.id,'practiceOf']]){
    assert.ok(graph.edges.some(e=>e.from===from&&e.to===to&&e.kind===kind));
  }
  assert.equal(new Set(graph.nodes.map(n=>n.id)).size,graph.nodes.length);
});

test('quiet prediction separates the suggested learner question from the requested hint',async()=>{
  const c=clock(),signals=[];c.at(120000);
  await c.gate.sample({...c.args,send:async()=>({title:'Hint available',body:'Possible question: Why subtract three?\nUndo the constant on each side.'}),signal:(...s)=>signals.push(s)});
  assert.deepEqual(signals,[['Undo the constant on each side.','Why subtract three?']]);
  assert.deepEqual(c.s.problems[0].events,[]);
});

test('reference and graph evidence are bounded to an explicit turn on this problem',()=>{
  const state=S.create('page'), t=S.stamp(state,3), problem=S.current(state);
  problem.reference={locator:'Handout p2',text:'A'.repeat(700)};
  S.record(state,t,'attempt','learner '+ 'x'.repeat(202));
  S.record(state,t,'solution','prior help');
  S.record(state,t,'explanation','own reasoning');
  const ask=S.payload(state,t,'explain',source,crop,'Why?'), observe=S.payload(state,t,'observe',source,crop,'');
  assert.equal(ask.study.reference.text.length,500);
  assert.equal(ask.study.evidence.length,3);assert(ask.study.evidence.every(e=>e.length<=200));
  assert.equal(observe.study.evidence,undefined);assert.equal(observe.study.reference,undefined);
  S.add(state,S.algebra(1));
  const fresh=S.payload(state,S.stamp(state,3),'ask',source,crop,'Why?');
  assert.deepEqual(fresh.study.evidence,[]);assert.equal(fresh.study.reference,undefined);
});

test('changed-cue review and same-problem retry cannot be confused in the graph',()=>{
  const state=S.create('page'), original=S.current(state);
  const fresh=S.reviewProblem(state,original);assert.notEqual(original.prompt,fresh.prompt);
  assert.equal(fresh.reviewOf,original.id);assert.equal(fresh.reviewCue,'changed example');
  S.add(state,fresh);
  assert.equal(S.learningGraph(state).edges.find(e=>e.from===fresh.id&&e.kind==='reviewOf').cue,'changed example');
  const handout=S.problem('Explain this recorded outcome.');
  const repeat=S.reviewProblem(state,handout);
  assert.equal(repeat.prompt,handout.prompt);assert.equal(repeat.reviewCue,'same problem');
});

test('new sample starts with the projection handout and independent evidence',()=>{
  const first=S.current(S.create('local-writing-pad','projection'));
  assert.equal(first.sampleID,'closest-point.v1');
  assert.equal(first.topic,'Orthogonal projection');
  assert.equal(S.assisted(first),false);
  assert.deepEqual(first.events,[]);
  assert.equal(S.current(S.create('blank',false)).topic,undefined);
  assert.match(S.current(S.create('legacy',true)).prompt,/Solve 2x/);
});
