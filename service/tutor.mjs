// Run behind the owner's private HTTPS endpoint. The listener is loopback only.
import http from 'node:http';
import {pathToFileURL} from 'node:url';
import {PilotLedger, digest, fundedSettings} from './ledger.mjs';
import {openAI} from './openai.mjs';
import {planTurn, validateReply} from './policy.mjs';

function limited(value, limit) {
  if (typeof value !== 'string' || value.length > limit) throw Error('Invalid field');
  return value;
}
function prepare(body) {
  const {context:c, study, history, question, task} = body;
  if (!['question','feedback','practice'].includes(task) || c.pageImage !== '' ||
      !Array.isArray(history) || history.length > 8 || !/^[0-9a-f]{64}$/.test(c.documentId) ||
      !Number.isSafeInteger(c.page) || c.page < 1) throw Error('Invalid page context');
  const image = limited(c.image,270000);
  if (!/^data:image\/jpeg;base64,[A-Za-z0-9+/]+=*$/.test(image)) throw Error('Invalid crop');
  const data = image.slice(image.indexOf(',')+1);
  const bytes = Buffer.from(data,'base64');
  if (bytes.length>200000 || digest(bytes)!==c.contentHash) throw Error('Invalid attachment');
  const messages = history.map(h=>{
    if (!['user','assistant'].includes(h.role)) throw Error('Invalid turn');
    return {role:h.role,content:limited(h.content,1900)};
  });
  const goal = limited(study.goal,1500), instruction = limited(question,2000);
  const plan = planTurn(body);
  const notes=[];
  if (plan.skill!=='observe') {
    if (study.reference!=null) {
      const text=limited(study.reference.text,500), locator=limited(study.reference.locator,120);
      notes.push('Learner-selected reference evidence: '+JSON.stringify({locator,text}));
    }
    if (study.evidence!=null) {
      if (!Array.isArray(study.evidence) || study.evidence.length>3) throw Error('Invalid learning history');
      notes.push('Selected problem history: '+JSON.stringify(study.evidence.map(item=>limited(item,200))));
    }
  }
  messages.push({role:'user',content:[
    {type:'text',text:['Current problem: '+goal,instruction,...notes].join('\n')},
    {type:'image',source:{type:'base64',media_type:'image/jpeg',data}}
  ]});
  return {messages, plan, system:plan.system, structured:plan.structured,
    source:{documentId:c.documentId, page:c.page, contentHash:c.contentHash}};
}

async function readBody(req, limit) {
  const chunks=[];
  let size=0;
  for await (const chunk of req) {
    size+=chunk.length;
    if (size>limit) throw Object.assign(Error('Body too large'), {status:413});
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString());
}
function voiceInput(body) {
  const text=limited(body.text,4096).trim();
  if (!text || !['coral','onyx'].includes(body.voice)) throw Error('Invalid speech request');
  return {text, voice:body.voice};
}

