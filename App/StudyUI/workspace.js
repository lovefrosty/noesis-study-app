'use strict';
const S=NoesisStudy, $=id=>document.getElementById(id);
const native=(action,params={})=>window.webkit.messageHandlers.study.postMessage({action,...params});
const observation=new S.Observation();
let syncing=false,nextSync=0;
let sourceMessage='Open a synced page through the private library for a live tutor reply.';
let state, source, request=null, selecting=false, hintText='', metrics={}, active=true, dictation=null, lastSave=Promise.resolve();
const p=()=>S.current(state);
const status=text=>{$('status').textContent=text;};
const ticket=()=>S.stamp(state,metrics.revision||0);
const exposed=()=>S.assisted(p());
function save(){
  const snapshot=JSON.stringify({...state,graph:S.learningGraph(state)});
  lastSave=lastSave.catch(()=>{}).then(()=>native('save',{snapshot}));lastSave.catch(e=>status('Study record could not save. '+e.message));
  return lastSave;
}
const displayKinds={question:'You asked',reply:'Tutor',hint:'Hint shown',solution:'Solution shown',attempt:'Original work',correction:'Work after assistance',explanation:'Your explanation',judgment:'Assessment',practice:'New problem',reviewAttempt:'Later response',reviewQueued:'Later review'};
function render(){
  const problem=p();$('problem').textContent=problem.prompt;
  const history=$('history'),atEnd=history.scrollHeight-history.scrollTop-history.clientHeight<12;
  history.replaceChildren();
  for(const event of problem.events){
    const article=document.createElement('article'),label=document.createElement('small'),text=document.createElement('p');
    label.textContent=(displayKinds[event.kind]||event.kind)+(event.origin?' · '+event.origin:'');text.textContent=event.text;
    article.append(label,text);
    if(event.work){const img=document.createElement('img');img.src=event.work.image;img.alt='Work submitted with this attempt';article.append(img);}
    history.append(article);
  }
  if(atEnd)history.scrollTop=history.scrollHeight;
  if($('reason').value!==(problem.reason||''))$('reason').value=problem.reason||'';
  $('rating').hidden=!problem.awaitingRating;
  $('confidence').value=problem.confidence||'';
  $('aidLabel').hidden=!problem.reviewOf;$('aid').checked=!!problem.selfReportedUnaided;
  if($('draft').value!==problem.draft)$('draft').value=problem.draft;
  $('preview').hidden=!problem.attachment;
  if(problem.attachment)$('crop').src=problem.attachment.image;else $('crop').removeAttribute('src');
  $('observe').disabled=!source;
  $('observe').textContent=state.paused?'Observation paused · resume':!source?'Observation offline':problem.attachment?'Observation on · pause':'Observation on · circle the problem area';
  $('attach').textContent=selecting?'Cancel circle':'Circle work';
  $('voice').textContent=dictation?'Stop dictation':'Dictate';
  for(const id of ['ask','check','steps','hint'])$(id).disabled=!!request;
  $('listen').disabled=!problem.events.some(e=>['reply','hint','solution','judgment'].includes(e.kind));
  native('summary',{session:state.session,problemID:problem.id,region:problem.attachment?.rect||null,problem:problem.prompt,hint:!!hintText,paused:state.paused,observing:!!source&&!!problem.attachment,
    entries:state.problems.map((v,i)=>({index:i,prompt:v.prompt,topic:v.topic||'',due:v.review?.due||0,completed:v.review?.completed||false,
      events:(v.review&&state.outbox?.some(x=>x[0].card===v.review.id)?'Later review saved here · Recall sync pending.\n\n':'')+v.events.map(e=>(displayKinds[e.kind]||e.kind)+' · '+e.text).join('\n\n')})),index:state.index}).catch(e=>status(e.message));
}
function switchTo(index){
  request=null;selecting=false;hintText='';dictation=null;observation.reset();native('resetInput').catch(()=>{});
  state.index=index;status('');render();save();
}
function put(kind,text,more={},t=ticket()){return S.record(state,t,kind,text,more);}
async function blankCrop(){
  // The deployed route requires a JPEG for text questions. No page is read.
  const c=document.createElement('canvas');c.width=c.height=2;const ctx=c.getContext('2d');ctx.fillStyle='white';ctx.fillRect(0,0,2,2);
  const image=c.toDataURL('image/jpeg');const digest=await crypto.subtle.digest('SHA-256',Uint8Array.from(atob(image.split(',')[1]),c=>c.charCodeAt(0)));
  return {image,hash:Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,'0')).join(''),rect:{x:0,y:0,width:1,height:1}};
}
async function provider(action,t,crop,text,summary){
  if(!source)throw Error(sourceMessage);
  const body=S.payload(state,t,action,source,crop,text,summary);
  const data=await native('request',{body,tag:t,observation:action==='observe'});
  if(data.source?.documentId!==source.id||data.source?.page!==source.page||data.source?.contentHash!==crop.hash)
    throw Error('The tutor returned a different source. Your draft is kept.');
  return {...data.result,model:data.model};
}
async function dispatch(action){
  const problem=p(),draft=problem.draft.trim();
  if(action==='ask'&&/^(?:please\s+)?(?:try another|give me another(?: problem)?)[.!]?$/i.test(draft))action='another';
  if(action==='another'&&problem.series!==null){
    const n=Math.max(...state.problems.map(q=>q.series??-1))+1;S.practice(state,S.algebra(n),ticket());switchTo(state.index);return;
  }
  if(action==='another'&&request){request=null;await native('cancelRequest');}
  if(request)return;
  if(action==='check'&&problem.reviewOf&&!problem.confidence){status('Choose your confidence under Study actions.');return;}
  if(action==='check'&&!draft){status('Write or dictate your step and why it works.');return;}
  if(action==='ask'&&!draft&&!problem.attachment){status('Type a question or circle part of your work.');return;}
  metrics=await native('metrics');
  if(problem!==p()||request)return;
  const t=ticket(), crop=problem.attachment, token=crypto.randomUUID(), wasAssisted=exposed(), reason=(problem.reason||'').trim();
  const isUnaidedReview=problem.reviewOf&&!wasAssisted&&problem.selfReportedUnaided;
  if(problem.prompt==='Current homework problem'&&!crop&&!draft){status('Circle your work or set the homework problem in Learn.');return;}
  const evidenceKey=JSON.stringify([draft,reason,crop?.hash||'',wasAssisted,!!isUnaidedReview]);
  let submission=problem.pendingCheck;
  request=token;render();status('Working…');
  try{
    if(observation.pending){observation.reset();await native('cancelRequest');}
    if(action==='check'&&submission?.key!==evidenceKey){
      submission={id:crypto.randomUUID(),key:evidenceKey};
      problem.pendingCheck=submission;
      put(problem.reviewOf?'reviewAttempt':wasAssisted?'correction':'attempt',draft,{
        operation:submission.id,assistance:wasAssisted?'assisted':problem.reviewOf&&!isUnaidedReview?'unspecified':'unaided',
        origin:isUnaidedReview?'Self-reported unaided':wasAssisted?'After assistance':'Learner',work:crop},t);
      if(reason)put('explanation',reason,{operation:submission.id,origin:'Learner'},t);
      if(problem.reviewOf){
        const review=state.problems.find(v=>v.id===problem.reviewOf)?.review;
        if(review?.card){
          const at=new Date(),record={kind:'attempt',id:submission.id,card:review.id,at:at.toISOString(),day:day(at),
            text:draft,image:(crop||await blankCrop()).image,confidence:problem.confidence,
            assistance:isUnaidedReview?'unaided':wasAssisted?'answer_seen':'source_just_seen',blank:false};
          queue([review.card,record]);problem.awaitingRating=record;
        }
      }
      await save();
    }
    let result, origin='Private tutor';
    if(action==='steps'&&problem.solution){result={body:problem.solution};origin=problem.series===null?'Saved worked solution':'Algebra practice';}
    else if(action==='hint'&&hintText&&hintText.revision===metrics.revision){result={body:hintText.body};hintText='';}
    else if(!source&&problem.series!==null&&['ask','hint'].includes(action)&&
      (action==='hint'||/^(?:i(?: am|.m)? (?:stuck|blocked)|help(?: me)?|where (?:do i|to) start)[.!?]?$/i.test(draft))){
      result={body:'Which operation would undo the added constant, and what would you do to the other side?'};origin='Algebra practice';
    }else {
      result=await provider(action,t,crop||await blankCrop(),action==='check'?(draft+'\nLearner explanation: '+reason).slice(0,1750):draft||'Help with this step.');
      origin=result.model||origin;
    }
    if(request!==token||!S.matches(state,t))return;
    const evidence={operation:token,origin};
    if(action==='another'){
      const q=result.questions?.[0];if(!q?.prompt?.trim()||!q?.answer?.trim()||q.prompt.trim()===problem.prompt.trim())throw Error('A different complete practice problem was not returned. Try again.');
      S.practice(state,S.problem(q.prompt,q.answer),t);switchTo(state.index);return;
    }
    if(!result.body?.trim())throw Error('The tutor returned no explanation. Retry your question.');
    const beforeHelp=wasAssisted;
    if(action==='check'){
      put('judgment',result.body,{...evidence,submission:submission.id},t);
      delete problem.pendingCheck;
      if(isUnaidedReview){const original=state.problems.find(v=>v.id===problem.reviewOf);if(original?.review)original.review.completed=true;}
      if(beforeHelp&&reason&&result.title==='Supported correction'&&problem.events.some(e=>e.kind==='attempt')&&!problem.review){
        S.review(state,t,problem.events.at(-1).id);
        if(source){
          const selected=crop||await blankCrop(),at=new Date(),review=problem.review;
          review.card={kind:'card',id:review.id,card:review.id,at:at.toISOString(),prompt:problem.prompt.slice(0,1500),
            reference:problem.solution.slice(0,3000),goal:problem.prompt.slice(0,1500),
            context:{documentId:source.id,sha256:source.sha,page:source.page,title:'Study follow-up',
              contentHash:selected.hash,image:selected.image,pageImage:selected.image,rect:selected.rect,selection:true}};
          queue([review.card,{kind:'exposure',id:crypto.randomUUID(),card:review.id,at:at.toISOString(),day:day(at)}]);
        }
        put('reviewQueued','Check this idea again tomorrow.',{operation:token},t);
      }
    }else{
      if(action==='ask')put('question',draft||'About the attached work',{operation:token,work:crop},t);
      // Preserve explicitly submitted pre-help ink even when help was requested before a check.
      if(!beforeHelp&&crop&&!problem.events.some(e=>e.kind==='attempt'))put('attempt','Attached before assistance.',{operation:token,work:crop},t);
      put(action==='steps'?'solution':action==='hint'?'hint':'reply',result.body,evidence,t);
    }
    if(['ask','check'].includes(action)&&p().draft.trim()===draft)p().draft='';
    if(action==='check'&&problem.reason===reason)problem.reason='';
    await save();status('');
  }catch(e){if(request===token)status(e.message+' Your question and attachment are kept.');}
  finally{if(request===token){request=null;render();void flushReviews();}}
}
const day=d=>[d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
function queue(records){
  if(source?.local){
    state.reviewRecords??={};
    for(const record of records)state.reviewRecords[record.id]=record;
  }else (state.outbox??=[]).push(records);
}
async function flushReviews(){
  if(source?.local||syncing||!source||!active||!state?.outbox?.length||Date.now()<nextSync)return;
  syncing=true;
  try{
    if(!(await native('metrics')).online)return;
    while(state.outbox.length){
      const batch=state.outbox[0];await native('recall',{records:batch});state.outbox.shift();await save();
    }
    render();
  }catch{nextSync=Date.now()+60000;}
  finally{syncing=false;}
}
$('rating').onclick=async e=>{
  const grade=Number(e.target.dataset.grade),problem=p(),attempt=problem.awaitingRating;
  if(![1,2,3].includes(grade)||!attempt)return;
  const parent=state.problems.find(v=>v.id===problem.reviewOf);
  const record={kind:'review',id:crypto.randomUUID(),card:attempt.card,at:new Date().toISOString(),attempt:attempt.id,grade,note:''};
  queue([parent.review.card,attempt,record]);delete problem.awaitingRating;put('rating',['','Again','Hard','Good'][grade],{origin:'Learner',submission:attempt.id});
  await save();render();void flushReviews();
};
async function tick(){
  void flushReviews();
  if(!state||!source||!active||request||state.paused||!p().attachment)return;
  metrics=await native('metrics');
  await observation.sample({s:state,rev:metrics.revision,active:metrics.active,online:metrics.online,
    region:p().attachment.rect,busy:!!request||metrics.writing,lastEdit:metrics.lastEdit,
    capture:rect=>native('capture',{rect}),send:(crop,t)=>provider('observe',t,crop,'',{changes:metrics.changes}),
    valid:t=>active&&metrics.active&&S.matches(state,t)&&!request&&metrics.revision===t.revision,
    signal:hint=>{hintText={body:hint,revision:metrics.revision};render();}});
}
window.studyEvent=async function(kind,v){
  if(!state)return;
  if(kind==='flush'){await save();return true;}
  if(kind==='tick'){await tick();return;}
  if(kind==='active'){active=v;if(!v){observation.reset();dictation=null;render();}return;}
  if(kind==='revision'){metrics.revision=v;return;}
  if(kind==='voiceStopped'){dictation=null;render();return;}
  if(kind==='select'){if(v!==state.index)switchTo(v);return;}
  if(kind==='review'){
    const original=state.problems[v];if(!original?.review||original.review.completed||Date.now()<original.review.due)return;
    const existing=state.problems.findIndex(q=>q.reviewOf===original.id);
    if(existing>=0){switchTo(existing);return;}
    const q=S.problem(original.prompt,original.solution,original.series);q.reviewOf=original.id;S.add(state,q);switchTo(state.index);return;
  }
  if(kind==='topic'){p().topic=String(v).trim().slice(0,150);await save();render();return;}
  if(kind==='problem'){const prompt=String(v).trim().slice(0,1500);if(prompt){S.add(state,S.problem(prompt));switchTo(state.index);}return;}
  if(kind==='hint'){if(hintText)await dispatch('hint');return;}
  if(kind==='dictation'){if(dictation&&v.id===dictation.id&&p().id===dictation.problem){p().draft=(dictation.prefix+' '+v.text).trim().slice(0,1800);if(v.done)dictation=null;render();save();}return;}
  if(kind==='partial' && request && v.problem===p().id){status(v.text);return;}
  if(kind==='error'){status(v);dictation=null;render();}
};
$('reason').oninput=()=>{p().reason=$('reason').value;save();};
$('confidence').onchange=()=>{p().confidence=$('confidence').value;save();};
$('aid').onchange=()=>{p().selfReportedUnaided=$('aid').checked;save();};
$('draft').oninput=()=>{p().draft=$('draft').value;save();};
for(const action of ['ask','steps','another','check','hint'])$(action).onclick=()=>dispatch(action).catch(e=>status(e.message));
$('set').onclick=()=>{if(p().draft.trim())studyEvent('problem',p().draft);else status('Type the homework problem first.');};
$('attach').onclick=async()=>{
  if(selecting){await native('cancelCircle');return;}
  const problem=p();selecting=true;render();status('Circle a small area on the notebook.');
  try{const crop=await native('circle');if(problem!==p())return;if(!crop){status('No ink attached. Circle a written step.');return;}
    problem.attachment=crop;observation.reset();observation.digest=crop.hash;await save();status('Work attached.');}
  catch(e){status(e.message);}finally{selecting=false;render();}
};
$('clear').onclick=()=>{p().attachment=null;observation.reset();hintText='';render();save();};
$('listen').onclick=()=>native('listen',{text:p().events.filter(e=>['reply','hint','solution','judgment'].includes(e.kind)).at(-1)?.text||''}).catch(e=>status(e.message));
$('voice').onclick=async()=>{
  if(dictation){await native('stopVoice');return;}
  const id=crypto.randomUUID();dictation={id,problem:p().id,prefix:p().draft};render();
  try{await native('voice',{id});}catch(e){dictation=null;status(e.message+' You can type here.');render();}
};
$('observe').onclick=()=>{state.paused=!state.paused;observation.reset();if(state.paused){hintText='';native('cancelObservation');}render();save();};
(async()=>{const config=await native('load');source=config.source;sourceMessage=config.sourceMessage||sourceMessage;state=config.state||S.create(config.key,config.sample);
  if(state.version!==1||state.key!==config.key)throw Error('Saved session could not be opened.');
  metrics=await native('metrics');render();await save();
})().catch(e=>status(e.message));
