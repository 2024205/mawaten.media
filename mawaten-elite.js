(() => {
  if (!window.supabase) return;
  const URL = "https://sfomyyvfxyvzsbmecqob.supabase.co";
  const KEY = "sb_publishable_Un8Xw6RLTCjrUM6hJjXGCg_GDvIwk21";
  const db = window.supabase.createClient(URL, KEY);
  let currentUserId = null, sessionStartUid = null, heartbeatTimer = null, observer = null;

  const css = document.createElement("style");
  css.textContent = `
    .mw-owner-falcon-name {
      position:relative; display:inline-block!important; color:#ff2947!important;
      font-weight:1000!important; text-shadow:0 0 5px #ff294799,0 0 13px #ff153c66;
      background:linear-gradient(90deg,#ffb2be,#ff2947,#b6002c,#ff6a80);
      -webkit-background-clip:text; background-clip:text; -webkit-text-fill-color:transparent;
      padding-inline:3px; isolation:isolate;
    }
    .mw-owner-falcon-name::after {
      content:"🦅"; position:absolute; z-index:5; left:-20px; top:-15px;
      font-size:17px; -webkit-text-fill-color:initial; filter:drop-shadow(0 2px 5px #ff244c99);
      animation:mwFalconSweep 3.1s ease-in-out infinite; pointer-events:none;
    }
    .mw-owner-falcon-avatar {
      position:relative!important; border:2px solid #ff3558!important;
      box-shadow:0 0 0 3px #ff355833,0 0 18px #ff174f99!important;
      animation:mwFalconAura 2.4s ease-in-out infinite alternate;
    }
    .mw-owner-falcon-seat {
      border:1px solid #ff365b!important; border-radius:15px!important;
      background:linear-gradient(145deg,#3b1428,#17233c)!important;
      box-shadow:0 0 0 1px #ff365b55,0 0 20px #ff174f55!important;
    }
    .mw-owner-vip-crown {
      display:inline-flex;align-items:center;gap:5px;margin:4px 0;padding:4px 10px;
      border:1px solid #ff5470;border-radius:20px;color:#fff!important;
      background:linear-gradient(100deg,#8d102e,#e72b4d,#8d102e);
      font-size:11px;font-weight:900;box-shadow:0 0 12px #ff174f66;
    }
    @keyframes mwFalconSweep {
      0%{transform:translate(-12px,10px) rotate(-24deg) scale(.8);opacity:0}
      18%{opacity:1}
      52%{transform:translate(8px,-8px) rotate(8deg) scale(1.15);opacity:1}
      82%{transform:translate(30px,-18px) rotate(22deg) scale(.9);opacity:.9}
      100%{transform:translate(42px,-24px) rotate(28deg) scale(.65);opacity:0}
    }
    @keyframes mwFalconAura {from{filter:brightness(1)}to{filter:brightness(1.2) drop-shadow(0 0 8px #ff3558)}}
    @media(prefers-reduced-motion:reduce){
      .mw-owner-falcon-name::after,.mw-owner-falcon-avatar{animation:none!important}
    }
  `;
  document.head.appendChild(css);

  function addName(el) {
    if (!el || el.dataset.mwFalcon === "1") return;
    el.dataset.mwFalcon = "1";
    el.classList.add("mw-owner-falcon-name");
  }
  function addAvatar(el) {
    if (el) el.classList.add("mw-owner-falcon-avatar");
  }
  function paintOwner() {
    if (!currentUserId) return;
    ["miniName","profileHeroName","mwDrawerName"].forEach(id => addName(document.getElementById(id)));
    ["miniAvatar","profileHeroAvatar","mwDrawerAvatar"].forEach(id => addAvatar(document.getElementById(id)));
    document.querySelectorAll('[data-seat-profile="' + currentUserId + '"]').forEach(btn => {
      addName(btn.querySelector("b"));
      addAvatar(btn.querySelector(".seat-avatar"));
      btn.closest(".seat")?.classList.add("mw-owner-falcon-seat");
    });
    document.querySelectorAll('[data-message-profile="' + currentUserId + '"]').forEach(addName);
    const hero=document.getElementById("profileHeroName");
    if(hero && !document.getElementById("mwOwnerFalconVip")){
      const tag=document.createElement("span");
      tag.id="mwOwnerFalconVip";tag.className="mw-owner-vip-crown";tag.textContent="🦅 VIP 5 · الصقر الملكي";
      hero.insertAdjacentElement("afterend",tag);
    }
  }

  async function startSession(session) {
    if (!session?.user) return;
    if (sessionStartUid === session.user.id) return;
    sessionStartUid = session.user.id;
    currentUserId = session.user.id;

    // Any fresh page load releases the old guest seat for this account.
    await db.rpc("leave_my_chat_room_seat");
    if (heartbeatTimer) clearInterval(heartbeatTimer);
    heartbeatTimer = setInterval(() => {
      if (!document.hidden && currentUserId) db.rpc("heartbeat_my_chat_room_seat").then(({error}) => {
        if (error) console.warn("Seat heartbeat:",error.message);
      });
    },12000);

    const [{data:staff},{data:profile}] = await Promise.all([
      db.from("admins").select("role").eq("user_id",currentUserId).maybeSingle(),
      db.from("chat_profiles").select("vip_level").eq("user_id",currentUserId).maybeSingle()
    ]);
    if (staff?.role !== "owner" || Number(profile?.vip_level) < 5) return;

    paintOwner();
    if (observer) observer.disconnect();
    observer = new MutationObserver(() => paintOwner());
    observer.observe(document.body,{childList:true,subtree:true,characterData:true});
  }

  db.auth.getSession().then(({data}) => startSession(data.session));
  db.auth.onAuthStateChange((event,session) => {
    if (session?.user && ["SIGNED_IN","INITIAL_SESSION"].includes(event)) setTimeout(() => startSession(session),0);
    else if (!session) {
      currentUserId=null;
      sessionStartUid=null;
      if (heartbeatTimer) clearInterval(heartbeatTimer);
      if (observer) observer.disconnect();
    }
  });
  window.addEventListener("pagehide",() => {
    if (currentUserId) db.rpc("leave_my_chat_room_seat");
  });
})();