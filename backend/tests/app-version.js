// The update check, against a running test server: GET /api/app/version, the script that
// announces a release (src/database/app-version.js, what set-app-version.bat runs), and the
// message sent to the app that cannot ask (1.0.7, which connects without naming its version).
//   APP_RELEASE_CACHE_SECONDS=0 node ../godot/tests/test_server.js --fresh --port=3611 --db=My_Rummy_upd_test
//   node tests/app-version.js --url=http://127.0.0.1:3611 --db=My_Rummy_upd_test
// The server must be a test server started with APP_RELEASE_CACHE_SECONDS=0, so that what the
// script writes is seen at once. This writes to the database it is given, so it refuses any
// whose name does not end in _test. Takes about 40 seconds.
const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const option = (name, fallback) => {
  const found = process.argv.find((arg) => arg.startsWith(`--${name}=`));
  return found ? found.slice(name.length + 3) : fallback;
};
const URL_BASE = option('url', 'http://127.0.0.1:3611');
const DB_NAME = option('db', '');
const WS_URL = URL_BASE.replace(/^http/, 'ws') + '/socket.io/?EIO=4&transport=websocket';
const PLAY_STORE = 'https://play.google.com/store/apps/details?id=app.nammarummy.com';
const NOTICE = '42["matchFailed"';

if (!DB_NAME.endsWith('_test')) {
  console.error('Give the test server\'s database with --db=<name>_test');
  process.exit(1);
}

let checks = 0;
const check = (condition, message) => { assert.ok(condition, message); checks++; };
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// The script set-app-version.bat runs, on the test database
function announce(...words) {
  const env = { ...process.env, DB_NAME };
  delete env.DATABASE_URL;
  const run = spawnSync(process.execPath, [path.join(__dirname, '..', 'src', 'database', 'app-version.js'), ...words], {
    env, encoding: 'utf8', cwd: path.join(__dirname, '..'),
  });
  return { code: run.status, output: `${run.stdout}${run.stderr}` };
}

async function versionCheck(platform, version) {
  const query = new URLSearchParams({ platform, version });
  const response = await fetch(`${URL_BASE}/api/app/version?${query}`);
  assert.equal(response.status, 200);
  return response.json();
}

