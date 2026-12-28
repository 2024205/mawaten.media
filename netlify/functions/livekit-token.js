const { createHmac } = require('node:crypto');

const SUPABASE_URL = 'https://sfomyyvfxyvzsbmecqob.supabase.co';
const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_Un8Xw6RLTCjrUM6hJjXGCg_GDvIwk21';
const YEMEN_ROOM_ID = '5e83fb65-fda1-4ff3-b98c-b437b17bc26d';
const LIVEKIT_ROOM_NAME = 'mawaten-yemen-room';

const json = (statusCode, body) => ({
  statusCode,
  headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  body: JSON.stringify(body),
});

const b64url = (value) => Buffer.from(value).toString('base64url');

function signLiveKitToken({ apiKey, apiSecret, identity, canPublish }) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = b64url(JSON.stringify({
    iss: apiKey,
    sub: identity,
    nbf: now - 5,
    exp: now + 600,
    video: {
      roomJoin: true,
      room: LIVEKIT_ROOM_NAME,
      canPublish,
      canSubscribe: true,
      canPublishData: false,
      canPublishSources: canPublish ? ['microphone'] : [],
    },
  }));
  const unsigned = header + '.' + payload;
  const signature = createHmac('sha256', apiSecret).update(unsigned).digest('base64url');
  return unsigned + '.' + signature;
}

async function supabaseGet(path, accessToken) {
  const response = await fetch(SUPABASE_URL + path, {
    headers: {
      apikey: SUPABASE_PUBLISHABLE_KEY,
      Authorization: 'Bearer ' + accessToken,
      Accept: 'application/json',
    },
  });
  if (!response.ok) throw new Error('تعذر التحقق من صلاحيات حسابك.');
  return response.json();
}

exports.handler = async (event) => {
  if (event.httpMethod !== 'POST') return json(405, { error: 'Method not allowed' });

  try {
    const authorization = event.headers?.authorization || event.headers?.Authorization || '';
    const match = authorization.match(/^Bearer\s+(.+)$/i);
    if (!match) return json(401, { error: 'سجّل الدخول أولاً لاستخدام صوت الغرفة.' });

    const apiKey = process.env.LIVEKIT_API_KEY;
    const apiSecret = process.env.LIVEKIT_API_SECRET;
    const wsUrl = process.env.LIVEKIT_URL;
    if (!apiKey || !apiSecret || !wsUrl || !/^wss:\/\//i.test(wsUrl)) {
      return json(503, { error: 'إعدادات خادم الصوت غير مكتملة. راجع متغيرات LiveKit في Netlify.' });
    }

    const accessToken = match[1];
    const user = await supabaseGet('/auth/v1/user', accessToken);
    if (!user?.id) return json(401, { error: 'جلسة الدخول غير صالحة.' });

    const seatQuery = new URLSearchParams({
      select: 'seat_number',
      room_id: 'eq.' + YEMEN_ROOM_ID,
      user_id: 'eq.' + user.id,
      limit: '1',
    });
    const muteQuery = new URLSearchParams({
      select: 'id',
      room_id: 'eq.' + YEMEN_ROOM_ID,
      user_id: 'eq.' + user.id,
      action: 'eq.mute',
      expires_at: 'gt.' + new Date().toISOString(),
      limit: '1',
    });
    const [seats, mutes] = await Promise.all([
      supabaseGet('/rest/v1/chat_room_voice_seats?' + seatQuery.toString(), accessToken),
      supabaseGet('/rest/v1/chat_room_moderation?' + muteQuery.toString(), accessToken),
    ]);

    const canPublish = user.is_anonymous !== true && Array.isArray(seats) && seats.length > 0 &&
      Array.isArray(mutes) && mutes.length === 0;
    const token = signLiveKitToken({ apiKey, apiSecret, identity: user.id, canPublish });

    return json(200, {
      token,
      wsUrl,
      canPublish,
      room: LIVEKIT_ROOM_NAME,
      expiresIn: 600,
    });
  } catch (error) {
    console.error('LiveKit token endpoint failed:', error?.message || error);
    return json(500, { error: error?.message || 'تعذر تجهيز اتصال الصوت.' });
  }
};
