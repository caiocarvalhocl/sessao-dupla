const jwksUrl = 'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const oauthUrl = 'https://oauth2.googleapis.com/token';
const signatureAlgorithm = 'RSASSA-PKCS1-v1_5';
const keyAlgorithm = { name: signatureAlgorithm, hash: 'SHA-256' };
const encoder = new TextEncoder();
const decoder = new TextDecoder();
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
};
const emoji = new Map(Object.entries({
  loved: '😍',
  liked: '👍',
  curious: '👀',
  meh: '😐',
  sleepy: '😴',
  nope: '🙅',
}));

let jwksCache;
let accessTokenCache;

function decodeBase64Url(value) {
  if (!/^[A-Za-z0-9_-]+$/.test(value)) throw new Error('Invalid JWT encoding');
  return Uint8Array.from(atob(value.replaceAll('-', '+').replaceAll('_', '/')), (byte) => byte.charCodeAt(0));
}

function encodeBase64Url(bytes) {
  return btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

function validId(value) {
  return typeof value === 'string' && value.length > 0 &&
    value !== '.' && value !== '..' && !value.includes('/') &&
    encoder.encode(value).length <= 1500;
}

async function requireJson(response) {
  if (!response.ok) throw new Error(`Upstream returned ${response.status}`);
  return response.json();
}

async function verifyIdToken(token, projectId) {
  let parts, header, claims, signature;
  try {
    parts = token.split('.');
    if (parts.length !== 3) return null;
    header = JSON.parse(decoder.decode(decodeBase64Url(parts[0])));
    claims = JSON.parse(decoder.decode(decodeBase64Url(parts[1])));
    signature = decodeBase64Url(parts[2]);
  } catch {
    return null;
  }

  const now = Math.floor(Date.now() / 1000);
  if (header?.alg !== 'RS256' || typeof header.kid !== 'string' || !header.kid ||
      claims?.aud !== projectId || claims.iss !== `https://securetoken.google.com/${projectId}` ||
      !Number.isFinite(claims.exp) || claims.exp <= now ||
      !Number.isFinite(claims.iat) || claims.iat > now ||
      !Number.isFinite(claims.auth_time) || claims.auth_time > now ||
      !validId(claims.sub) || claims.sub.length > 128) return null;

  if (!jwksCache || jwksCache.expires <= Date.now()) {
    const response = await fetch(jwksUrl);
    const { keys } = await requireJson(response);
    const maxAge = Number(response.headers.get('Cache-Control')?.match(/max-age=(\d+)/i)?.[1] ?? 0);
    jwksCache = { keys, expires: Date.now() + maxAge * 1000 };
  }

  const jwk = jwksCache.keys.find((key) => key.kid === header.kid && key.kty === 'RSA');
  if (!jwk) return null;
  const key = await crypto.subtle.importKey('jwk', jwk, keyAlgorithm, false, ['verify']);
  const signed = encoder.encode(`${parts[0]}.${parts[1]}`);
  const verified = await crypto.subtle.verify(signatureAlgorithm, key, signature, signed);
  return verified ? claims.sub : null;
}

async function getAccessToken(secret, projectId) {
  if (accessTokenCache?.secret === secret && accessTokenCache.expires > Date.now()) {
    return accessTokenCache.token;
  }

  const account = JSON.parse(secret);
  if (account.project_id !== projectId) throw new Error('Service account project mismatch');
  const privateKey = account.private_key.replace(/-----[^-]+-----|\s/g, '');
  const bytes = Uint8Array.from(atob(privateKey), (byte) => byte.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', bytes, keyAlgorithm, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: 'RS256', typ: 'JWT', kid: account.private_key_id };
  const claims = {
    iss: account.client_email,
    scope: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging',
    aud: oauthUrl,
    iat: now,
    exp: now + 3600,
  };
  const signed = [header, claims].map((part) => encodeBase64Url(encoder.encode(JSON.stringify(part)))).join('.');
  const signature = await crypto.subtle.sign(signatureAlgorithm, key, encoder.encode(signed));
  const { access_token: token, expires_in: expiresIn } = await requireJson(await fetch(oauthUrl, {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${signed}.${encodeBase64Url(new Uint8Array(signature))}`,
    }),
  }));
  if (!token) throw new Error('Missing OAuth access token');
  accessTokenCache = { secret, token, expires: Date.now() + (expiresIn - 60) * 1000 };
  return token;
}

function fields(document) {
  const decoded = Object.create(null);
  for (const [key, value] of Object.entries(document?.fields ?? {})) {
    decoded[key] = fieldValue(value);
  }
  return decoded;
}

function fieldValue(value) {
  if (value.mapValue) return fields(value.mapValue);
  if (value.arrayValue) return (value.arrayValue.values ?? []).map(fieldValue);
  return value.stringValue ?? null;
}

async function sendToPartner(projectId, request, partnerPath, partnerDoc, notification, data) {
  const targets = [];
  let pageToken;
  do {
    const query = new URLSearchParams({ 'mask.fieldPaths': 'token' });
    if (pageToken) query.set('pageToken', pageToken);
    const response = await requireJson(await request(`${partnerPath}/devices?${query}`));
    for (const device of response.documents ?? []) {
      const token = fields(device).token;
      if (!token) continue;
      const id = device.name.split('/').at(-1);
      const query = new URLSearchParams({ 'currentDocument.updateTime': device.updateTime });
      targets.push({
        token,
        clear: () => request(`${partnerPath}/devices/${encodeURIComponent(id)}?${query}`, { method: 'DELETE' }),
      });
    }
    pageToken = response.nextPageToken;
  } while (pageToken);

  const legacyToken = fields(partnerDoc).fcmToken;
  if (!targets.length && legacyToken) {
    const query = new URLSearchParams({
      'updateMask.fieldPaths': 'fcmToken',
      'currentDocument.updateTime': partnerDoc.updateTime,
    });
    targets.push({
      token: legacyToken,
      clear: () => request(`${partnerPath}?${query}`, {
        method: 'PATCH',
        body: JSON.stringify({ fields: { fcmToken: { nullValue: null } } }),
      }),
    });
  }

  await Promise.all(targets.map(async ({ token, clear }) => {
    try {
      const response = await request(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
        method: 'POST',
        body: JSON.stringify({
          message: {
            token,
            notification,
            ...(data && { data }),
            android: { priority: 'high' },
            apns: {
              headers: { 'apns-priority': '10' },
              payload: { aps: { sound: 'default' } },
            },
          },
        }),
      });
      if (response.ok) return;
      const result = await response.json();
      if (response.status === 404 && result.error?.details?.some((detail) => detail.errorCode === 'UNREGISTERED')) {
        const cleanup = await clear();
        if (!cleanup.ok) console.error('Token cleanup failed', cleanup.status);
      } else {
        console.error('FCM rejected notification', response.status);
      }
    } catch {
      console.error('Push delivery failed');
    }
  }));
}

function empty(status) {
  return new Response(null, { status, headers: cors });
}

export default {
  async fetch(incoming, env) {
    if (new URL(incoming.url).pathname !== '/notify') return empty(404);
    if (incoming.method === 'OPTIONS') return empty(204);
    if (incoming.method !== 'POST') return empty(405);
    const bearer = incoming.headers.get('Authorization')?.match(/^Bearer ([^\s]+)$/i);
    if (!bearer) return empty(401);

    const projectId = env.FIREBASE_PROJECT_ID;
    try {
      const uid = await verifyIdToken(bearer[1], projectId);
      if (!uid) return empty(401);

      const payload = await incoming.json().catch(() => null);
      const { coupleId, itemId, event, isVerdict } = payload ?? {};
      if (!validId(coupleId) || !validId(itemId) ||
          !['added', 'reaction', 'comment'].includes(event) ||
          typeof isVerdict !== 'boolean') return empty(400);

      const token = await getAccessToken(env.SERVICE_ACCOUNT, projectId);
      const root = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/`;
      const request = (path, options) => fetch(path.startsWith('https://') ? path : root + path, {
        ...options,
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      });
      const get = async (path, ...mask) => {
        const query = new URLSearchParams();
        for (const field of mask) query.append('mask.fieldPaths', field);
        const response = await request(`${path}?${query}`);
        return response.status === 404 ? null : requireJson(response);
      };

      const couplePath = `couples/${encodeURIComponent(coupleId)}`;
      const couple = fields(await get(couplePath, 'members', 'memberNames'));
      if (!Array.isArray(couple.members) || !couple.members.includes(uid)) return empty(403);

      const partner = couple.members.find((member) => member !== uid);
      if (!validId(partner)) return empty(204);
      const partnerPath = `users/${encodeURIComponent(partner)}`;
      const partnerDoc = await get(partnerPath, 'coupleId', 'fcmToken');
      if (fields(partnerDoc).coupleId !== coupleId) return empty(204);

      const itemDoc = await get(`${couplePath}/watchlist/${encodeURIComponent(itemId)}`);
      if (!itemDoc) return empty(404);
      const item = fields(itemDoc);
      let notification, data;
      if (event === 'added') {
        if (item.addedBy !== uid) return empty(403);
        const name = item.addedByName || fields(await get(`users/${encodeURIComponent(uid)}`, 'name')).name || 'Seu par';
        notification = { title: 'Sessão Dupla', body: `${name} adicionou "${item.title}" à lista de vocês` };
      } else {
        const name = couple.memberNames?.[uid] || 'Seu par';
        if (event === 'reaction') {
          const value = item[isVerdict ? 'verdicts' : 'reactions']?.[uid]?.value;
          if (!value) return empty(204);
          const verb = isVerdict ? 'deu o veredito' : 'reagiu';
          notification = {
            title: `${name} ${verb} ${emoji.get(value) ?? ''}`.trim(),
            body: item.title ?? 'Um item da lista de vocês',
          };
          data = { type: isVerdict ? 'item_verdict' : 'item_reaction', coupleId, itemId };
        } else {
          const text = item[isVerdict ? 'verdictComments' : 'comments']?.[uid]?.text;
          if (!text) return empty(204);
          const verb = isVerdict ? 'comentou depois de ver' : 'comentou';
          notification = {
            title: `${name} ${verb}: ${item.title ?? 'um item da lista'}`,
            body: text.length > 120 ? `${text.slice(0, 120)}…` : text,
          };
          data = { type: isVerdict ? 'item_verdict_comment' : 'item_comment', coupleId, itemId };
        }
      }

      await sendToPartner(projectId, request, partnerPath, partnerDoc, notification, data);
      return empty(204);
    } catch {
      console.error('Notification request failed');
      return empty(502);
    }
  },
};