let accounts = 0;
async function login() {
  accounts += 1;
  const stamp = Date.now().toString(36) + accounts;
  const phone = '9' + String(Date.now() + accounts).slice(-9);
  const response = await fetch(`${URL_BASE}/api/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: `upd${stamp}`, phone, password: 'secret12' }),
  });
  const body = await response.json();
  assert.equal(response.status, 201, JSON.stringify(body));
  return body.token;
}

// A game connection that keeps every packet; `auth` is what the app sends when it connects
async function connected(auth) {
  const ws = new WebSocket(WS_URL);
  const packets = [];
  ws.addEventListener('message', (event) => {
    const packet = String(event.data);
    if (packet === '2') ws.send('3'); // the heartbeat
    packets.push(packet);
  });
  const until = async (test, what) => {
    for (const end = Date.now() + 8000; Date.now() < end; await sleep(50)) {
      const found = packets.find(test);
      if (found) return found;
    }
    throw new Error(`timed out waiting for ${what}`);
  };
  await until((p) => p.startsWith('0'), 'the open packet');
  ws.send('40' + JSON.stringify(auth));
  await until((p) => p.startsWith('40'), 'the connect answer');
  return { ws, packets, until };
}

// The update message a connection got within `ms`, or null
async function noticeWithin(connection, ms) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) {
    const packet = connection.packets.find((p) => p.startsWith(NOTICE));
    if (packet) return JSON.parse(packet.slice(2))[1].message;
  }
  return null;
}

(async () => {
  // Nothing announced: nobody is asked
  let answer = await versionCheck('android', '1.0.7');
  check(answer.updateAvailable === false && answer.updateRequired === false, 'no release announced: no update');
  check(answer.latestVersion === null && answer.storeUrl === null, 'no release announced: no version, no store');
  let run = announce();
  check(run.code === 0 && /android: nothing announced/.test(run.output), 'the script shows that nothing is announced');

  // 1.0.8 is out
  run = announce('android', '1.0.8');
  check(run.code === 0 && /latest 1\.0\.8, every version may play/.test(run.output), `the script announces 1.0.8: ${run.output}`);
  answer = await versionCheck('android', '1.0.7');
  check(answer.updateAvailable === true && answer.updateRequired === false, '1.0.7 is offered the update');
  check(answer.latestVersion === '1.0.8' && answer.minimumVersion === null, 'the answer names 1.0.8');
  check(answer.storeUrl === PLAY_STORE, 'the Update button opens the Play Store page');
  check((await versionCheck('android', '1.0.8')).updateAvailable === false, '1.0.8 itself is not asked');
  check((await versionCheck('android', '1.0.10')).updateAvailable === false, '1.0.10 counts as newer than 1.0.8');
  check((await versionCheck('android', '1.0')).updateAvailable === true, '1.0 counts as older than 1.0.8');
  check((await versionCheck('ANDROID', '1.0.7')).updateAvailable === true, 'the platform in capitals');
  check((await versionCheck('android', 'beta')).updateAvailable === false, 'a version that is no number is not asked');
  check((await versionCheck('android', '')).updateAvailable === false, 'no version: not asked');
  check((await versionCheck('windows', '1.0.7')).updateAvailable === false, 'a PC is not asked');
  check((await versionCheck('ios', '1.0.7')).updateAvailable === false, 'iOS: nothing announced there');

  // The script refuses what makes no sense, and changes nothing then
  check(announce('android', 'soon').code === 1, 'a version that is no number is refused');
  check(announce('android', '1.0.8', '--minimum', '2.0').code === 1, 'an oldest version above the latest is refused');
  check(announce('windows', '1.0.8').code === 1, 'an unknown platform is refused');
  check(announce('android', '1.0.8', '--store-url', 'nowhere').code === 1, 'a store address that is no address is refused');
  check(announce('android', '1.0.8', '--colour', 'red').code === 1, 'an unknown option is refused');
  check((await versionCheck('android', '1.0.7')).latestVersion === '1.0.8', 'the refusals changed nothing');

  // The app that cannot ask: told a moment after connecting, once
  const first = await login();
  const old = await connected({ token: first });
  let message = await noticeWithin(old, 7000);
  check(message !== null, 'an app that names no version is told');
  check(message.includes('(1.0.8)') && message.includes('Play Store') && message.includes('coins'), `what it is told: ${message}`);
  old.ws.close();
  const again = await connected({ token: first });
  check((await noticeWithin(again, 5000)) === null, 'told once an hour, not at every connection');
  again.ws.close();

  // From 1.0.8 the app asks for itself: no message
  const current = await connected({ token: await login(), app: { version: '1.0.8', platform: 'android' } });
  check((await noticeWithin(current, 5000)) === null, 'an app that names its version is not sent the message');
  current.ws.close();

  // Not while seated at a table
  const seatedToken = await login();
  const seated = await connected({ token: seatedToken, app: { version: '1.0.8', platform: 'android' } });
  seated.ws.send('4211' + JSON.stringify(['createGame', { gameType: 'points', maxPlayers: 2 }]));
  const reply = JSON.parse((await seated.until((p) => p.startsWith('4311'), 'the createGame reply')).slice(4));
  check(reply[0].ok === true, 'a table opened');
  const seatedOld = await connected({ token: seatedToken });
  check((await noticeWithin(seatedOld, 5000)) === null, 'a player at a table is not interrupted');
  seated.ws.send('4212' + JSON.stringify(['leaveGame', {}]));
  await seated.until((p) => p.startsWith('4312'), 'the leaveGame reply');
  seated.ws.close();
  seatedOld.ws.close();

  // Below the oldest version allowed: required, and the message says so
  run = announce('android', '1.0.8', '--minimum', '1.0.8');
  check(run.code === 0 && /older than 1\.0\.8 must update/.test(run.output), 'the script makes 1.0.8 the oldest allowed');
  answer = await versionCheck('android', '1.0.7');
  check(answer.updateAvailable === true && answer.updateRequired === true, '1.0.7 must update');
  check((await versionCheck('android', '1.0.8')).updateRequired === false, '1.0.8 may play');
  const tooOld = await connected({ token: await login() });
  message = await noticeWithin(tooOld, 7000);
  check(message !== null && message.includes('too old'), `the old app is told it must update: ${message}`);
  tooOld.ws.close();

  // Without --minimum the oldest allowed stays; --minimum none lifts it
  run = announce('android', '1.0.9');
  check(run.code === 0 && /latest 1\.0\.9, older than 1\.0\.8 must update/.test(run.output), 'a new latest keeps the oldest allowed');
  run = announce('android', '1.0.9', '--minimum', 'none');
  check(run.code === 0 && /every version may play/.test(run.output), '--minimum none lifts it');
  check((await versionCheck('android', '1.0.7')).updateRequired === false, 'then 1.0.7 may play again');

  // Another store page, then back to the Play Store
  run = announce('android', '1.0.9', '--store-url', 'https://example.com/namma-rummy');
  check((await versionCheck('android', '1.0.7')).storeUrl === 'https://example.com/namma-rummy', 'the store address can be changed');
  run = announce('android', '1.0.9');
  check((await versionCheck('android', '1.0.7')).storeUrl === 'https://example.com/namma-rummy', 'and stays without --store-url');
  run = announce('android', '1.0.9', '--store-url', 'none');
  check((await versionCheck('android', '1.0.7')).storeUrl === PLAY_STORE, '--store-url none: the Play Store page again');

  // The latest release is 1.0.7 itself: the old app is not told anything
  announce('android', '1.0.7');
  const upToDate = await connected({ token: await login() });
  check((await noticeWithin(upToDate, 5000)) === null, 'nothing newer than 1.0.7: no message');
  upToDate.ws.close();

  console.log(`✅ ${checks} checks passed`);
  process.exit(0);
})().catch((error) => {
  console.error(`❌ After ${checks} checks: ${error.message}`);
  process.exit(1);
});
