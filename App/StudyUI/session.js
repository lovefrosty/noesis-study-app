// One page-scoped learner record. Only deliberate attachments enter this record.
(function (root) {
  const freshID = () => crypto.randomUUID();
  const problem = (prompt, solution = '', series = null) => ({
    id: freshID(), prompt, solution, series, draft: '', reason:'', attachment: null, events: [], review: null
  });
  function algebra(n = 0) {
    const a = 2 + n % 6, b = 3 + n % 9, x = 4 + n, total = a * x + b;
    return problem(`Solve ${a}x + ${b} = ${total}.`,
      `Subtract ${b} from both sides.\n${a}x = ${total} − ${b} = ${a*x}.\n\nDivide both sides by ${a}.\nx = ${a*x} ÷ ${a} = ${x}.\n\nCheck by substitution.\n${a}(${x}) + ${b} = ${total}.`, n);
  }
  function geometrySample(){
    const example=problem('Which point on the horizontal axis is closest to P = (3, 4)?',
      'The closest point is (3, 0). Its distance from P is 4. Moving along the axis adds a horizontal displacement.');
    example.topic='Orthogonal projection';
    example.sampleID='closest-point.v1';
    return example;
  }
  function create(key,sample=true){
    let first;
    if(sample==='projection')first=geometrySample();
    else if(sample)first=algebra();
    else first=problem('Current homework problem');
    return {version:1,session:freshID(),key,index:0,problems:[first],paused:true};
  }
  const current = s => s.problems[s.index];
  const stamp = (s, revision) => ({session:s.session, problem:current(s).id, page:s.key, revision});
  const matches = (s,t) => t.session===s.session && t.page===s.key && t.problem===current(s).id;
  function record(s,t,kind,text,extra={}) {
    if (!matches(s,t)) return false;
    const events=current(s).events;
    if (extra.operation && events.some(e=>e.operation===extra.operation && e.kind===kind)) return false;
    events.push({...t,id:freshID(),at:new Date().toISOString(),kind,text,...extra});
    return true;
  }
  const assisted = p => p.events.some(e=>['hint','solution','reply','judgment','visualHelp'].includes(e.kind));
  function add(s,p) { s.problems.push(p); s.index=s.problems.length-1; }
  function review(s,t,correction,now=Date.now()) {
    const p=current(s);
    if (!matches(s,t)||p.review||!p.events.some(e=>e.id===correction && e.kind==='judgment')) return;
    p.review={id:freshID(),due:now+86400000,source:correction,completed:false};
  }
  // A crop is made only for a learner-selected problem region. Timers keep only
  // revision/digest metadata. Pixels from observation never enter saved state.
  class Observation {
    constructor(now=Date.now, interval=120000){this.now=now;this.interval=interval;this.reset();}
    reset(){this.next=this.now()+this.interval;this.revision=null;this.digest=null;this.pending=null;}
    async sample({s,rev,active,online,region,busy,lastEdit,capture,send,valid,signal}){
      const now=this.now();
      if(now<this.next||this.pending||busy||!active||!online||s.paused||!region||rev===this.revision||
        lastEdit==null||now-lastEdit>this.interval*2) return;
      this.next=now+this.interval;
      const token={}, t=stamp(s,rev);this.pending=token;
      const live=()=>this.pending===token&&matches(s,t)&&!s.paused&&valid(t);
      try{
        const crop=await capture(region);
        if(!live())return;
        if(!crop||crop.hash===this.digest){this.revision=rev;return;}
        const result=await send(crop,t);
        if(!live())return;
        this.revision=rev;this.digest=crop.hash;
        if(result.title.trim()==='Hint available' && typeof result.body==='string'){
          const match=/^Possible question: ([^\n]{1,160}\?)\s*\n+([\s\S]+)$/i.exec(result.body.trim());
          signal(match?match[2].trim():result.body,match?match[1]:'',...(result.evidence?[result.evidence]:[]));
        }
      }finally{if(this.pending===token)this.pending=null;}
    }
  }
  function practice(s,next,t,extra={}){
    const original=current(s);next.practiceOf=original.id;
    record(s,t,'practice','Started a fresh problem on the same idea.',{nextProblem:next.id,...extra});
    add(s,next);
  }
  const instructions={
    ask:'Answer the question about the current problem. Lead with one short, speakable sentence about the visible step. If the misconception is unclear, ask one short probing question.',
    formula:'Show the governing formula and explain how it works for my current step.',
    explain:'Explain the mechanism of the current step in the course notation. Withhold the final solution.',
    hint:'Give one small hint for the current step. Hold back the solution.',
    steps:'Show the full worked solution to the current problem in the body. Include every necessary operation and the final answer.',
    another:'Give one different problem on the same mathematical skill. Put its prompt and full worked solution in separate question fields.',
    check:'Assess only the submitted step and explanation. If prior help, a corrected mathematical step and a sound explanation are evidenced, title the response "Supported correction". Otherwise name what is missing or ask one short question. Do not claim mastery.',
    observe:'Quiet observation. Only a specific mathematical difficulty in the cropped work warrants the exact title "Hint available" and one short hint in the body. Otherwise use "Continue". When the ink supports it, start the body with "Possible question: " and one short first-person question ending with a question mark, then a newline and the hint that answers it. Describe the visible operation without revealing the answer. Omit the question line when uncertain. Pauses alone do not warrant a hint.'
  };
  function evidenceTrail(p) {
    const latest=kinds=>p.events.filter(e=>kinds.includes(e.kind)).at(-1);
    return [latest(['attempt','reviewAttempt']),latest(['hint','solution','reply','visualHelp']),latest(['correction','explanation','judgment'])].filter(Boolean);
  }
  function payload(s,t,action,source,crop,text,summary={}) {
    if(!matches(s,t)||!Object.hasOwn(instructions,action)) throw Error('The study problem changed.');
    const p=current(s), observing=action==='observe';
    const prior=p.events.filter(e=>['question','reply','hint','solution','attempt','correction','explanation','judgment'].includes(e.kind));
    const history=observing?[]:prior.slice(-8).map(e=>({role:['reply','hint','solution','judgment'].includes(e.kind)?'assistant':'user',content:(e.kind+' · '+e.text).slice(0,1900)}));
    return {action,task:action==='another'?'practice':action==='check'?'feedback':'question',count:1,
      question:(instructions[action]+'\n'+text).slice(0,2000),
      study:{goal:p.prompt.slice(0,1500),...(!observing&&p.reference?{reference:{locator:p.reference.locator.slice(0,120),text:p.reference.text.slice(0,500)}}:{}),
        ...(!observing?{evidence:evidenceTrail(p).map(e=>[e.kind,e.assistance,e.text].filter(Boolean).join(' · ').slice(0,200))}:{})},history,
      session:{interactiveGraphs:false},
      context:{documentId:source.id,sha256:source.sha,page:source.page,title:'Current study problem',
        image:crop.image,contentHash:crop.hash,rect:crop.rect,selection:true,pageImage:'',
        text:JSON.stringify({problem:p.prompt.slice(0,1500),session:t.session,problemId:t.problem,revision:t.revision,cropRevision:crop.revision??null,
          ...(observing?{changes:Math.min(99,Math.max(0,summary.changes||0))}:{})}),notes:'',pageText:''}};
  }
  function evidence(source,t,crop,action,policy,origin,model,assistance) {
    return {action,policy,origin,model:model||null,assistance,session:t.session,problem:t.problem,page:t.page,revision:t.revision,
      documentId:source?.id||null,documentHash:source?.sha||null,documentPage:source?.page||null,
      crop:crop?{hash:crop.hash,revision:crop.revision??null,rect:crop.rect}:null};
  }
  function reviewProblem(state,original) {
    const fresh=Number.isInteger(original.series);
    const next=fresh?algebra(1+Math.max(...state.problems.map(p=>p.series??-1))):problem(original.prompt,original.solution);
    next.reviewOf=original.id;
    next.reviewDue=original.review?.due;
    next.reviewCue=fresh?'changed example':'same problem';
    return next;
  }
  function learningGraph(state) {
    const nodes = [{id:state.session, kind:'session', label:state.key}], edges = [];
    for (const problem of state.problems) {
      nodes.push({id:problem.id, kind:'problem', label:problem.prompt});
      edges.push({from:state.session, to:problem.id, kind:'studied'});
      for (const relation of ['practiceOf','reviewOf']) {
        if (problem[relation]) edges.push({from:problem.id,to:problem[relation],kind:relation,...(relation==='reviewOf'&&problem.reviewCue?{cue:problem.reviewCue}:{})});
      }
      for (const event of problem.events) {
        nodes.push({id:event.id,kind:event.kind,label:event.text,at:event.at,
          origin:event.origin,assistance:event.assistance,judgment:event.judgment,revision:event.revision,session:state.session,problem:problem.id,page:state.key,
          ...(event.evidence?{evidence:event.evidence}:{}),...(event.operation?{operation:event.operation}:{})});
        edges.push({from:problem.id,to:event.id,kind:'hasEvidence'});
        if (event.submission) {
          for (const prior of problem.events.filter(e=>e.operation===event.submission))
            edges.push({from:event.id,to:prior.id,kind:'assesses'});
        }
      }
      if (problem.topic) {
        const id='topic:'+problem.topic.trim().normalize('NFC').toLowerCase();
        if (!nodes.some(n=>n.id===id))nodes.push({id,kind:'topic',label:problem.topic,origin:'Learner'});
        edges.push({from:problem.id,to:id,kind:'studiesTopic'});
      }
      if (problem.review) {
        nodes.push({id:problem.review.id,kind:'scheduledReview',label:'Later review',due:problem.review.due,completed:problem.review.completed});
        edges.push({from:problem.review.source,to:problem.review.id,kind:'scheduled'});
      }
    }
    return {version:1,nodes,edges};
  }
  root.NoesisStudy={learningGraph,algebra,geometrySample,problem,create,current,stamp,matches,record,assisted,add,practice,review,reviewProblem,evidence,evidenceTrail,Observation,payload};
})(globalThis);
