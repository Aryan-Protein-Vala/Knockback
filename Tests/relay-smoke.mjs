import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, mkdir, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';

const temporary = await mkdtemp(join(process.cwd(), 'build', 'smoke-'));
const fixture = join(temporary, 'db2');
await mkdir(fixture);

async function start() {
  const processHandle = spawn(process.execPath, ['Relay/server.mjs'], {
    env: { ...process.env, KNOCKBACK_RELAY_DATA: join(temporary, 'mail'), KNOCKBACK_RELAY_PORT: '0' },
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  const origin = await new Promise((resolve, reject) => {
    let line = '';
    processHandle.stdout.on('data', chunk => {
      line += chunk;
      const match = /http:\/\/127\.0\.0\.1:\d+/.exec(line);
      if (match) resolve(match[0]);
    });
    processHandle.once('error', reject);
    processHandle.once('exit', code => reject(new Error(`Relay exited before listening (${code}).`)));
  });
  return { processHandle, origin };
}

async function stop(relay) {
  if (relay.processHandle.exitCode !== null) return;
  const stopped = once(relay.processHandle, 'exit');
  relay.processHandle.kill();
  await stopped;
}

let relay;
try {
  relay = await start();
  const smoke = spawn(process.argv[2], [relay.origin, fixture], { stdio: 'inherit' });
  const [code, signal] = await once(smoke, 'exit');
  assert.equal(code, 0, signal || 'Swift smoke test failed');

  const location = `/v1/boxes/${'a'.repeat(64)}/${randomUUID()}`;
  const request = { method: 'PUT', headers: { 'Content-Type': 'application/octet-stream' } };
  assert.equal((await fetch(relay.origin + location, { ...request, body: Buffer.alloc(4096) })).status, 413);
  assert.equal((await fetch(relay.origin + location, { ...request, body: Buffer.alloc(29) })).status, 201);
  await stop(relay);

  relay = await start();
  const mailbox = relay.origin + location.slice(0, location.lastIndexOf('/'));
  let messages = await (await fetch(mailbox)).json();
  assert.equal(messages.length, 1);
  assert.equal((await fetch(relay.origin + location, { method: 'DELETE' })).status, 204);
  messages = await (await fetch(mailbox)).json();
  assert.deepEqual(messages, []);
  console.log('Passed relay body limits and queued delivery across a restart.');
} finally {
  if (relay) await stop(relay);
  await rm(temporary, { recursive: true, force: true });
}
