export function openAI(key,model,send=fetch){
  async function request(route,body,signal){
    const r=await send('https://api.openai.com/v1/'+route,{method:'POST',redirect:'error',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(body),signal});
    if(!r.ok)throw Error('Provider HTTP '+r.status);
    return r;
  }
  return {
    async *generate({messages,system},signal){
      const input=messages.map(({role,content})=>({role,content:typeof content==='string'?content:content.map(block=>block.type==='text'?{type:'input_text',text:block.text}:{type:'input_image',image_url:'data:image/jpeg;base64,'+block.source.data,detail:'low'})}));
      const r=await request('responses',{model,input,instructions:system,store:false,stream:true,max_output_tokens:1800},signal);
      let pending='';
      for await(const part of r.body.pipeThrough(new TextDecoderStream())){
        pending+=part;
        if(pending.length>2000000)throw Error('Oversized provider frame');
        const lines=pending.split('\n');pending=lines.pop();
        for(const line of lines){
          if(!line.startsWith('data:'))continue;
          const data=line.slice(5).trim();if(data==='[DONE]')break;
          const e=JSON.parse(data);
          if(e.type==='response.output_text.delta')yield e.delta;
          if(e.type==='response.completed')return;
          if(['error','response.failed','response.incomplete'].includes(e.type))throw Error('Provider interrupted');
        }
      }
      throw Error('Incomplete provider stream');
    },
    async speech({text,voice},signal){
      const r=await request('audio/speech',{model:'gpt-4o-mini-tts',input:text,voice,response_format:'mp3'},signal);
      if(!r.headers.get('content-type')?.startsWith('audio/'))throw Error('Invalid provider audio');
      const chunks=[]; let size=0;
      for await (const part of r.body) {
        size+=part.byteLength;
        if(size>4194304)throw Error('Oversized audio');
        chunks.push(part);
      }
      const bytes=Buffer.concat(chunks);
      if(!bytes.length||bytes.length>4194304)throw Error('Invalid audio size');
      return bytes;
    }
  };
}
