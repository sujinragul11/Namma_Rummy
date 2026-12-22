// The game connection's protocol (src/realtime/SocketServer.js), packet by packet, against a
// running test server: what the apps' Socket.IO clients rely on, and what a broken or hostile
// client must not get away with.
//   node tests/socket-protocol.js --url=http://127.0.0.1:3101
// The server must be a test server (godot/tests/test_server.js): this registers an account.
// Checks: long polling and other protocol versions refused; the Engine.IO open packet; a
// connection without a login or with an ended one refused with the code the apps read; a
// login accepted; replies to requests by id; events reserved by Socket.IO, broken packets
// and unknown namespaces end the connection or are refused; the heartbeat, and a connection
// that stops answering it closed. Takes about a minute (the heartbeat is 25 s).
const assert = require('node:assert/strict');

const option = (name, fallback) => {
  const found = process.argv.find((arg) => arg.startsWith(`--${name}=`));
  return found ? found.slice(name.length + 3) : fallback;
};
const URL_BASE = option('url', 'http://127.0.0.1:3101');
const WS_URL = URL_BASE.replace(/^http/, 'ws') + '/socket.io/?EIO=4&transport=websocket';

let checks = 0;
const check = (condition, message) => { assert.ok(condition, message); checks++; };

// A raw WebSocket that keeps what arrives, so the test can wait for a packet
function open() {
  const ws = new WebSocket(WS_URL);
  const state = { ws, packets: [], closed: false, waiters: [] };
  const wake = () => { for (const waiter of state.waiters.splice(0)) waiter(); };
  ws.addEventListener('message', (event) => { state.packets.push(String(event.data)); wake(); });
  ws.addEventListener('close', () => { state.closed = true; wake(); });
  return state;
}

// The first packet that `test` accepts (removed from the list), or an error after `ms`
async function next(state, test, ms = 8000, what = 'a packet') {
  const end = Date.now() + ms;
  for (;;) {
    const index = state.packets.findIndex(test);
    if (index !== -1) return state.packets.splice(index, 1)[0];
    if (state.closed) throw new Error(`closed while waiting for ${what}`);
    const left = end - Date.now();
    if (left <= 0) throw new Error(`timed out waiting for ${what}`);
    await new Promise((resolve) => {
      state.waiters.push(resolve);
      setTimeout(resolve, left);
    });
  }
}

async function closedWithin(state, ms) {
  const end = Date.now() + ms;
  while (!state.closed && Date.now() < end) await new Promise((resolve) => setTimeout(resolve, 50));
  return state.closed;
}

