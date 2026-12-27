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
    const [{ data: staffRow, error: staffError }, { data: agentRow, error: agentError }] = await Promise.all([
      admin.from("admins").select("role").eq("user_id", caller.id).maybeSingle(),
      admin.from("chat_agents").select("is_active").eq("user_id", caller.id).eq("is_active", true).maybeSingle(),
    ]);
    if (staffError || agentError) return new Response(JSON.stringify({ error: "permission_check_failed" }), { status: 500, headers: cors });
    const isOwner = staffRow?.role === "owner";
    const isAgent = agentRow?.is_active === true;
    const body = await req.json();
    const agentAllowedActions = ["search", "recovery_link"];
    if (!isOwner && !(isAgent && agentAllowedActions.includes(String(body.action || "")))) {
      return new Response(JSON.stringify({ error: "owner_or_agent_required" }), { status: 403, headers: cors });
    }
    if (body.action === "search") {
      const query = String(body.query || "").trim().toLowerCase().slice(0, 160);
      const { data: usersData, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
      if (error) throw error;
      const users = (usersData.users || []).filter((u) => !query || (u.email || "").toLowerCase().includes(query));
      const ids = users.map((u) => u.id);
      const { data: profiles, error: profileError } = ids.length
        ? await admin.from("chat_profiles").select("user_id,display_name,public_id,avatar_url,cover_url,bio,level,membership_tier,vip_level").in("user_id", ids)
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
    if (body.action === "update_profile") {
      const userId = String(body.user_id || "");
      if (!/^[0-9a-f-]{36}$/i.test(userId)) return new Response(JSON.stringify({ error: "invalid_user_id" }), { status: 400, headers: cors });
      const patch: Record<string, unknown> = {};
      const input = body.profile || {};
      if (typeof input.display_name === "string") patch.display_name = input.display_name.trim().slice(0, 40);
      if (typeof input.username === "string" && /^[a-z0-9_]{3,24}$/i.test(input.username.trim())) patch.username = input.username.trim().toLowerCase();
      if (typeof input.bio === "string") patch.bio = input.bio.trim().slice(0, 280);
      for (const key of ["avatar_url", "cover_url"]) {
        if (input[key] === null || input[key] === "") patch[key] = null;
        else if (typeof input[key] === "string" && /^https:\/\//i.test(input[key]) && input[key].length <= 2048) patch[key] = input[key];
      }
      if (Number.isInteger(input.level) && input.level >= 1 && input.level <= 1000) patch.level = input.level;
      if (typeof input.membership_tier === "string" && input.membership_tier.trim().length <= 40) patch.membership_tier = input.membership_tier.trim();
      if (Number.isInteger(input.vip_level) && input.vip_level >= 0 && input.vip_level <= 5) patch.vip_level = input.vip_level;
      if (typeof input.membership_override === "boolean") patch.membership_override = input.membership_override;
      if (!Object.keys(patch).length) return new Response(JSON.stringify({ error: "no_valid_profile_fields" }), { status: 400, headers: cors });
      patch.updated_at = new Date().toISOString();
      const { data, error } = await admin.from("chat_profiles").update(patch).eq("user_id", userId).select("user_id,display_name,username,bio,avatar_url,cover_url,level,membership_tier,vip_level").single();
      if (error) throw error;
      return new Response(JSON.stringify({ success: true, profile: data }), { status: 200, headers: cors });
    }
    if (body.action === "moderate") {
      const userId = String(body.user_id || "");
      const kind = String(body.kind || "");
      if (!/^[0-9a-f-]{36}$/i.test(userId) || !["mute", "ban", "unrestrict"].includes(kind)) return new Response(JSON.stringify({ error: "invalid_moderation_request" }), { status: 400, headers: cors });
      if (userId === caller.id) return new Response(JSON.stringify({ error: "cannot_moderate_self" }), { status: 400, headers: cors });
      if (kind === "unrestrict") {
        const { error } = await admin.from("chat_user_restrictions").update({ revoked_at: new Date().toISOString() }).eq("target_user_id", userId).is("revoked_at", null);
        if (error) throw error;
        return new Response(JSON.stringify({ success: true, action: "unrestricted" }), { status: 200, headers: cors });
      }
      const minutes = Number(body.minutes || 0);
      const expiresAt = kind === "mute" && Number.isInteger(minutes) && minutes > 0
        ? new Date(Date.now() + Math.min(minutes, 10080) * 60000).toISOString()
        : null;
      const { error } = await admin.from("chat_user_restrictions").insert({
        target_user_id: userId, restriction_type: kind,
        reason: String(body.reason || "").trim().slice(0, 240),
        expires_at: expiresAt, created_by: caller.id
      });
      if (error) throw error;
      return new Response(JSON.stringify({ success: true, action: kind, expires_at: expiresAt }), { status: 200, headers: cors });
    }
    return new Response(JSON.stringify({ error: "invalid_action" }), { status: 400, headers: cors });
  } catch (_error) {
    return new Response(JSON.stringify({ error: "unexpected_error" }), { status: 500, headers: cors });
  }
});
