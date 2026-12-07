import { createServer } from 'node:http';
import { mkdir, readFile, readdir, rename, unlink, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';

const directory = process.env.KNOCKBACK_RELAY_DATA || join(homedir(), '.knockback-relay');
const host = process.env.KNOCKBACK_RELAY_HOST || '127.0.0.1';
const port = Number(process.env.KNOCKBACK_RELAY_PORT || 47819);
const lifetime = 7 * 24 * 60 * 60 * 1000;
const maxBytes = 2_048;
const mailboxLimit = 80;
const globalLimit = 10_000;
const boxes = new Map();
const clients = new Map();
const route = /^\/v1\/boxes\/([a-f0-9]{64})(?:\/([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}))?$/;
let size = 0;
let mutations = Promise.resolve();

function serialize(action) {
  const job = mutations.then(action);
  mutations = job.catch(() => {});
  return job;
}

function reply(response, status, body = '', type = 'text/plain; charset=utf-8') {
  response.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
  response.end(body);
}

function limited(ip) {
  const now = Date.now();
  const recent = clients.get(ip);
  if (!recent || recent.until <= now) {
    if (!recent && clients.size >= 5_000) return true;
    clients.set(ip, { until: now + 60_000, count: 1 });
    return false;
  }
  return ++recent.count > 900;
}

function fileName(address, id) {
  return join(directory, `${address}_${id}.json`);
}

async function remove(address, id) {
  const box = boxes.get(address);
  if (!box?.has(id)) return;
  await unlink(fileName(address, id)).catch(error => {
    if (error.code !== 'ENOENT') throw error;
  });
  box.delete(id);
  size -= 1;
  if (box.size === 0) boxes.delete(address);
}

async function purge() {
  const limit = Date.now() - lifetime;
  for (const [address, box] of boxes) {
    for (const [id, entry] of box) {
      if (entry.receivedAt <= limit) await remove(address, id);
    }
  }
  for (const [ip, recent] of clients) {
    if (recent.until <= Date.now()) clients.delete(ip);
  }
}

async function insert(address, id, sealed) {
  const box = boxes.get(address) || new Map();
  if (box.has(id)) return 204;
  if (box.size >= mailboxLimit || size >= globalLimit) return 507;
  const entry = { id, sealed, receivedAt: Date.now() };
  const temporary = join(directory, `.${randomUUID()}.tmp`);
  try {
    await writeFile(temporary, JSON.stringify(entry), { mode: 0o600, flag: 'wx' });
    await rename(temporary, fileName(address, id));
  } catch (error) {
    await unlink(temporary).catch(() => {});
    throw error;
  }
  box.set(id, entry);
  boxes.set(address, box);
  size += 1;
  return 201;
}

async function relay(request, response) {
  if (limited(request.socket.remoteAddress)) return reply(response, 429, 'Retry later.\n');
  if (request.method === 'GET' && request.url === '/healthz') return reply(response, 200, 'knockback-relay/1\n');
  const [, address, id] = route.exec(request.url) || [];
  if (!address) return reply(response, 404);
  if (!id && request.method === 'GET') {
    const entries = Array.from(boxes.get(address)?.values() || [])
      .filter(entry => entry.receivedAt > Date.now() - lifetime)
      .sort((a, b) => a.receivedAt - b.receivedAt)
      .slice(0, 35)
      .map(({ id, sealed }) => ({ id, sealed }));
    return reply(response, 200, JSON.stringify(entries), 'application/json');
  }
  if (id && request.method === 'DELETE') {
    await serialize(() => remove(address, id));
    return reply(response, 204);
  }
  if (!id || request.method !== 'PUT') return reply(response, 405);
  if (request.headers['content-type'] !== 'application/octet-stream') return reply(response, 415);
  if (Number(request.headers['content-length']) > maxBytes) return reply(response, 413);
  const chunks = [];
  let length = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    length += chunk.length;
    if (length > maxBytes) {
      response.setHeader('Connection', 'close');
      request.resume();
      return reply(response, 413);
    }
    chunks.push(chunk);
  }
  if (length < 29) return reply(response, 400);
  const status = await serialize(() => insert(address, id, Buffer.concat(chunks).toString('base64')));
  return reply(response, status);
}

await mkdir(directory, { recursive: true, mode: 0o700 });
for (const file of await readdir(directory)) {
  const match = /^([a-f0-9]{64})_([a-f0-9-]{36})\.json$/.exec(file);
  if (!match) continue;
  const [, address, id] = match;
  if (!route.test(`/v1/boxes/${address}/${id}`)) continue;
  try {
    const entry = JSON.parse(await readFile(join(directory, file), 'utf8'));
    if (entry.id !== id || typeof entry.sealed !== 'string' || entry.sealed.length > 2_732 ||
        !Number.isFinite(entry.receivedAt)) continue;
    const box = boxes.get(address) || new Map();
    box.set(id, entry);
    boxes.set(address, box);
    size += 1;
  } catch {
    console.error('Skipping an unreadable queued knock.');
  }
}
await purge();
setInterval(() => serialize(purge).catch(() => console.error('Relay expiry failed.')), 60_000).unref();

const server = createServer((request, response) => {
  relay(request, response).catch(() => {
    if (!response.headersSent) reply(response, 500);
    else response.destroy();
  });
});
server.requestTimeout = 10_000;
server.headersTimeout = 7_000;
server.listen(port, host, () => console.log(`Knockback relay listening on http://${host}:${server.address().port}`));
