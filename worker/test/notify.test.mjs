import assert from 'node:assert/strict';
import { test } from 'node:test';
import worker from '../index.mjs';

const projectId = 'sessao-dupla';
const algorithm = { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' };
const { privateKey, publicKey } = await crypto.subtle.generateKey(algorithm, true, ['sign', 'verify']);
const jwk = { ...await crypto.subtle.exportKey('jwk', publicKey), kid: 'test' };
const pem = Buffer.from(await crypto.subtle.exportKey('pkcs8', privateKey)).toString('base64');
const env = {
  FIREBASE_PROJECT_ID: projectId,
  SERVICE_ACCOUNT: JSON.stringify({
    project_id: projectId,
    private_key: `-----BEGIN PRIVATE KEY-----\n${pem}\n-----END PRIVATE KEY-----`,
    private_key_id: 'test',
    client_email: 'test@example.com',
  }),
};
const coupleId = 'couple';
const itemId = 'movie_550';
const updateTime = '2026-12-13T00:00:00.000000Z';

async function idToken(overrides = {}, corrupt = false) {
  const now = Math.floor(Date.now() / 1000);
  const input = [
    { alg: 'RS256', kid: 'test' },
    { sub: 'ana', aud: projectId, iss: `https://securetoken.google.com/${projectId}`,
      iat: now - 1, auth_time: now - 10, exp: now + 60, ...overrides },
  ].map((part) => Buffer.from(JSON.stringify(part)).toString('base64url')).join('.');
  const signature = Buffer.from(await crypto.subtle.sign(algorithm.name, privateKey, Buffer.from(input)));
  if (corrupt) signature[0] ^= 1;
  return `${input}.${signature.toString('base64url')}`;
}

function document(values, path = '') {
  function field(value) {
    if (Array.isArray(value)) return { arrayValue: { values: value.map(field) } };
    if (typeof value === 'object') return { mapValue: { fields: document(value).fields } };
    return { stringValue: value };
  }
  return {
    name: `projects/${projectId}/databases/(default)/documents/${path}`,
    updateTime,
    fields: Object.fromEntries(Object.entries(values).map(([key, value]) => [key, field(value)])),
  };
}

function mockFetch(t, {
  members = ['ana', 'bia'],
  addedBy = 'ana',
  partnerCouple = coupleId,
  deviceTokens = ['first', 'second'],
  legacy = 'legacy',
  comment,
  deadToken,
} = {}) {
  const messages = [];
  const cleanups = [];
  const reads = [];
  const calls = t.mock.method(globalThis, 'fetch', async (input, options = {}) => {
    const url = new URL(input);
    if (url.href === 'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com') {
      return Response.json({ keys: [jwk] });
    }
    if (url.href === 'https://oauth2.googleapis.com/token') {
      const [head, claims, signature] = options.body.get('assertion').split('.');
      assert.equal(options.body.get('grant_type'), 'urn:ietf:params:oauth:grant-type:jwt-bearer');
      assert.equal(JSON.parse(Buffer.from(claims, 'base64url')).iss, 'test@example.com');
      assert.ok(await crypto.subtle.verify(algorithm.name, publicKey, Buffer.from(signature, 'base64url'), Buffer.from(`${head}.${claims}`)));
      return Response.json({ access_token: 'access', expires_in: 3600 });
    }
    assert.equal(options.headers.Authorization, 'Bearer access');
    if (url.href === `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`) {
      const { message } = JSON.parse(options.body);
      assert.equal(options.method, 'POST');
      messages.push(message);
      if (message.token === deadToken) {
        return Response.json({ error: { details: [{ errorCode: 'UNREGISTERED' }] } }, { status: 404 });
      }
      return Response.json({ name: 'sent' });
    }

    assert.equal(url.origin, 'https://firestore.googleapis.com');
    const path = url.pathname.split('/documents/')[1];
    if (options.method === 'DELETE' || options.method === 'PATCH') {
      assert.equal(url.searchParams.get('currentDocument.updateTime'), updateTime);
      cleanups.push({ path, method: options.method, body: options.body, mask: url.searchParams.get('updateMask.fieldPaths') });
      return Response.json({});
    }
    reads.push(path);
    switch (path) {
      case 'couples/couple':
        return Response.json(document({ members, memberNames: { ana: 'Ana' } }));
      case 'couples/couple/watchlist/movie_550':
        return Response.json(document({
          addedBy,
          title: 'Clube da Luta',
          reactions: { ana: { value: 'liked' }, bia: { value: 'nope' } },
          verdicts: { ana: { value: 'loved' } },
          comments: { bia: { text: 'Comentário da Bia' }, ...(comment && { ana: { text: comment } }) },
          verdictComments: { ana: { text: 'a'.repeat(130) } },
        }));
      case 'users/ana':
        return Response.json(document({ name: 'Ana do perfil' }));
      case 'users/bia':
        return Response.json(document({ coupleId: partnerCouple, fcmToken: legacy }));
      case 'users/bia/devices': {
        const index = Number(url.searchParams.get('pageToken') ?? 0);
        const token = deviceTokens[index];
        return Response.json({
          documents: token ? [document({ token }, `users/bia/devices/device-${index}`)] : [],
          nextPageToken: index + 1 < deviceTokens.length ? String(index + 1) : undefined,
        });
      }
      default:
        assert.fail(`Unexpected request to ${url}`);
    }
  });
  return { calls, messages, cleanups, reads };
}

async function notify(event = 'added', { token, isVerdict = false, ...overrides } = {}) {
  const request = new Request('https://worker.example/notify', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token ?? await idToken()}` },
    body: JSON.stringify({ coupleId, itemId, event, isVerdict, ...overrides }),
  });
  return worker.fetch(request, env);
}

test('rejects malformed, expired, foreign and incorrectly signed ID tokens', async (t) => {
  const { calls, reads } = mockFetch(t);
  const now = Math.floor(Date.now() / 1000);
  for (const token of [
    'bad', await idToken({ exp: now - 1 }), await idToken({ aud: 'other' }),
    await idToken({ iss: 'https://example.com' }), await idToken({ sub: '' }),
    await idToken({}, true),
  ]) {
    assert.equal((await notify('added', { token })).status, 401);
  }
  assert.equal(calls.mock.callCount(), 1);
  assert.deepEqual(reads, []);
});

test('rejects unsafe IDs and responds to the browser preflight', async (t) => {
  const { reads } = mockFetch(t);
  assert.equal((await notify('added', { itemId: '../elsewhere' })).status, 400);
  assert.equal((await notify('added', { coupleId: '..' })).status, 400);
  assert.deepEqual(reads, []);
  const preflight = await worker.fetch(new Request('https://worker.example/notify', { method: 'OPTIONS' }), env);
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), '*');
  assert.match(preflight.headers.get('Access-Control-Allow-Headers'), /Authorization/i);
});

test('rejects callers outside the couple', async (t) => {
  const { messages, reads } = mockFetch(t, { members: ['bia'] });
  assert.equal((await notify()).status, 403);
  assert.deepEqual(reads, ['couples/couple']);
  assert.deepEqual(messages, []);
});

test('skips a recipient whose profile points to another couple', async (t) => {
  const { messages } = mockFetch(t, { partnerCouple: 'other' });
  assert.equal((await notify()).status, 204);
  assert.deepEqual(messages, []);
});

test('added uses the stored title and author, with Android and APNs delivery on every page', async (t) => {
  const { messages } = mockFetch(t);
  assert.equal((await notify('added', { title: 'Texto do cliente' })).status, 204);
  assert.deepEqual(messages.map(({ token }) => token), ['first', 'second']);
  for (const { notification, android, apns, data } of messages) {
    assert.deepEqual(notification, {
      title: 'Sessão Dupla',
      body: 'Ana do perfil adicionou "Clube da Luta" à lista de vocês',
    });
    assert.deepEqual(android, { priority: 'high' });
    assert.deepEqual(apns, { headers: { 'apns-priority': '10' }, payload: { aps: { sound: 'default' } } });
    assert.equal(data, undefined);
  }
});

test('added rejects an item added by someone else', async (t) => {
  const { messages } = mockFetch(t, { addedBy: 'bia' });
  assert.equal((await notify()).status, 403);
  assert.deepEqual(messages, []);
});

test('reaction and verdict use the current reaction of the authenticated user', async (t) => {
  const { messages } = mockFetch(t, { deviceTokens: ['first'] });
  assert.equal((await notify('reaction')).status, 204);
  assert.equal((await notify('reaction', { isVerdict: true })).status, 204);
  assert.deepEqual(messages.map(({ notification, data }) => ({ notification, data })), [
    { notification: { title: 'Ana reagiu 👍', body: 'Clube da Luta' }, data: { type: 'item_reaction', coupleId, itemId } },
    { notification: { title: 'Ana deu o veredito 😍', body: 'Clube da Luta' }, data: { type: 'item_verdict', coupleId, itemId } },
  ]);
});

test('comment uses the stored text and the regular comment payload', async (t) => {
  const { messages } = mockFetch(t, { deviceTokens: ['first'], comment: 'Quero ver' });
  assert.equal((await notify('comment', { text: 'Texto do cliente' })).status, 204);
  assert.equal(messages.length, 1);
  assert.deepEqual(messages[0].notification, {
    title: 'Ana comentou: Clube da Luta',
    body: 'Quero ver',
  });
  assert.deepEqual(messages[0].data, { type: 'item_comment', coupleId, itemId });
});

test('comment skips missing own text and sends the stored verdict comment with the legacy token', async (t) => {
  const { messages } = mockFetch(t, { deviceTokens: [] });
  assert.equal((await notify('comment', { text: 'Texto do cliente' })).status, 204);
  assert.deepEqual(messages, []);
  assert.equal((await notify('comment', { isVerdict: true })).status, 204);
  assert.equal(messages.length, 1);
  assert.equal(messages[0].token, 'legacy');
  assert.deepEqual(messages[0].notification, {
    title: 'Ana comentou depois de ver: Clube da Luta',
    body: `${'a'.repeat(120)}…`,
  });
  assert.deepEqual(messages[0].data, { type: 'item_verdict_comment', coupleId, itemId });
});

test('deletes an unregistered device and still sends to the other device', async (t) => {
  const { messages, cleanups } = mockFetch(t, { deadToken: 'first' });
  assert.equal((await notify()).status, 204);
  assert.equal(messages.length, 2);
  assert.equal(cleanups.length, 1);
  assert.equal(cleanups[0].path, 'users/bia/devices/device-0');
  assert.equal(cleanups[0].method, 'DELETE');
});

test('clears an unregistered legacy token without changing other user fields', async (t) => {
  const { cleanups } = mockFetch(t, { deviceTokens: [], deadToken: 'legacy' });
  assert.equal((await notify()).status, 204);
  assert.equal(cleanups.length, 1);
  assert.equal(cleanups[0].path, 'users/bia');
  assert.equal(cleanups[0].method, 'PATCH');
  assert.equal(cleanups[0].mask, 'fcmToken');
  assert.deepEqual(JSON.parse(cleanups[0].body), { fields: { fcmToken: { nullValue: null } } });
});
