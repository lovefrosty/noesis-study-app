'use strict';
const S=NoesisStudy, P=NoesisTutorPolicy, $=id=>document.getElementById(id);
const native=(action,params={})=>window.webkit.messageHandlers.study.postMessage({action,...params});
const observation=new S.Observation();
let syncing=false,nextSync=0;
let sourceMessage='Open a synced page through the private library for a live tutor reply.';
let state, source, request=null, selecting=false, hintText='', metrics={}, active=true, dictation=null, lastSave=Promise.resolve();
let toolbar = {voice:false, practice:false};
let visualOpen = false;
let speechEpoch=0, playing=null, spokenTurn=null;
const speakable=e=>['reply','hint','solution','judgment'].includes(e.kind);
function speechControls(){
  const speaking=!!playing || !!spokenTurn?.prefix;
  $('listen').textContent=speaking?'Stop speaking':'Listen';
  $('listen').hidden = !speaking && !p().events.some(speakable);
  $('listen').disabled=!speaking && (!!dictation || !p().events.some(speakable));
}
function silence(){
  speechEpoch++;spokenTurn=null;playing=null;speechControls();
  native('stopPlayback').catch(e=>status(e.message));
}
function readAloud(text,automatic,after=null){
  if(!active||dictation||!text.trim())return;
  const id=crypto.randomUUID();playing=id;speechControls();
  native('listen',{text,id,automatic,tag:ticket(),after}).then(ok=>{
    if(!ok && playing===id){playing=null;spokenTurn=null;speechControls();}
  }).catch(e=>{if(playing===id){playing=null;spokenTurn=null;speechControls();status(e.message);}});
  return id;
}
function firstSentence(text){
  // Require the next sentence to have started. A decimal point is not a boundary.
  if(!globalThis.Intl?.Segmenter)return '';
  const pieces=new Intl.Segmenter('en',{granularity:'sentence'}).segment(text)[Symbol.iterator]();
  const first=pieces.next().value;
  return first && !pieces.next().done && /[.!?][”’"']?\s*$/u.test(first.segment) ? first.segment : '';
}
const p=()=>S.current(state);
const status=text=>{$('status').textContent=text;};
const ticket=()=>S.stamp(state,metrics.revision||0);
const exposed=()=>S.assisted(p());
function save(){
  const snapshot=JSON.stringify({...state,graph:S.learningGraph(state)});
  lastSave=lastSave.catch(()=>{}).then(()=>native('save',{snapshot}));lastSave.catch(e=>status('Study record could not save. '+e.message));
  return lastSave;
}
const displayKinds={visualHelp:'Visual help viewed',question:'You asked',reply:'Tutor',hint:'Hint shown',solution:'Solution shown',attempt:'Original work',correction:'Work after assistance',explanation:'Your explanation',judgment:'Assessment',practice:'New problem',reviewAttempt:'Later response',reviewQueued:'Later review'};
let lastSentSelection=null;
function composerLabels(problem){
  $('ask').textContent=problem.attachment && !problem.draft.trim()?'Ask about this step':'Ask';
  const latestQuestion = problem.events.findLast(event => event.kind === 'question');
  const latestReply = problem.events.findLast(event => event.kind === 'reply');
  const context = [problem.prompt, problem.topic, problem.draft, latestQuestion?.text, latestReply?.text].join(' ');
  $('demo').hidden = visualOpen || (!toolbar.demos && !/\b(?:closest[- ]point|orthogonal projection|perpendicular distance|nearest[- ]point)\b/i.test(context));
}
function render(){
  const problem=p();$('problem').textContent=problem.prompt;
  const history=$('history'),atEnd=history.scrollHeight-history.scrollTop-history.clientHeight<12;
  history.replaceChildren();
  for(const event of problem.events){
    const article=document.createElement('article'),label=document.createElement('small'),text=document.createElement('p');
    article.dataset.kind=event.kind;
    label.textContent=(displayKinds[event.kind]||event.kind)+(event.origin?' · '+event.origin:'');text.textContent=event.text;
    article.append(label,text);
    if(event.work){const img=document.createElement('img');img.src=event.work.image;img.alt='Work submitted with this attempt';article.append(img);}
    if(event.evidence?.policy&&speakable(event)){
      const details=document.createElement('details'),summary=document.createElement('summary'),description=document.createElement('small');
      summary.textContent='About this reply';
      const receipt=event.evidence;
      const inputs=[receipt.documentPage?'Page '+receipt.documentPage:'This page',receipt.crop?'selected ink at revision '+receipt.crop.revision:'typed context'];
      description.textContent=[receipt.policy.skill+' · '+receipt.policy.version,...inputs,receipt.reference?.locator,receipt.model||receipt.origin].filter(Boolean).join(' · ');
      details.append(summary,description);article.append(details);
    }
    history.append(article);
  }
  if(atEnd)history.scrollTop=history.scrollHeight;
  if($('reason').value!==(problem.reason||''))$('reason').value=problem.reason||'';
  $('rating').hidden=!problem.awaitingRating;
  $('confidence').value=problem.confidence||'';
  $('aidLabel').hidden=!problem.reviewOf;$('aid').checked=!!problem.selfReportedUnaided;
  if($('draft').value!==problem.draft)$('draft').value=problem.draft;
  $('referencePreview').hidden=!problem.reference;
  $('quotedReference').textContent=problem.reference?problem.reference.locator+' · '+problem.reference.text:'';
  $('preview').hidden=!problem.attachment;
  const sent=lastSentSelection?.problem===problem && lastSentSelection.attachment===problem.attachment ? lastSentSelection.crop : null;
  if(problem.attachment)$('crop').src=(sent||problem.attachment).image;else $('crop').removeAttribute('src');
  $('cropCaption').textContent=sent?'Sent with your question':'Selected area · Ask uses the latest ink here.';
  $('observe').disabled=!source;
  $('observe').textContent=state.paused?'Start quiet observation':!source?'Observation offline':problem.attachment?'Observation on · pause':'Observation on · circle the problem area';
  const target=problem.attachment?$('selectionActions'):$('composerActions');
  if($('attach').parentNode!==target){
    if(problem.attachment)target.append($('attach'));else target.insertBefore($('attach'),$('listen'));
  }
  $('attach').textContent=selecting?'Cancel circle':problem.attachment?'Change selection':'Circle work';
  $('voice').textContent=dictation?'Stop dictation':'Dictate an editable draft';
  $('quickVoice').hidden = !toolbar.voice && !dictation?.quick;
  $('practiceShortcuts').hidden = !toolbar.practice;
  $('quickVoice').textContent=dictation?.quick?'Send question':'Ask by voice';
  composerLabels(problem);$('solution').hidden=toolbar.practice;
  for(const id of ['ask','check','steps','hint','explain','formula','solution'])$(id).disabled=!!request;
  speechControls();
  $('prediction').hidden=!hintText?.question;
  if(!hintText?.question)$('prediction').open=false;
  $('suggestion').disabled=!!request;
  $('suggestion').textContent=hintText?.question?'Ask: '+hintText.question:'';
  native('summary',{pending:!!request,session:state.session,problemID:problem.id,region:problem.attachment?.rect||null,problem:problem.prompt,hint:!!hintText,paused:state.paused,observing:!!source&&!!problem.attachment,
    entries:state.problems.map((v,i)=>({index:i,prompt:v.prompt,topic:v.topic||'',due:v.review?.due||0,completed:v.review?.completed||false,
      events:(v.review&&state.outbox?.some(x=>x[0].card===v.review.id)?'Later review saved here · Recall sync pending.\n\n':'')+v.events.map(e=>(displayKinds[e.kind]||e.kind)+' · '+e.text).join('\n\n')})),index:state.index}).catch(e=>status(e.message));
}
function switchTo(index){
  $('referenceEntry').open=false;$('referenceText').value='';$('referenceLocator').value='';
  silence();request=null;selecting=false;hintText='';dictation=null;observation.reset();native('resetInput').catch(()=>{});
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
  const plan=P.planTurn(body);
  const inputs=action==='observe'?{}:{evidenceEvents:S.evidenceTrail(p()).map(e=>e.id),...(body.study.reference?{reference:body.study.reference}:{})};
  const data=await native('request',{body,tag:t,turn:request,observation:action==='observe'});
  if(data.source?.documentId!==source.id||data.source?.page!==source.page||data.source?.contentHash!==crop.hash)
    throw Error('The tutor returned a different source. Your draft is kept.');
  if(data.policy&&!samePolicy(data.policy,plan.receipt))throw Error('The tutor returned a different help level or turn.');
  const result=P.validateReply(plan,data.result);
  return {...result,model:data.model,evidence:{...S.evidence(source,t,crop.revision==null?null:crop,action,
    plan.receipt,data.policy?'validated relay':'validated on device',data.model,'assistance'),...inputs}};
}
function samePolicy(received,expected){
  return ['version','skill','session','problem','revision'].every(k=>received?.[k]===expected[k]);
}
async function dispatch(action, suggestion=null){
  const problem=p(),draft=suggestion?.question||problem.draft.trim();
  if(action==='ask'&&/^(?:please\s+)?(?:try another|give me another(?: problem)?)[.!]?$/i.test(draft))action='another';
  if(action==='another'&&problem.series!==null){
    const n=Math.max(...state.problems.map(q=>q.series??-1))+1,t=ticket();
    const plan=P.planTurn({action,context:{text:JSON.stringify({session:t.session,problemId:t.problem,revision:t.revision})}});
    S.practice(state,S.algebra(n),t,{origin:'Algebra practice',evidence:S.evidence(source,t,null,action,plan.receipt,'Algebra practice',null,'fresh problem')});
    switchTo(state.index);return;
  }
  if(action==='another'&&request){request=null;await native('cancelRequest');}
  if(request)return;
  if(action==='check'&&problem.reviewOf&&!problem.confidence){status('Choose your confidence under Study actions.');return;}
  if(action==='check'&&!draft){status('Write or dictate your step and why it works.');return;}
  if(action==='ask'&&!draft&&!problem.attachment&&!problem.reference){status('Type a question or circle part of your work.');return;}
  if(dictation){dictation=null;await native('finishDictation');}
  metrics=await native('metrics');
  if(problem!==p()||request)return;
  if(suggestion && (hintText!==suggestion||metrics.revision!==suggestion.revision)){
    hintText='';render();status('Your work changed. Ask about the current step.');return;
  }
  const attachment=problem.attachment,reference=problem.reference;
  let turnCrop=attachment;
  if(!suggestion&&problem.attachment&&problem.attachment.revision!==metrics.revision&&action!=='another'){
    const prior=problem.attachment,live=await native('captureForTurn',{rect:prior.rect});
    if(p()!==problem||problem.attachment!==prior||request)return;
    if(!live?.image){status('Finish your stroke and circle the current step again.');return;}
    turnCrop=live;metrics.revision=live.revision;
  }
  const t=ticket(), crop=turnCrop, token=crypto.randomUUID(), wasAssisted=exposed(), reason=(problem.reason||'').trim();
  const isUnaidedReview=problem.reviewOf&&!wasAssisted&&problem.selfReportedUnaided;
  if(problem.prompt==='Current homework problem'&&!crop&&!draft&&!reference){status('Circle your work or set the homework problem in Learn.');return;}
  const evidenceKey=JSON.stringify([draft,reason,crop?.hash||'',reference||null,wasAssisted,!!isUnaidedReview]);
  let submission=problem.pendingCheck;
  silence();
  const plan=P.planTurn({action,context:{text:JSON.stringify({session:t.session,problemId:t.problem,revision:t.revision})}});
  const localEvidence=(origin,assistance)=>S.evidence(source,t,crop,action,plan.receipt,origin,null,assistance);
  const turn={token,epoch:speechEpoch,prefix:'',firstID:null,action,plan,crop:attachment,reference};
  if($('speakReplies').checked && !dictation && active)spokenTurn=turn;
  if(crop && !suggestion)lastSentSelection={problem,attachment,crop};
  request=token;render();status('Working…');
  try{
    if(observation.pending){observation.reset();await native('cancelRequest');}
    if(action==='check'&&submission?.key!==evidenceKey){
      submission={id:crypto.randomUUID(),key:evidenceKey};
      problem.pendingCheck=submission;
      put(problem.reviewOf?'reviewAttempt':wasAssisted?'correction':'attempt',draft,{
        evidence:localEvidence('Learner',wasAssisted?'assisted':problem.reviewOf&&!isUnaidedReview?'unspecified':'unaided'),
        operation:submission.id,assistance:wasAssisted?'assisted':problem.reviewOf&&!isUnaidedReview?'unspecified':'unaided',
        origin:isUnaidedReview?'Self-reported unaided':wasAssisted?'After assistance':'Learner',work:crop},t);
      if(reason)put('explanation',reason,{operation:submission.id,origin:'Learner',evidence:localEvidence('Learner',wasAssisted?'assisted':'self-reported')},t);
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
    if(suggestion){result={body:suggestion.body,evidence:suggestion.evidence};hintText='';origin='Tutor observation';}
    else if(action==='steps'&&problem.solution){result={body:problem.solution};origin=problem.series===null?'Saved worked solution':'Algebra practice';}
    else if(action==='hint'&&hintText&&hintText.revision===metrics.revision){result={body:hintText.body,evidence:hintText.evidence};hintText='';}
    else if(!source&&problem.series!==null&&['ask','hint'].includes(action)&&
      (action==='hint'||/^(?:i(?: am|.m)? (?:stuck|blocked)|help(?: me)?|where (?:do i|to) start)[.!?]?$/i.test(draft))){
      result={body:'Which operation would undo the added constant, and what would you do to the other side?'};origin='Algebra practice';
    }else {
      result=await provider(action,t,crop||await blankCrop(),action==='check'?(draft+'\nLearner explanation: '+reason).slice(0,1750):draft||'Help with this step.');
      origin=result.model||origin;
    }
    if(request!==token||!S.matches(state,t))return;
    if(problem.attachment!==attachment||problem.reference!==reference){status('The selection changed. Ask again about the current work.');return;}
    result={...result,...P.validateReply(plan,{...result,title:result.title||'Tutor'})};
    const evidence={operation:token,origin,assistance:'assisted',evidence:result.evidence||localEvidence(origin,'assistance')};
    if(action==='check')evidence.judgment=result.title;
    if(action==='another'){
      const q=result.questions?.[0];if(!q?.prompt?.trim()||!q?.answer?.trim()||q.prompt.trim()===problem.prompt.trim())throw Error('A different complete practice problem was not returned. Try again.');
      S.practice(state,S.problem(q.prompt,q.answer),t,evidence);switchTo(state.index);return;
    }
    if(!result.body?.trim())throw Error('The tutor returned no explanation. Retry your question.');
    const beforeHelp=wasAssisted;
    if(action==='check'){
      put('judgment',result.body,{...evidence,submission:submission.id},t);
      delete problem.pendingCheck;
      if(problem.reviewOf){
        const original=state.problems.find(v=>v.id===problem.reviewOf);
        if(original?.review){
          if(isUnaidedReview&&result.title==='Step supported')original.review.completed=true;
          else if(original.review.due<=Date.now()){
            problem.reviewDue??=original.review.due;
            original.review.due=Date.now()+86400000;
          }
        }
      }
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
        put('reviewQueued','Check this idea again tomorrow.',evidence,t);
      }
    }else{
      if(action==='ask')put('question',draft||'About the attached work',{operation:token,work:suggestion?null:crop,evidence:localEvidence('Learner','asked')},t);
      // Preserve explicitly submitted pre-help ink even when help was requested before a check.
      if(!suggestion&&!beforeHelp&&crop&&!problem.events.some(e=>e.kind==='attempt'))put('attempt','Attached before assistance.',{operation:token,work:crop,assistance:'unaided',evidence:localEvidence('Learner','unaided')},t);
      put(action==='steps'?'solution':action==='hint'?'hint':'reply',result.body,evidence,t);
    }
    if(!suggestion&&['ask','check'].includes(action)&&p().draft.trim()===draft)p().draft='';
    if(action==='check'&&problem.reason===reason)problem.reason='';
    if(spokenTurn===turn && speechEpoch===turn.epoch && active && !dictation && $('speakReplies').checked){
      const remainder=turn.prefix && result.body.startsWith(turn.prefix)?result.body.slice(turn.prefix.length):result.body;
      if(remainder.trim())readAloud(remainder,true,turn.firstID);
    }
    await save();if(request===token)status('');
  }catch(e){if(request===token){if(spokenTurn===turn)silence();status(e.message+' Your question and attachment are kept.');}}
  finally{if(spokenTurn===turn)spokenTurn=null;if(request===token){request=null;render();void flushReviews();}}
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
  queue([parent.review.card,attempt,record]);delete problem.awaitingRating;
  const rated=problem.events.find(e=>e.operation===attempt.id&&e.kind==='reviewAttempt');
  put('rating',['','Again','Hard','Good'][grade],{origin:'Learner',submission:attempt.id,assistance:rated?.assistance,
    ...(rated?.evidence?{evidence:{...rated.evidence,action:'rate recall',origin:'Learner'}}:{})});
  await save();render();void flushReviews();
};
async function tick(){
  void flushReviews();
  if(!state||!source||!active||request||state.paused||!p().attachment)return;
  metrics=await native('metrics');
  if(hintText && hintText.revision!==metrics.revision){hintText='';render();}
  await observation.sample({s:state,rev:metrics.revision,active:metrics.active,online:metrics.online,
    region:p().attachment.rect,busy:!!request||metrics.writing,lastEdit:metrics.lastEdit,
    capture:rect=>native('capture',{rect}),send:(crop,t)=>provider('observe',t,crop,'',{changes:metrics.changes}),
    valid:t=>active&&metrics.active&&S.matches(state,t)&&!request&&metrics.revision===t.revision,
    signal:(hint,question,evidence)=>{hintText={body:hint,question,evidence,revision:metrics.revision};render();}});
}
window.studyEvent=async function(kind,v){
  if(kind==='visualHelp'){
    if(v.session!==state.session || v.problem!==p().id || v.id!=='closest-point.v1')return;
    const names={animation:'Closest-point demonstration',simulation:'Closest-point distance simulation'};
    if(!Object.hasOwn(names,v.mode))return;
    const added=put('visualHelp',names[v.mode],{origin:'Offline visual lesson',assistance:'assisted',operation:v.id+'/'+v.mode});
    if(added){render();await save();}
    return;
  }
  if(kind==='visualPresentation'){visualOpen=!!v;if(state)composerLabels(p());return;}
  if(kind==='tools'){toolbar=v;if(state)render();return;}
  if(!state)return;
  if(kind==='flush'){await save();return true;}
  if(kind==='tick'){await tick();return;}
  if(kind==='permissionSheet'){active=false;observation.reset();return;}
  if(kind==='active'){active=v;if(!v){observation.reset();dictation=null;render();}return;}
  if(kind==='revision'){metrics.revision=v;if(hintText && hintText.revision!==v){hintText='';render();}return;}
  if(kind==='learnerSpeaking'){
    if(playing===v || spokenTurn?.firstID===v){silence();status('Speech stopped. Tap Dictate to ask your question.');}
    return;
  }
  if(kind==='speechError'){if(playing===v.id)status(v.message);return;}
  if(kind==='speechEnded'){if(playing===v){playing=null;speechControls();}return;}
  if(kind==='voiceStopped'){speechEpoch++;spokenTurn=null;playing=null;dictation=null;render();return;}
  if(kind==='select'){if(v!==state.index)switchTo(v);return;}
  if(kind==='review'){
    const original=state.problems[v];if(!original?.review||original.review.completed||Date.now()<original.review.due)return;
    const existing=state.problems.findIndex(q=>q.reviewOf===original.id&&(q.reviewDue==null||q.reviewDue===original.review.due));
    if(existing>=0){switchTo(existing);return;}
    const q=S.reviewProblem(state,original);S.add(state,q);switchTo(state.index);
    status(q.reviewCue==='changed example'?'Try the new example from memory.':'Retry this same problem from memory.');return;
  }
  if(kind==='topic'){p().topic=String(v).trim().slice(0,150);await save();render();return;}
  if(kind==='geometrySample'){
    const existing=state.problems.findIndex(problem=>problem.sampleID==='closest-point.v1');
    if(existing>=0){if(existing!==state.index)switchTo(existing);return;}
    S.add(state,S.geometrySample());switchTo(state.index);return;
  }
  if(kind==='problem'){const prompt=String(v).trim().slice(0,1500);if(prompt){S.add(state,S.problem(prompt));switchTo(state.index);}return;}
  if(kind==='hint'){if(hintText)await dispatch('hint');return;}
  if(kind==='dictation'){
    if(!dictation || v.id!==dictation.id || p().id!==dictation.problem)return;
    const send=v.done && dictation.quick && !!v.text.trim();
    p().draft=(dictation.prefix+' '+v.text).trim().slice(0,1800);
    if(v.done)dictation=null;
    render();save();
    if(send)await dispatch('ask');
    return;
  }
  if(kind==='partial' && request && v.turn===request && v.problem===p().id){
    if(!v.confirmed||!spokenTurn||!samePolicy(v.policy,spokenTurn.plan.receipt)||p().attachment!==spokenTurn.crop||p().reference!==spokenTurn.reference)return;
    if(spokenTurn.action==='ask' && spokenTurn.token===request && !spokenTurn.prefix && !dictation && active){
      try{P.validateReply(spokenTurn.plan,{title:'Tutor',body:v.text});}catch{return;}
      status(v.text);
      const first=firstSentence(v.text);
      if(first){spokenTurn.prefix=first;spokenTurn.firstID=readAloud(first,true);}
    }
    return;
  }
  if(kind==='error'){status(v);dictation=null;render();}
};
$('reason').oninput=()=>{p().reason=$('reason').value;save();};
$('confidence').onchange=()=>{p().confidence=$('confidence').value;save();};
$('aid').onchange=()=>{p().selfReportedUnaided=$('aid').checked;save();};
$('draft').oninput=()=>{p().draft=$('draft').value;composerLabels(p());save();};
for(const action of ['ask','steps','another','check','hint','explain','formula'])$(action).onclick=()=>dispatch(action).catch(e=>status(e.message));
function attachReference(problem,selection){
  if(p()!==problem)return;
  const text=String(selection?.text||'').trim().slice(0,500);
  if(!text){status('Select words in the reference, or enter an excerpt.');return;}
  problem.reference={text,locator:String(selection.locator||'Selected reference').trim().slice(0,120)};
  $('referenceEntry').open=false;$('referenceText').value='';$('referenceLocator').value='';
  render();save();status('Reference excerpt attached to this problem.');
}
$('attachReference').onclick=async()=>{
  const problem=p();try{attachReference(problem,await native('readReferenceSelection'));}
  catch{if(p()===problem)status('Select text in the reference, or enter an excerpt.');}
};
$('saveReference').onclick=()=>attachReference(p(),{text:$('referenceText').value,locator:$('referenceLocator').value});
$('removeReference').onclick=()=>{delete p().reference;render();save();};
$('solution').onclick=()=>dispatch('steps').catch(e=>status(e.message));
$('demo').onclick=()=>native('openDemo',{id:'closest-point.v1'}).catch(e=>status(e.message));
$('set').onclick=()=>{if(p().draft.trim())studyEvent('problem',p().draft);else status('Type the homework problem first.');};
$('attach').onclick=async()=>{
  if(selecting){await native('cancelCircle');return;}
  const problem=p();selecting=true;render();status('Circle a small area on the notebook.');
  try{const crop=await native('circle');if(problem!==p())return;if(!crop){status('No ink attached. Circle a written step.');return;}
    problem.attachment=crop;hintText='';observation.reset();observation.digest=crop.hash;await save();status('Work attached.');}
  catch(e){status(e.message);}finally{selecting=false;render();}
};
$('clear').onclick=()=>{p().attachment=null;observation.reset();hintText='';render();save();};
$('listen').onclick=()=>{
  if(playing||spokenTurn?.prefix){silence();return;}
  silence();const reply=p().events.filter(speakable).at(-1);if(reply)readAloud(reply.text,false);
};
$('suggestion').onclick=()=>{if(hintText?.question)dispatch('ask',hintText).catch(e=>status(e.message));};
function saveSpeechOptions(){
  silence();
  native('speechOptions',{enabled:$('speakReplies').checked,choice:$('speechVoice').value}).catch(e=>status(e.message));
}
$('speakReplies').onchange=saveSpeechOptions;
$('speechVoice').onchange=saveSpeechOptions;
$('interruptible').onchange=async()=>{
  const control=$('interruptible');silence();control.disabled=true;
  try{await native('interruptible',{enabled:control.checked});}
  catch(e){control.checked=false;status(e.message);}
  finally{control.disabled=false;}
};
async function dictate(quick){
  if(dictation){
    const submit=quick && dictation.quick && !!p().draft.trim();
    dictation=null;await native('finishDictation');render();
    if(submit)await dispatch('ask');
    return;
  }
  silence();
  if(quick && request){request=null;await native('cancelRequest');}
  const id=crypto.randomUUID(),problem=p();
  dictation={id,problem:problem.id,prefix:problem.draft,quick};render();
  try{await native('voice',{id});}
  catch(e){if(dictation?.id===id){dictation=null;status(e.message+' You can type here.');render();}}
}
$('quickVoice').onclick=()=>dictate(true).catch(e=>status(e.message));
$('voice').onclick=()=>dictate(false).catch(e=>status(e.message));
$('observe').onclick=()=>{state.paused=!state.paused;observation.reset();if(state.paused){hintText='';native('cancelObservation');}render();save();};
(async()=>{const config=await native('load');toolbar=config.tools||toolbar;if(config.speech){
    $('interruptible').checked=!!config.speech.interruptible;
    $('speakReplies').checked=config.speech.enabled;
    $('speechVoice').replaceChildren(...config.speech.choices.map(c=>new Option(c.label,c.id)));
    $('speechVoice').value=config.speech.choice;
  }
  source=config.source;
  sourceMessage=config.sourceMessage||sourceMessage;
  $('connectionNote').hidden=!!source;
  if(!source)$('connectionNote').textContent='Offline study. '+sourceMessage;
  state=config.state||S.create(config.key,config.sample);
  if(state.version!==1||state.key!==config.key)throw Error('Saved session could not be opened.');
  state.paused=true;
  metrics=await native('metrics');render();
  if(config.initialReviewProblemID){const index=state.problems.findIndex(q=>q.id===config.initialReviewProblemID);if(index>=0)await studyEvent('review',index);}
  await save();
})().catch(e=>status(e.message));
