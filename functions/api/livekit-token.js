const SUPABASE_URL = 'https://sfomyyvfxyvzsbmecqob.supabase.co';
const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_Un8Xw6RLTCjrUM6hJjXGCg_GDvIwk21';

const YEMEN_ROOM_ID = '5e83fb65-fda1-4ff3-b98c-b437b17bc26d';
const LIVEKIT_ROOM_NAME = 'mawaten-yemen-room';

const enc = new TextEncoder();

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    }
  });
}

function b64url(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary)
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
}

async function signLiveKitToken(env, identity, canPublish) {
  const now = Math.floor(Date.now() / 1000);

  const header = b64url(enc.encode(JSON.stringify({
    alg: 'HS256',
    typ: 'JWT'
  })));

  const payload = b64url(enc.encode(JSON.stringify({
    iss: env.LIVEKIT_API_KEY,
    sub: identity,
    nbf: now - 5,
    exp: now + 600,
    video: {
      roomJoin: true,
      room: LIVEKIT_ROOM_NAME,
      canPublish,
      canSubscribe: true,
      canPublishData: false,
      canPublishSources: canPublish ? ['microphone'] : []
    }
  })));

  const unsigned = header + '.' + payload;

  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(env.LIVEKIT_API_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );

  const signature = await crypto.subtle.sign(
    'HMAC',
    key,
    enc.encode(unsigned)
  );

  return unsigned + '.' + b64url(new Uint8Array(signature));
}

async function supabaseGet(path, accessToken) {
  const response = await fetch(SUPABASE_URL + path, {
    headers: {
      apikey: SUPABASE_PUBLISHABLE_KEY,
      Authorization: 'Bearer ' + accessToken,
      Accept: 'application/json'
    }
  });

  if (!response.ok) {
    throw new Error('تعذر التحقق من صلاحيات حسابك.');
  }

  return response.json();
}

export async function onRequest({ request, env }) {
  if (request.method !== 'POST') {
    return json(405, { error: 'Method not allowed' });
  }

  try {
    const authorization = request.headers.get('Authorization') || '';
    const match = authorization.match(/^Bearer\s+(.+)$/i);

    if (!match) {
      return json(401, {
        error: 'سجّل الدخول أولاً لاستخدام صوت الغرفة.'
      });
    }

    if (
      !env.LIVEKIT_API_KEY ||
      !env.LIVEKIT_API_SECRET ||
      !env.LIVEKIT_URL ||
      !/^wss:\/\//i.test(env.LIVEKIT_URL)
    ) {
      return json(503, {
        error: 'إعدادات خادم الصوت غير مكتملة في Cloudflare.'
      });
    }

    const accessToken = match[1];

    const user = await supabaseGet(
      '/auth/v1/user',
      accessToken
    );

    if (!user?.id) {
      return json(401, { error: 'جلسة الدخول غير صالحة.' });
    }

    const seatQuery = new URLSearchParams({
      select: 'seat_number',
      room_id: 'eq.' + YEMEN_ROOM_ID,
      user_id: 'eq.' + user.id,
      limit: '1'
    });

    const muteQuery = new URLSearchParams({
      select: 'id',
      room_id: 'eq.' + YEMEN_ROOM_ID,
      user_id: 'eq.' + user.id,
      action: 'eq.mute',
      expires_at: 'gt.' + new Date().toISOString(),
      limit: '1'
    });

    const [seats, mutes] = await Promise.all([
      supabaseGet(
        '/rest/v1/chat_room_voice_seats?' + seatQuery,
        accessToken
      ),
      supabaseGet(
        '/rest/v1/chat_room_moderation?' + muteQuery,
        accessToken
      )
    ]);

    const canPublish =
      user.is_anonymous !== true &&
      Array.isArray(seats) &&
      seats.length > 0 &&
      Array.isArray(mutes) &&
      mutes.length === 0;

    const token = await signLiveKitToken(
      env,
      user.id,
      canPublish
    );

    return json(200, {
      token,
      wsUrl: env.LIVEKIT_URL,
      canPublish,
      room: LIVEKIT_ROOM_NAME,
      expiresIn: 600
    });

  } catch (error) {
    console.error('LiveKit token error:', error?.message || error);

    return json(500, {
      error: error?.message || 'تعذر تجهيز اتصال الصوت.'
    });
  }
}
