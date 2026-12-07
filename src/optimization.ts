// Shared media output budgets. No original fallback after failed optimization.
export const MEDIA_LIMITS={avatar:92160,photo:184320,audio:192000,video:1572864} as const;
export async function encodePhoto(canvas:HTMLCanvasElement,budget:number){for(let q=.73;q>=.35;q-=.07){const b=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/jpeg',q));if(b?.type==='image/jpeg'&&b.size<=budget)return b}return null}
export async function optimizeMotion(source:Blob,kind:'audio'|'video'):Promise<Blob>{
 if(typeof MediaRecorder==='undefined'||typeof AudioContext==='undefined')throw Error('Este navegador não consegue comprimir esta mídia.');
 if(source.size>40*1024*1024)throw Error('Escolha um arquivo de até 40 MB para comprimir.');
 const url=URL.createObjectURL(source);const element=document.createElement(kind);element.preload='metadata';if(element instanceof HTMLVideoElement)element.playsInline=true;let ctx:AudioContext|null=null;let tracks:MediaStreamTrack[]=[];let timer:ReturnType<typeof setTimeout>|undefined;let frame=0;let recorder:MediaRecorder|null=null;
 try{
 await new Promise<void>((resolve,reject)=>{timer=setTimeout(()=>reject(Error('Não foi possível abrir a mídia.')),8000);element.onloadedmetadata=()=>resolve();element.onerror=()=>reject(Error('Mídia inválida.'));element.src=url});clearTimeout(timer);
 const duration=element.duration,limit=kind==='video'?20:60;
 if(!Number.isFinite(duration)||duration<=0||duration>limit)throw Error('Duração permitida: até '+limit+' segundos.');
 const candidates=kind==='video'?['video/webm;codecs=vp8,opus','video/webm','video/mp4']:['audio/webm;codecs=opus','audio/mp4','audio/ogg;codecs=opus'];
 const mime=candidates.find(x=>MediaRecorder.isTypeSupported(x));if(!mime)throw Error('Codificador de mídia indisponível neste navegador.');
 ctx=new AudioContext();await ctx.resume();const destination=ctx.createMediaStreamDestination();destination.channelCount=1;const audio=ctx.createMediaElementSource(element);audio.connect(destination);
 const stream=new MediaStream(destination.stream.getAudioTracks());tracks.push(...destination.stream.getTracks());
 if(kind==='video'){
 const video=element as HTMLVideoElement;if(!video.videoWidth||!video.videoHeight)throw Error('Vídeo inválido.');
 const canvas=document.createElement('canvas');if(typeof canvas.captureStream!=='function')throw Error('Compressão de vídeo indisponível.');
 const scale=Math.min(1,480/Math.max(video.videoWidth,video.videoHeight));canvas.width=Math.max(2,Math.floor(video.videoWidth*scale/2)*2);canvas.height=Math.max(2,Math.floor(video.videoHeight*scale/2)*2);const c=canvas.getContext('2d');if(!c)throw Error('Compressão de vídeo indisponível.');
 function draw(){c!.drawImage(video,0,0,canvas.width,canvas.height);frame=requestAnimationFrame(draw)}
 const vstream=canvas.captureStream(15);for(const t of vstream.getVideoTracks()){tracks.push(t);stream.addTrack(t)};draw();
 }
 recorder=new MediaRecorder(stream,{mimeType:mime,audioBitsPerSecond:24000,...(kind==='video'?{videoBitsPerSecond:380000}:{})});
 const output=await new Promise<Blob>((resolve,reject)=>{const chunks:Blob[]=[];const rec=recorder!;rec.ondataavailable=e=>{if(e.data.size)chunks.push(e.data)};rec.onerror=()=>reject(Error('Falha na compressão.'));rec.onstop=()=>resolve(new Blob(chunks,{type:rec.mimeType.split(';')[0]}));element.onended=()=>{if(rec.state!=='inactive')rec.stop()};element.onerror=()=>reject(Error('Falha na reprodução.'));timer=setTimeout(()=>reject(Error('Compressão interrompida.')),Math.ceil((duration+12)*1000));rec.start(250);void element.play().catch(reject)});
 if(!output.size||output.size>MEDIA_LIMITS[kind])throw Error('Não foi possível obter uma mídia pequena o suficiente. Escolha um arquivo mais curto.');return output;
 }finally{clearTimeout(timer);cancelAnimationFrame(frame);element.pause();if(recorder&&recorder.state!=='inactive'){try{recorder.stop()}catch{}}tracks.forEach(t=>t.stop());if(ctx)void ctx.close().catch(()=>{});element.removeAttribute('src');element.load();URL.revokeObjectURL(url)}
}