export function createTutorServer({tokenHashes=new Set(), model, generate, speech, ledger, limits, dailyLimit=60}) {
  // In-process fixtures can supply a generator and an ephemeral ledger. The CLI requires explicit funding.
  const db=ledger ?? new PilotLedger(':memory:');
  const budget=limits ?? {dailyLimit,testerCents:dailyLimit,pilotCents:Number.MAX_SAFE_INTEGER,cost:{speech:1,tutor:1}};
  const busy=new Set();
  const server=http.createServer(async(req,res)=>{
    res.setHeader('Cache-Control','no-store');
    const reject=code=>{res.writeHead(code);res.end();};
    if (req.method!=='POST' || !['/v1/tutor','/v1/pair','/v1/speech'].includes(req.url)) return reject(404);
    const match=/^Bearer ([A-Za-z0-9_-]{32,160})$/.exec(req.headers.authorization||'');
    const key=match && digest(match[1]);
    const route=req.url.slice(4);
    const stop=new AbortController();
    const timeout=setTimeout(()=>{stop.abort();if(!res.writableEnded)res.destroy();},85000);
    res.on('close',()=>stop.abort());
    let locked=false;
    try {
      if (!key || !db.authorized(key,tokenHashes)) return reject(401);
      if (route==='pair') {
        res.setHeader('Content-Type','application/json');
        return res.end(JSON.stringify({paired:true,speech:typeof speech==='function'}));
      }
      if (route==='speech' && !speech) return reject(404);
      if (busy.has(key)) return reject(429);
      busy.add(key);locked=true;
      let input;
      try {
        const body=await readBody(req,route==='speech'?26000:310000);
        input=route==='speech'?voiceInput(body):prepare(body);
      } catch (error) {return reject(error.status??400);}
      if (stop.signal.aborted) return;
      db.reserve(key,route,budget,tokenHashes);
      if (route==='speech') {
        const audio=await speech(input,stop.signal);
        if (!audio?.byteLength || audio.byteLength>4194304) throw Error('Invalid audio');
        res.writeHead(200,{'Content-Type':'audio/mpeg','Content-Length':audio.byteLength});
        return res.end(audio);
      }
      res.writeHead(200,{'Content-Type':'application/x-ndjson','X-Accel-Buffering':'no'});
      res.flushHeaders();
      let answer='';
      for await (const part of generate(input,stop.signal)) {
        if (typeof part!=='string' || answer.length+part.length>60000) throw Error('Invalid response');
        answer+=part;
      }
      const result=validateReply(input.plan,answer);
      const evidence={source:input.source,policy:input.plan.receipt};
      const frame=value=>res.write(JSON.stringify(value)+'\n');
      if (!input.structured) frame({delta:result.body,...evidence});
      frame({final:{result,model,...evidence}});
      res.end();
    } catch (error) {
      if (!res.destroyed) {
        if (res.headersSent) res.end(JSON.stringify({error:'Tutor interrupted. Please retry.'})+'\n');
        else reject([401,429].includes(error.status)?error.status:502);
      }
    } finally {clearTimeout(timeout);if(locked)busy.delete(key);}
  });
  server.requestTimeout=90000;
  if (!ledger) server.once('close',()=>db.close());
  return server;
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  process.umask(0o077);
  const env=process.env, limits=fundedSettings(env);
  const tokenHashes=new Set((env.NOESIS_TESTER_HASHES||'').split(',').filter(Boolean));
  if ([...tokenHashes].some(hash=>!/^[a-f0-9]{64}$/.test(hash))) throw Error('Invalid legacy tester hash.');
  let model, provider;
  if (env.OPENAI_API_KEY) {
    model=env.NOESIS_AGENT_MODEL;
    if (!model) throw Error('Set NOESIS_AGENT_MODEL to the image-capable Responses model used for your reservation calculation.');
    provider=openAI(env.OPENAI_API_KEY,model);
    if (env.NOESIS_REMOTE_SPEECH==='off') delete provider.speech;
  } else if (env.ANTHROPIC_API_KEY) {
    model=env.ANTHROPIC_MODEL||'claude-sonnet-4-6';
    const {default:Anthropic}=await import('@anthropic-ai/sdk');
    const client=new Anthropic({maxRetries:0});
    provider={async *generate({messages,system},signal) {
      const events=await client.messages.create({model,messages,system,max_tokens:1800,stream:true},{signal});
      for await (const e of events) if(e.type==='content_block_delta' && e.delta.type==='text_delta') yield e.delta.text;
    }};
  } else throw Error('Configure the funded provider credential on the relay host.');
  const ledger=new PilotLedger(limits.file);
  const port=Number(env.NOESIS_PORT||8789);
  if (!Number.isInteger(port)||port<1||port>65535) throw Error('Invalid NOESIS_PORT.');
  createTutorServer({tokenHashes,model,...provider,ledger,limits}).listen(port,'127.0.0.1',()=>console.log('Private tutor listening on loopback.'));
}
