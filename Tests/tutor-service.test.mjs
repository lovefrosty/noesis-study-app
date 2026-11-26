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
  assert.equal(frames[0].delta,'Divide ');
  assert.equal(frames.at(-1).final.result.body,'Divide both sides.');
  assert.deepEqual(frames.at(-1).final.source,{documentId:body.context.documentId,page:1,contentHash:hash(data)});
  assert.equal((await post(body,token)).status,429);assert.equal(calls,1);
});