async function login() {
  const stamp = Date.now().toString(36);
  const phone = '9' + String(Date.now()).slice(-9);
  const response = await fetch(`${URL_BASE}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: `proto${stamp}`, phone, password: 'secret12' }),
  });
  const body = await response.json();
  assert.equal(response.status, 201, JSON.stringify(body));
  return body.token;
}

// A connection that has joined the game with this token
async function connected(token) {
  const state = open();
  await next(state, (p) => p.startsWith('0'), 8000, 'the open packet');
  state.ws.send('40' + JSON.stringify({ token }));
  await next(state, (p) => p.startsWith('40'), 8000, 'the connect answer');
  return state;
}

(async () => {
  // Long polling and old protocol versions are refused, as no app uses them
  let response = await fetch(`${URL_BASE}/socket.io/?EIO=4&transport=polling`);
  check(response.status === 400, 'polling refused');
  check((await response.json()).message === 'Transport unknown', 'polling refusal says why');
  response = await fetch(`${URL_BASE}/socket.io/?EIO=3&transport=websocket`);
  check(response.status === 400 && (await response.json()).code === 5, 'Engine.IO v3 refused');

  // The open packet
  const anonymous = open();
  const opened = JSON.parse((await next(anonymous, (p) => p.startsWith('0'), 8000, 'the open packet')).slice(1));
  check(typeof opened.sid === 'string' && opened.sid.length > 10, 'open packet has a session id');
  check(opened.pingInterval === 25000 && opened.pingTimeout === 20000, 'Socket.IO heartbeat timings');
  check(Array.isArray(opened.upgrades) && opened.upgrades.length === 0, 'no upgrades offered');

  // Without a login: refused with the code that makes the app show the login screen
  anonymous.ws.send('40{}');
  let refusal = JSON.parse((await next(anonymous, (p) => p.startsWith('44'))).slice(2));
  check(refusal.message === 'Authentication required' && refusal.data.code === 'session_ended', 'no token refused as session_ended');
  // ... and the same connection may try again with a login, as socket.io-client does
  const token = await login();
  anonymous.ws.send('40' + JSON.stringify({ token }));
  const accepted = JSON.parse((await next(anonymous, (p) => p.startsWith('40'))).slice(2));
  check(typeof accepted.sid === 'string', 'a retried connect with a login is accepted');
  anonymous.ws.close();

  // A token that is no login
  const stranger = open();
  await next(stranger, (p) => p.startsWith('0'));
  stranger.ws.send('40' + JSON.stringify({ token: 'not-a-login' }));
  refusal = JSON.parse((await next(stranger, (p) => p.startsWith('44'))).slice(2));
  check(refusal.data.code === 'session_ended', 'an unknown token refused as session_ended');
  stranger.ws.close();

  // Logged in: events arrive, and a request is answered under its id
  const player = await connected(token);
  const coins = JSON.parse((await next(player, (p) => p.startsWith('42["coins"'), 8000, 'the coins event')).slice(2));
  check(coins[1].coins === 50000, 'the balance arrives after connecting');
  player.ws.send('4217' + JSON.stringify(['createGame', { gameType: 'points', maxPlayers: 2 }]));
  const reply = JSON.parse((await next(player, (p) => p.startsWith('4317'), 8000, 'the reply')).slice(4));
  check(reply[0].ok === true && typeof reply[0].roomCode === 'string', 'reply carries the request id and the answer');
  player.ws.send('4218' + JSON.stringify(['joinGameByRoomCode', { roomCode: 'NOSUCH' }]));
  const failed = JSON.parse((await next(player, (p) => p.startsWith('4318'))).slice(4));
  check(failed[0].ok === false && typeof failed[0].error === 'string', 'a refused request is answered with ok false');
  player.ws.send('4219' + JSON.stringify(['leaveGame', {}]));
  await next(player, (p) => p.startsWith('4319'));

  // An event reserved by Socket.IO ends the connection instead of running 'disconnect' handlers
  player.ws.send('42' + JSON.stringify(['disconnect', {}]));
  check(await closedWithin(player, 3000), 'a reserved event name closes the connection');

  // Broken packets end the connection
  const broken = await connected(token);
  broken.ws.send('42[oops');
  check(await closedWithin(broken, 3000), 'a broken packet closes the connection');
  const notArray = await connected(token);
  notArray.ws.send('42{"name":"createGame"}');
  check(await closedWithin(notArray, 3000), 'an event that is not a list closes the connection');

  // Another namespace is refused, the connection stays
  const elsewhere = open();
  await next(elsewhere, (p) => p.startsWith('0'));
  elsewhere.ws.send('40/admin,{}');
  const nsRefusal = await next(elsewhere, (p) => p.startsWith('44/admin,'));
  check(JSON.parse(nsRefusal.slice('44/admin,'.length)).message === 'Invalid namespace', 'unknown namespace refused');
  check(!elsewhere.closed, 'the connection stays after a namespace refusal');
  elsewhere.ws.close();

  // The heartbeat: a ping within 25 s; a connection that answers stays, one that does not is closed
  const answering = await connected(token);
  const silent = await connected(token);
  await next(answering, (p) => p === '2', 30000, 'a ping');
  answering.ws.send('3');
  await next(silent, (p) => p === '2', 30000, 'a ping');
  check(await closedWithin(silent, 26000), 'a connection that does not answer the ping is closed');
  check(!answering.closed, 'a connection that answers the ping stays open');
  answering.ws.send('4220' + JSON.stringify(['chatHistory', {}]));
  await next(answering, (p) => p.startsWith('4320'), 8000, 'a reply after the heartbeat');
  check(true, 'requests still answered after a heartbeat');
  answering.ws.close();

  console.log(`\nsocket-protocol: ${checks} checks passed`);
  process.exit(0);
})().catch((error) => {
  console.error('socket-protocol FAILED:', error);
  process.exit(1);
});
