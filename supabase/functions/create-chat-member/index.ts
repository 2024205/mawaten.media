import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "https://mawaten-news.netlify.app",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return new Response(JSON.stringify({ error: "method_not_allowed" }), { status: 405, headers: cors });

  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const authHeader = req.headers.get("Authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token || token === authHeader) return new Response(JSON.stringify({ error: "unauthorized" }), { status: 401, headers: cors });

    const admin = createClient(url, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } });
    const { data: callerData, error: callerError } = await admin.auth.getUser(token);
    const caller = callerData?.user;
    if (callerError || !caller || caller.is_anonymous) return new Response(JSON.stringify({ error: "unauthorized" }), { status: 401, headers: cors });

    const [{ data: adminRow }, { data: agentRow }] = await Promise.all([
      admin.from("admins").select("role").eq("user_id", caller.id).maybeSingle(),
      admin.from("chat_agents").select("user_id,is_active").eq("user_id", caller.id).eq("is_active", true).maybeSingle(),
    ]);
    const allowed = ["owner", "admin"].includes(adminRow?.role) || !!agentRow;
    if (!allowed) return new Response(JSON.stringify({ error: "forbidden" }), { status: 403, headers: cors });

    const body = await req.json();
    const email = String(body.email || "").trim().toLowerCase();
    const password = String(body.password || "");
    const displayName = String(body.display_name || email.split("@")[0]).trim().slice(0, 40);
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return new Response(JSON.stringify({ error: "invalid_email" }), { status: 400, headers: cors });
    if (password.length < 10 || password.length > 72) return new Response(JSON.stringify({ error: "password_length" }), { status: 400, headers: cors });
    if (displayName.length < 2) return new Response(JSON.stringify({ error: "invalid_display_name" }), { status: 400, headers: cors });

    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email, password, email_confirm: true,
      user_metadata: { display_name: displayName, created_by_staff: caller.id },
    });
    if (createError || !created.user) {
      const msg = createError?.message || "create_failed";
      const status = /already|registered|exists/i.test(msg) ? 409 : 400;
      return new Response(JSON.stringify({ error: status === 409 ? "email_already_registered" : "create_failed" }), { status, headers: cors });
    }

    const uid = created.user.id;
    const username = "member_" + uid.replaceAll("-", "").slice(0, 12);
    const { data: profile, error: profileError } = await admin.from("chat_profiles").insert({
      user_id: uid, username, display_name: displayName,
    }).select("public_id").single();

    if (profileError) {
      await admin.auth.admin.deleteUser(uid);
      return new Response(JSON.stringify({ error: "profile_creation_failed" }), { status: 500, headers: cors });
    }

    return new Response(JSON.stringify({
      success: true, email, display_name: displayName, public_id: profile.public_id,
    }), { status: 201, headers: cors });
  } catch (_error) {
    return new Response(JSON.stringify({ error: "unexpected_error" }), { status: 500, headers: cors });
  }
});
