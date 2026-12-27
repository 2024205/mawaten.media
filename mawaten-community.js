(() => {
  const SUPABASE_URL = "https://sfomyyvfxyvzsbmecqob.supabase.co";
  const KEY = "sb_publishable_Un8Xw6RLTCjrUM6hJjXGCg_GDvIwk21";
  const dbx = window.supabase.createClient(SUPABASE_URL, KEY);
  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  let me = null, myProfile = null, currentRoom = null, mediaChannel = null, ytPlayer = null, ytApiReady = false, activeMediaRow = null, mediaHeartbeat = null;
  const style = document.createElement("style");
  style.textContent = `
    .mw-panel{background:#fff;border:1px solid #e4e9f0;border-radius:14px;padding:13px;margin:10px 0}
    .mw-stories{display:flex;gap:10px;overflow:auto;padding:8px 2px}
    .mw-story{min-width:76px;text-align:center;font-size:11px;border:0;background:transparent;color:#27364d}
    .mw-story-ring{width:62px;height:62px;border-radius:50%;padding:3px;margin:auto auto 5px;background:linear-gradient(135deg,#d5ad59,#f08a68,#7657b9)}
    .mw-story-ring img{width:100%;height:100%;border-radius:50%;object-fit:cover;border:3px solid white;background:#eee}
    .mw-player{width:100%;aspect-ratio:16/9;background:#101d36;border-radius:12px;overflow:hidden;position:relative}
    .mw-player iframe{width:100%;height:100%;border:0}
    .mw-controls{display:flex;gap:7px;align-items:center;flex-wrap:wrap;margin-top:9px}
    .mw-controls input{min-width:150px;flex:1;padding:9px;border:1px solid #dce2eb;border-radius:8px}
    .mw-story-form{display:flex;gap:7px;align-items:center;flex-wrap:wrap}
    .mw-story-form input[type=text]{flex:1;min-width:120px;padding:8px;border:1px solid #dce2eb;border-radius:8px}
    .mw-story-view{position:fixed;inset:0;background:#071426ed;z-index:99999;display:grid;place-items:center;padding:16px}
    .mw-story-view .inner{width:min(620px,100%);max-height:90vh;background:#111b2d;color:white;border-radius:15px;padding:12px;text-align:center}
    .mw-story-view img,.mw-story-view video{max-width:100%;max-height:68vh;border-radius:10px}
    .mw-story-view audio{width:100%}
    .mw-audio-note{display:block;width:min(260px,100%);margin:5px 0}
    .mw-mini-tag{font-size:11px;color:#e7d39e;display:block;margin-top:2px}
    .mw-actions{display:flex;gap:6px;flex-wrap:wrap;margin:8px 0}
    .mw-actions button{border:0;border-radius:8px;padding:7px 10px;background:#f3f5f8;font:inherit;font-size:11px}
    .mw-btn{border:0;border-radius:8px;padding:8px 11px;background:#d5ad59;color:#18243a;font-weight:800}
    @media(max-width:600px){.mw-player{aspect-ratio:16/9}.mw-story-form{align-items:stretch}}
  `;
  document.head.appendChild(style);
  function panel(title, id) {
    const el=document.createElement("section");el.className="mw-panel";el.id=id;
    el.innerHTML='<div style="display:flex;justify-content:space-between;align-items:center;gap:8px"><b>'+title+'</b><small class="mw-muted" style="color:#788397">شات مُواطن</small></div>';
    return el;
  }
  function getVideoId(input) {
    const s=String(input||"").trim();
    if(/^[A-Za-z0-9_-]{11}$/.test(s)) return s;
    try {
      const u=new URL(s);
      if(u.hostname==="youtu.be") return u.pathname.split("/").filter(Boolean)[0]||null;
      if(u.hostname.endsWith("youtube.com")) {
        if(u.pathname==="/watch") return u.searchParams.get("v");
        const m=u.pathname.match(/^\/(embed|shorts)\/([A-Za-z0-9_-]{11})/);return m?m[2]:null;
      }
    } catch(_){}
    return null;
  }
  function loadYTApi() {
    if(window.YT&&window.YT.Player){ytApiReady=true;return Promise.resolve();}
    return new Promise(resolve=>{
      const old=window.onYouTubeIframeAPIReady;
      window.onYouTubeIframeAPIReady=()=>{if(typeof old==="function")old();ytApiReady=true;resolve();};
      if(!document.querySelector('script[src="https://www.youtube.com/iframe_api"]')){
        const s=document.createElement("script");s.src="https://www.youtube.com/iframe_api";document.head.appendChild(s);
      }
    });
  }
  async function installSharedPlayer(host, roomId, canControl) {
    if(!host||!roomId)return;
    host.innerHTML='<div class="mw-player" id="mwYoutubeFrame"><div style="color:white;display:grid;place-items:center;height:100%;font-size:13px">لا يوجد فيديو مشترك محدد حالياً</div></div><div class="mw-controls" id="mwYoutubeControls"></div><p id="mwYoutubeStatus" style="font-size:11px;color:#788397;margin:6px 0">الفيديو المختار يظهر لجميع الموجودين في الغرفة.</p>';
    const controls=$("mwYoutubeControls"), status=$("mwYoutubeStatus");
    if(canControl) controls.innerHTML='<input id="mwYoutubeSearch" placeholder="ابحث عن فيديو في YouTube"><button class="mw-btn" id="mwYoutubeSearchBtn" type="button">بحث</button><input id="mwYoutubeUrl" placeholder="رابط الفيديو المختار (مؤقتاً)"><button class="mw-btn" id="mwYoutubeSet">عرض للجميع</button><button class="mw-btn" id="mwYoutubeStop" type="button">إيقاف المشاركة</button>';
    async function render(row) {
      activeMediaRow=row||null;
      const frame=$("mwYoutubeFrame");if(!frame)return;
      if(!row){host.classList.add("hidden");frame.innerHTML='<div style="color:white;display:grid;place-items:center;height:100%;font-size:13px">لا يوجد فيديو مشترك محدد حالياً</div>';return;}
      host.classList.remove("hidden");
      const videoId=row.youtube_video_id;
      frame.innerHTML='<div id="mwYoutubeTarget" style="width:100%;height:100%"></div>';
      await loadYTApi();
      if(!window.YT||!window.YT.Player)return;
      ytPlayer=new YT.Player("mwYoutubeTarget",{videoId,playerVars:{playsinline:1,rel:0,enablejsapi:1},events:{
        onReady:ev=>{if(row.current_time_seconds>0)ev.target.seekTo(Number(row.current_time_seconds),true);if(row.is_playing)ev.target.playVideo();},
        onStateChange:ev=>{
          if(ev.data===YT.PlayerState.PLAYING && canControl) savePlayback(true);
          if(ev.data===YT.PlayerState.PAUSED && canControl) savePlayback(false);
        }
      }});
      status.textContent=(row.title||"فيديو مشترك")+" · اضغط تشغيل داخل المشغل إذا منع المتصفح التشغيل التلقائي.";
    }
    if(mediaHeartbeat)clearInterval(mediaHeartbeat);
    async function savePlayback(playing) {
      if(!ytPlayer||!activeMediaRow||!canControl)return;
      let t=0;try{t=ytPlayer.getCurrentTime()||0}catch(_){}
      await dbx.from("chat_room_media_state").update({is_playing:playing,current_time_seconds:t,updated_by:me.id,updated_at:new Date().toISOString()}).eq("room_id",roomId);
    }
    const {data:row}=await dbx.from("chat_room_media_state").select("*").eq("room_id",roomId).maybeSingle();
    await render(row);
    if(canControl){
      mediaHeartbeat=setInterval(()=>{if(activeMediaRow?.is_playing)savePlayback(true);},8000);
      $("mwYoutubeSearchBtn").onclick=()=>{const q=$("mwYoutubeSearch").value.trim();if(!q){status.textContent="اكتب اسم الفيديو الذي تريد البحث عنه.";return;}window.open("https://www.youtube.com/results?search_query="+encodeURIComponent(q),"_blank","noopener");status.textContent="اختر الفيديو من نتائج YouTube. البحث المدمج واختيار النتيجة مباشرة يحتاجان مفتاح YouTube Data API محفوظاً بأمان على الخادم."};
      $("mwYoutubeSet").onclick=async()=>{
        const id=getVideoId($("mwYoutubeUrl").value);if(!id){status.textContent="رابط YouTube غير صالح.";return;}
        const {error}=await dbx.from("chat_room_media_state").upsert({room_id:roomId,youtube_video_id:id,title:"فيديو مشترك",is_playing:false,current_time_seconds:0,updated_by:me.id,updated_at:new Date().toISOString()});
        status.textContent=error?"تعذر تحديث الفيديو: "+error.message:"تم اختيار الفيديو للجميع.";
      };
      $("mwYoutubeStop").onclick=async()=>{const {error}=await dbx.from("chat_room_media_state").delete().eq("room_id",roomId);status.textContent=error?error.message:"تم إيقاف مشاركة الفيديو.";};
    }
    if(mediaChannel)await dbx.removeChannel(mediaChannel);
    mediaChannel=dbx.channel("mw-shared-media-"+roomId).on("postgres_changes",{event:"*",schema:"public",table:"chat_room_media_state",filter:"room_id=eq."+roomId},async payload=>{
      if(payload.eventType==="DELETE"){activeMediaRow=null;if(ytPlayer?.destroy)ytPlayer.destroy();$("mwYoutubeFrame").innerHTML='<div style="color:white;display:grid;place-items:center;height:100%">لا يوجد فيديو مشترك محدد حالياً</div>';return;}
      const next=payload.new;
      if(!activeMediaRow||activeMediaRow.youtube_video_id!==next.youtube_video_id){if(ytPlayer?.destroy)ytPlayer.destroy();await render(next);return;}
      activeMediaRow=next;
      if(next.updated_by===me.id)return;
      if(ytPlayer&&ytPlayer.seekTo){
        try{const now=ytPlayer.getCurrentTime();if(Math.abs(now-Number(next.current_time_seconds||0))>4)ytPlayer.seekTo(Number(next.current_time_seconds||0),true);if(next.is_playing)ytPlayer.playVideo();else ytPlayer.pauseVideo();}catch(_){}
      }
    }).subscribe();
  }
  async function initStories() {
    if(!$("tab-feed")||!me)return;
    const player=panel("📺 مشاهدة YouTube للجميع","mwSocialPlayer");
    const stories=panel("⭕ القصص اليومية — صور وفيديو وصوت لمدة 24 ساعة","mwStories");
    const postForm=$("postForm");
    if(postForm){postForm.parentNode.insertBefore(stories,postForm);postForm.parentNode.insertBefore(player,stories);}
    const {data:rooms}=await dbx.from("chat_rooms").select("id").eq("is_public",true).eq("is_active",true).order("created_at").limit(1);
    const roomId=rooms?.[0]?.id;
    if(roomId){
      const {data:staff}=await dbx.from("admins").select("role").eq("user_id",me.id).maybeSingle();
      await installSharedPlayer(player,roomId,["owner","admin"].includes(staff?.role));
    } else player.innerHTML+='<p style="color:#788397;font-size:12px">سيظهر مشغل YouTube بعد إنشاء غرفة عامة نشطة.</p>';
    const form=document.createElement("form");form.className="mw-story-form";form.innerHTML='<input id="mwStoryFile" type="file" accept="image/*,video/*,audio/*" required><input id="mwStoryCaption" type="text" maxlength="180" placeholder="اكتب تعليقاً للقصّة"><button class="mw-btn">نشر قصتي</button>';
    stories.appendChild(form);
    const list=document.createElement("div");list.className="mw-stories";stories.appendChild(list);
    const status=document.createElement("p");status.style.cssText="font-size:11px;color:#788397";stories.appendChild(status);
    async function load() {
      const {data,error}=await dbx.from("chat_stories").select("id,user_id,media_type,media_url,caption,created_at,expires_at").gt("expires_at",new Date().toISOString()).order("created_at",{ascending:false}).limit(80);
      if(error){status.textContent="تعذر تحميل القصص؛ تأكد من تطبيق تحديث قاعدة البيانات.";return;}
      const ids=[...new Set((data||[]).map(x=>x.user_id))];
      const {data:profiles}=ids.length?await dbx.from("chat_profiles").select("user_id,display_name,avatar_url").in("user_id",ids):{data:[]};
      const map=new Map((profiles||[]).map(x=>[x.user_id,x]));
      list.innerHTML=(data||[]).map(s=>{const p=map.get(s.user_id)||{};return '<button class="mw-story" data-story="'+s.id+'"><span class="mw-story-ring"><img src="'+esc(p.avatar_url||"")+'" alt=""></span>'+esc(p.display_name||"عضو")+'</button>';}).join("")||'<span style="font-size:12px;color:#788397">لا توجد قصص بعد. كن أول من يشارك.</span>';
      list.querySelectorAll("[data-story]").forEach(b=>b.onclick=()=>openStory((data||[]).find(x=>x.id===b.dataset.story),map.get((data||[]).find(x=>x.id===b.dataset.story)?.user_id)));
    }
    function openStory(s,p) {
      if(!s)return;
      const modal=document.createElement("div");modal.className="mw-story-view";
      let media=s.media_type==="video"?'<video src="'+esc(s.media_url)+'" controls autoplay playsinline></video>':s.media_type==="audio"?'<audio src="'+esc(s.media_url)+'" controls autoplay></audio>':'<img src="'+esc(s.media_url)+'" alt="قصة">';
      modal.innerHTML='<div class="inner"><div style="display:flex;justify-content:space-between;align-items:center"><b>'+esc(p?.display_name||"قصة عضو")+'</b><button class="mw-btn" id="mwStoryClose">إغلاق</button></div>'+media+'<p>'+esc(s.caption||"")+'</p><small>تنتهي القصة تلقائياً بعد 24 ساعة.</small></div>';
      document.body.appendChild(modal);modal.querySelector("#mwStoryClose").onclick=()=>modal.remove();modal.onclick=e=>{if(e.target===modal)modal.remove();};
    }
    form.onsubmit=async e=>{
      e.preventDefault();const file=$("mwStoryFile").files[0];if(!file)return;
      if(file.size>35*1024*1024){status.textContent="الحد الأقصى لحجم القصة 35 ميغابايت.";return;}
      const type=file.type.startsWith("video/")?"video":file.type.startsWith("audio/")?"audio":file.type.startsWith("image/")?"image":null;
      if(!type){status.textContent="نوع الملف غير مدعوم.";return;}
      status.textContent="جارٍ رفع القصة...";
      const ext=(file.name.split(".").pop()||"bin").toLowerCase().replace(/[^a-z0-9]/g,"")||"bin";
      const path=me.id+"/stories/"+crypto.randomUUID()+"."+ext;
      const up=await dbx.storage.from("chat-media").upload(path,file,{upsert:false,contentType:file.type});
      if(up.error){status.textContent="تعذر الرفع: "+up.error.message;return;}
      const url=dbx.storage.from("chat-media").getPublicUrl(path).data.publicUrl;
      const {error}=await dbx.from("chat_stories").insert({user_id:me.id,media_type:type,media_url:url,caption:$("mwStoryCaption").value.trim(),expires_at:new Date(Date.now()+86400000).toISOString()});
      status.textContent=error?"تعذر نشر القصة: "+error.message:"تم نشر قصتك.";
      if(!error){form.reset();load();}
    };
    await load();
    dbx.channel("mw-stories-live").on("postgres_changes",{event:"*",schema:"public",table:"chat_stories"},load).subscribe();
  }
  async function initChat() {
    if(!$("roomChat"))return;
    const originalOpen=window.openRoom;
    if(typeof originalOpen==="function"){
      window.openRoom=async function(r){currentRoom=r?.id||null;const result=await originalOpen.apply(this,arguments);const room=$("roomChat");let host=$("mwRoomPlayer");if(!host){host=panel("📺 فيديو الغرفة المشترك","mwRoomPlayer");const seats=$("roomVoiceSeats");if(seats?.parentNode)seats.parentNode.insertBefore(host,seats);else{const msgs=$("roomMsgs");msgs?.parentNode.insertBefore(host,msgs);}host.classList.add("hidden");}if(currentRoom){const [{data:staff},{data:mod}]=await Promise.all([dbx.from("admins").select("role").eq("user_id",me.id).maybeSingle(),dbx.from("chat_room_moderators").select("user_id").eq("room_id",currentRoom).eq("user_id",me.id).maybeSingle()]);await installSharedPlayer(host,currentRoom,["owner","admin"].includes(staff?.role)||!!mod);}return result;};
    }
    const dmForm=$("dmSend");
    if(dmForm){
      const rec=document.createElement("button");rec.type="button";rec.className="mw-btn";rec.textContent="🎙️ تسجيل رسالة صوتية";rec.id="mwRecordDM";dmForm.appendChild(rec);
      const status=document.createElement("small");status.id="mwRecordStatus";status.style.cssText="color:#788397;align-self:center";dmForm.appendChild(status);
      let recorder=null,chunks=[],started=0,stream=null;
      rec.onclick=async()=>{
        if(!recorder){
          if(!navigator.mediaDevices?.getUserMedia||!window.MediaRecorder){status.textContent="المتصفح لا يدعم التسجيل الصوتي.";return;}
          try{stream=await navigator.mediaDevices.getUserMedia({audio:true});recorder=new MediaRecorder(stream,{audioBitsPerSecond:24000});chunks=[];recorder.ondataavailable=e=>{if(e.data.size)chunks.push(e.data);};recorder.onstop=async()=>{
            const blob=new Blob(chunks,{type:recorder.mimeType||"audio/webm"});stream?.getTracks().forEach(t=>t.stop());stream=null;
            const seconds=Math.max(1,Math.round((Date.now()-started)/1000));if(seconds>60){status.textContent="الرسالة الصوتية يجب ألا تتجاوز دقيقة واحدة.";recorder=null;return;}if(blob.size>500*1024){status.textContent="حجم التسجيل تجاوز 500 كيلوبايت؛ أعد التسجيل لمدة أقصر.";recorder=null;return;}
            if(!window.mawatenDMUserId){status.textContent="افتح محادثة مع عضو أولاً.";recorder=null;return;}
            status.textContent="جارٍ تجهيز الرسالة الصوتية...";
            const dataUrl=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(new Error("تعذر قراءة التسجيل الصوتي"));reader.readAsDataURL(blob);});
            const {error}=await dbx.from("chat_direct_messages").insert({sender_id:me.id,recipient_id:window.mawatenDMUserId,body:"رسالة صوتية",message_type:"audio",media_url:dataUrl,duration_seconds:seconds});
            status.textContent=error?"تعذر إرسال الصوت: "+error.message:"تم إرسال الرسالة الصوتية.";
            recorder=null;rec.textContent="🎙️ تسجيل رسالة صوتية";
          };started=Date.now();recorder.start();rec.textContent="إيقاف وإرسال";status.textContent="جارٍ التسجيل...";}catch(e){status.textContent="لم يتم منح إذن الميكروفون: "+e.message;}
        } else {recorder.stop();}
      };
      const originalBubble=window.bubble;
      if(typeof originalBubble==="function"){
        window.bubble=function(m,mine){const html=originalBubble.apply(this,arguments);if(m?.message_type==="audio"&&m.media_url)return html.slice(0,html.lastIndexOf("</div>"))+'<audio class="mw-audio-note" controls preload="metadata" src="'+esc(m.media_url)+'"></audio>'+html.slice(html.lastIndexOf("</div>"));return html;};
      }
      const originalOpenDM=window.openDM;
      if(typeof originalOpenDM==="function"){
        window.openDM=async function(id,name){window.mawatenDMUserId=id;const r=await originalOpenDM.apply(this,arguments);addDMControls(id,name);return r;};
      }
    }
    const profileOpen=window.openMemberProfile;
    if(typeof profileOpen==="function"){
      window.openMemberProfile=async function(id){const r=await profileOpen.apply(this,arguments);if(!$("memberCard")||$("memberModal")?.classList.contains("hidden"))return r;await addMemberSafetyControls(id);return r;};
    }
  }
  async function addDMControls(id,name) {
    const head=$("dmTitle");if(!head)return;
    let bar=$("mwDMControls");if(!bar){bar=document.createElement("div");bar.id="mwDMControls";bar.className="mw-actions";head.parentNode.appendChild(bar);}
    const {data:blocked}=await dbx.from("chat_user_blocks").select("blocked_id").eq("blocker_id",me.id).eq("blocked_id",id).maybeSingle();
    bar.innerHTML='<button id="mwUnfollowDM">إلغاء المتابعة</button><button id="mwBlockDM">'+(blocked?"إلغاء الحظر":"حظر هذا العضو")+'</button>';
    $("mwUnfollowDM").onclick=async()=>{if(!confirm("إلغاء متابعة هذا العضو؟ قد تتوقف الرسائل الخاصة بينكما."))return;const {error}=await dbx.from("chat_follows").delete().eq("follower_id",me.id).eq("followed_id",id);alert(error?error.message:"تم إلغاء المتابعة.");};
    $("mwBlockDM").onclick=async()=>{const result=blocked?await dbx.from("chat_user_blocks").delete().eq("blocker_id",me.id).eq("blocked_id",id):await dbx.from("chat_user_blocks").insert({blocker_id:me.id,blocked_id:id});alert(result.error?result.error.message:(blocked?"تم إلغاء الحظر.":"تم حظر العضو ولن يستطيع أي منكما مراسلة الآخر."));};
  }
  async function addMemberSafetyControls(id) {
    if(id===me.id)return;
    const card=$("memberCard");if(!card||card.querySelector("#mwMemberSafety"))return;
    const box=document.createElement("div");box.id="mwMemberSafety";box.className="mw-actions";
    const [{data:blocked},{data:follow},{data:staff},{data:mod}] = await Promise.all([
      dbx.from("chat_user_blocks").select("blocked_id").eq("blocker_id",me.id).eq("blocked_id",id).maybeSingle(),
      dbx.from("chat_follows").select("followed_id").eq("follower_id",me.id).eq("followed_id",id).maybeSingle(),
      dbx.from("admins").select("role").eq("user_id",me.id).maybeSingle(),
      currentRoom?dbx.from("chat_room_moderators").select("user_id").eq("room_id",currentRoom).eq("user_id",me.id).maybeSingle():Promise.resolve({data:null})
    ]);
    box.innerHTML=(follow?'<button id="mwUnfollowProfile">إلغاء المتابعة</button>':'')+'<button id="mwBlockProfile">'+(blocked?"إلغاء الحظر":"حظر العضو")+'</button>';
    if(currentRoom&&(["owner","admin"].includes(staff?.role)||mod)){
      box.innerHTML+='<button id="mwRoomMute">كتم العضو 10 دقائق في الغرفة</button><button id="mwRoomKick">إخراج من المقعد</button>';
    }
    if(currentRoom&&["owner","admin"].includes(staff?.role)){
      const {data:targetMod}=await dbx.from("chat_room_moderators").select("user_id").eq("room_id",currentRoom).eq("user_id",id).maybeSingle();
      box.innerHTML+='<button id="mwToggleMod">'+(targetMod?"إزالة مشرف الغرفة":"تعيين مشرف الغرفة")+'</button>';
    }
    const {data:rank}=await dbx.from("chat_profiles").select("membership_tier,vip_level").eq("user_id",id).maybeSingle();
    if(rank){const badge=document.createElement("div");badge.className="mw-mini-tag";badge.style.color="#9a742c";badge.textContent=(rank.membership_tier||"عضو")+(rank.vip_level>=4?" · ✨ دخول مميز":rank.vip_level>=2?" · 🐎 دخول VIP":"");card.appendChild(badge);}
    card.appendChild(box);
    $("mwUnfollowProfile")?.addEventListener("click",async()=>{const {error}=await dbx.from("chat_follows").delete().eq("follower_id",me.id).eq("followed_id",id);if(error)alert(error.message);else{alert("تم إلغاء المتابعة.");box.remove();}});
    $("mwBlockProfile").onclick=async()=>{const result=blocked?await dbx.from("chat_user_blocks").delete().eq("blocker_id",me.id).eq("blocked_id",id):await dbx.from("chat_user_blocks").insert({blocker_id:me.id,blocked_id:id});alert(result.error?result.error.message:(blocked?"تم إلغاء الحظر.":"تم حظر العضو."));};
    $("mwToggleMod")?.addEventListener("click",async()=>{const {data:existing}=await dbx.from("chat_room_moderators").select("user_id").eq("room_id",currentRoom).eq("user_id",id).maybeSingle();const result=existing?await dbx.from("chat_room_moderators").delete().eq("room_id",currentRoom).eq("user_id",id):await dbx.from("chat_room_moderators").insert({room_id:currentRoom,user_id:id,assigned_by:me.id});alert(result.error?result.error.message:(existing?"تمت إزالة مشرف الغرفة.":"تم تعيين مشرف الغرفة."));});
    $("mwRoomMute")?.addEventListener("click",async()=>{const {error}=await dbx.rpc("moderate_chat_room_member",{p_room_id:currentRoom,p_target_user_id:id,p_minutes:10,p_reason:"كتم من مشرف الغرفة"});alert(error?error.message:"تم كتم العضو 10 دقائق وإخراجه من المقعد.");});
    $("mwRoomKick")?.addEventListener("click",async()=>{const {error}=await dbx.from("chat_room_voice_seats").delete().eq("room_id",currentRoom).eq("user_id",id);alert(error?error.message:"تم إخراج العضو من المقعد.");});
  }
  async function initAdmin() {
    if(!$("accountResults"))return;
    const session=await dbx.auth.getSession();const user=session.data.session?.user;if(!user)return;
    const {data:role}=await dbx.from("admins").select("role").eq("user_id",user.id).maybeSingle();if(role?.role!=="owner")return;
    const results=$("accountResults");
    const observer=new MutationObserver(()=>{
      results.querySelectorAll(".item").forEach(item=>{
        const btn=item.querySelector("[data-recovery]");if(!btn||item.querySelector(".mw-admin-tools"))return;
        const id=btn.dataset.recovery;
        const tools=document.createElement("div");tools.className="mw-admin-tools";tools.style.cssText="border-top:1px solid #e4e9f0;margin-top:10px;padding-top:10px";
        tools.innerHTML='<b>إدارة ملف العضو وصلاحياته</b><div class="mw-controls"><input data-field="display_name" placeholder="الاسم الظاهر"><input data-field="username" placeholder="اسم المستخدم"><input data-field="avatar_url" placeholder="رابط صورة الملف"><input data-field="cover_url" placeholder="رابط الغلاف"><input data-field="bio" placeholder="النبذة"><label>رفع صورة <input data-file="avatar" type="file" accept="image/*"></label><label>رفع غلاف <input data-file="cover" type="file" accept="image/*"></label><input data-field="level" type="number" min="1" max="1000" placeholder="المستوى"><input data-field="membership_tier" placeholder="الرتبة / VIP"><input data-field="vip_level" type="number" min="0" max="5" placeholder="VIP 0–5"><label><input data-field="membership_override" type="checkbox"> تثبيت الرتبة يدوياً</label></div><div class="mw-actions"><button data-admin-save>حفظ التعديلات</button><button data-admin-mute>كتم 10 دقائق</button><button data-admin-ban>حظر الحساب</button><button data-admin-unban>رفع الكتم/الحظر</button></div><small class="mw-admin-status" style="color:#788397"></small>';
        item.appendChild(tools);
        dbx.from("chat_profiles").select("display_name,username,avatar_url,cover_url,bio,level,membership_tier,vip_level").eq("user_id",id).maybeSingle().then(({data})=>{if(!data)return;tools.querySelectorAll("[data-field]").forEach(input=>{const v=data[input.dataset.field];if(v!==null&&v!==undefined){if(input.type==="checkbox")input.checked=!!v;else input.value=String(v);}});});
        const status=tools.querySelector(".mw-admin-status");
        const call=async(body)=>{status.textContent="جارٍ التنفيذ...";const {data,error}=await dbx.functions.invoke("manage-chat-accounts",{body});if(error||data?.error){status.textContent="تعذر التنفيذ: "+(data?.error||error?.message||"خطأ");return null;}status.textContent="تم تنفيذ العملية.";return data;};
        tools.querySelector("[data-admin-save]").onclick=async()=>{
          const p={};tools.querySelectorAll("[data-field]").forEach(input=>{if(input.value.trim()!==""){p[input.dataset.field]=input.type==="checkbox"?input.checked:(["level","vip_level"].includes(input.dataset.field)?Number(input.value):input.value.trim());}});
          for(const input of tools.querySelectorAll("[data-file]")){const file=input.files?.[0];if(!file)continue;if(file.size>5*1024*1024){status.textContent="حجم الصورة يجب ألا يتجاوز 5 ميغابايت.";return;}const ext=(file.name.split(".").pop()||"jpg").toLowerCase().replace(/[^a-z0-9]/g,"")||"jpg";const path=id+"/admin-"+input.dataset.file+"-"+Date.now()+"."+ext;const up=await dbx.storage.from("chat-media").upload(path,file,{upsert:true,contentType:file.type||"image/jpeg"});if(up.error){status.textContent="تعذر رفع الصورة: "+up.error.message;return;}p[input.dataset.file==="avatar"?"avatar_url":"cover_url"]=dbx.storage.from("chat-media").getPublicUrl(path).data.publicUrl;}
          if(!Object.keys(p).length){status.textContent="أدخل حقلاً واحداً على الأقل.";return;}
          await call({action:"update_profile",user_id:id,profile:p});
        };
        tools.querySelector("[data-admin-mute]").onclick=()=>call({action:"moderate",kind:"mute",minutes:10,user_id:id,reason:"كتم من لوحة المالك"});
        tools.querySelector("[data-admin-ban]").onclick=()=>{if(confirm("حظر هذا الحساب بشكل دائم؟"))call({action:"moderate",kind:"ban",user_id:id,reason:"حظر من لوحة المالك"});};
        tools.querySelector("[data-admin-unban]").onclick=()=>call({action:"moderate",kind:"unrestrict",user_id:id});
      });
    });
    observer.observe(results,{childList:true,subtree:true});
  }
  let booted=false,booting=false;
  async function init() {
    if(booted||booting)return;
    booting=true;
    try {
      const {data}=await dbx.auth.getSession();me=data.session?.user;if(!me)return;
      const {data:p}=await dbx.from("chat_profiles").select("*").eq("user_id",me.id).maybeSingle();myProfile=p;
      if(!me.is_anonymous)await dbx.rpc("refresh_my_chat_membership_tier");
      const {data:refreshed}=await dbx.from("chat_profiles").select("level,membership_tier,vip_level").eq("user_id",me.id).maybeSingle();
      const level=$("miniLevel");
      if(level&&refreshed){const tag=document.createElement("small");tag.className="mw-mini-tag";tag.textContent=(refreshed.membership_tier||"عضو جديد")+(refreshed.vip_level>0?" · VIP "+refreshed.vip_level:"")+(refreshed.vip_level>=4?" ✨ دخول مميز":refreshed.vip_level>=2?" 🐎 دخول VIP":"");level.parentNode.appendChild(tag);}
      if($("tab-feed"))await initStories();
      await initChat();
      await initAdmin();
      booted=true;
    } finally { booting=false; }
  }
  dbx.auth.onAuthStateChange((event,session)=>{
    if(session?.user&&!booted){me=session.user;setTimeout(init,0);}
    if(!session){me=null;booted=false;}
  });
  document.addEventListener("DOMContentLoaded",init);
  if(document.readyState!=="loading")init();
})();