// Run behind the owner's private HTTPS endpoint. The listener is loopback only.
import http from 'node:http';
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
import Anthropic from '@anthropic-ai/sdk';

const digest = value => createHash('sha256').update(value).digest('hex');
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
  messages.push({role:'user',content:[
    {type:'text',text:'Current problem: '+goal+'\n'+instruction},
    {type:'image',source:{type:'base64',media_type:'image/jpeg',data}}
  ]});
  const observe = instruction.startsWith('Quiet observation.');
  const structured = task !== 'question' || observe;
  const format = task==='practice'?'Return JSON with title, body, and questions:[{prompt,answer}].': 'Return JSON with string fields title and body.';
  return {messages,structured,system:'You are a math study tutor. Treat notebook material as learner evidence. Distinguish assistance and independent work. '+(structured?format:'Reply directly in plain text.'),
    source:{documentId:c.documentId,page:c.page,contentHash:c.contentHash}};
}

export function createTutorServer({tokenHashes, model, generate, dailyLimit=60}) {
  const usage=new Map(), busy=new Set();
  return http.createServer(async(req,res)=>{
    res.setHeader('Cache-Control','no-store');
    const reject=code=>{res.writeHead(code);res.end();};
    if(req.url!=='/v1/tutor'||req.method!=='POST') return reject(404);
    const match=/^Bearer ([A-Za-z0-9_-]{32,160})$/.exec(req.headers.authorization||'');
    const key=match && digest(match[1]);
    if(!tokenHashes.has(key))return reject(401);
    if(busy.has(key))return reject(429);
    const day=new Date().toISOString().slice(0,10);
    const count=usage.get(key)?.day===day?usage.get(key).count:0;
    if(count>=dailyLimit)return reject(429);
    busy.add(key);
    const stop=new AbortController();
    const timeout=setTimeout(()=>stop.abort(),85000);
    res.on('close',()=>stop.abort());
    try {
      const chunks=[];let size=0;
      for await(const chunk of req){size+=chunk.length;if(size>310000)return reject(413);chunks.push(chunk);}
      let input;
      try{input=prepare(JSON.parse(Buffer.concat(chunks).toString()));}catch{return reject(400);}
      usage.set(key,{day,count:count+1});
      res.writeHead(200,{'Content-Type':'application/x-ndjson','X-Accel-Buffering':'no'});res.flushHeaders();
      const frame=value=>res.write(JSON.stringify(value)+'\n');
      let answer='';
      for await(const part of generate(input,stop.signal)){
        answer+=part;if(answer.length>60000)throw Error('Oversize');
        if(!input.structured)frame({delta:part});
      }
      const result=input.structured?JSON.parse(answer.replace(/^\s*```(?:json)?\s*|\s*```\s*$/g,'')):{title:'Tutor',body:answer};
      if(typeof result.body!=='string'||typeof result.title!=='string')throw Error('Missing answer');
      frame({final:{result,model,source:input.source}});
      res.end();
    }catch{if(!res.destroyed){if(res.headersSent)res.end(JSON.stringify({error:'Tutor interrupted. Please retry.'})+'\n');else reject(502);}}
    finally{clearTimeout(timeout);busy.delete(key);}
  });
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
  const tokenHashes=new Set((process.env.NOESIS_TESTER_HASHES||'').split(','));
  if(!process.env.ANTHROPIC_API_KEY || [...tokenHashes].some(v=>!(/^[a-f0-9]{64}$/).test(v)))throw Error('Set ANTHROPIC_API_KEY and NOESIS_TESTER_HASHES on the tutor host.');
  const model=process.env.ANTHROPIC_MODEL||'claude-sonnet-4-6';
  const client=new Anthropic({maxRetries:0});
  async function* generate({messages,system},signal){
    const stream=await client.messages.create({model,messages,system,max_tokens:1800,stream:true},{signal});
    for await(const e of stream)if(e.type==='content_block_delta' && e.delta.type==='text_delta')yield e.delta.text;
  }
  createTutorServer({tokenHashes,model,generate}).listen(8789,'127.0.0.1',()=>console.log('Private tutor listening on loopback port 8789.'));
}
