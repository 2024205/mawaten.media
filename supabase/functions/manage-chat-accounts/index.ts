import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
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
    const { data: ownerRow, error: ownerError } = await admin.from("admins").select("role").eq("user_id", caller.id).maybeSingle();
    if (ownerError || ownerRow?.role !== "owner") return new Response(JSON.stringify({ error: "owner_only" }), { status: 403, headers: cors });

    const body = await req.json();
    if (body.action === "search") {
      const query = String(body.query || "").trim().toLowerCase().slice(0, 160);
      const { data: usersData, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
      if (error) throw error;
      const users = (usersData.users || []).filter((u) => !query || (u.email || "").toLowerCase().includes(query));
      const ids = users.map((u) => u.id);
      const { data: profiles, error: profileError } = ids.length
        ? await admin.from("chat_profiles").select("user_id,display_name,public_id").in("user_id", ids)
        : { data: [], error: null };
      if (profileError) throw profileError;
      const profileMap = new Map((profiles || []).map((p) => [p.user_id, p]));
      return new Response(JSON.stringify({
        users: users.slice(0, 100).map((u) => ({
          id: u.id, email: u.email || null, created_at: u.created_at,
          last_sign_in_at: u.last_sign_in_at || null,
          confirmed: !!u.email_confirmed_at,
          display_name: profileMap.get(u.id)?.display_name || u.user_metadata?.display_name || "",
          public_id: profileMap.get(u.id)?.public_id || null,
        })),
      }), { status: 200, headers: cors });
    }
    if (body.action === "recovery_link") {
      const userId = String(body.user_id || "");
      if (!/^[0-9a-f-]{36}$/i.test(userId)) return new Response(JSON.stringify({ error: "invalid_user_id" }), { status: 400, headers: cors });
      const { data: userData, error: userError } = await admin.auth.admin.getUserById(userId);
      if (userError || !userData.user?.email) return new Response(JSON.stringify({ error: "account_email_not_found" }), { status: 404, headers: cors });
      const redirectTo = (Deno.env.get("SITE_URL") || "https://mawaten-news.netlify.app") + "/chat.html?reset=1";
      const { data, error } = await admin.auth.admin.generateLink({
        type: "recovery", email: userData.user.email, options: { redirectTo },
      });
      if (error || !data.properties?.action_link) throw error || new Error("recovery_link_unavailable");
      return new Response(JSON.stringify({ success: true, action_link: data.properties.action_link, email: userData.user.email }), { status: 200, headers: cors });
    }
    return new Response(JSON.stringify({ error: "invalid_action" }), { status: 400, headers: cors });
  } catch (_error) {
    return new Response(JSON.stringify({ error: "unexpected_error" }), { status: 500, headers: cors });
  }
});
