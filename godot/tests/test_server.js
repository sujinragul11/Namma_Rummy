'use strict';
// The backend for the Godot tests: the real server code (the Cloudflare Worker, run on this PC
// by wrangler), on its own port and its own database, able to deal fixed hands so that a test
// knows which cards it holds.
//
//   node tests/test_server.js --fresh --port=3101 --db=My_Rummy_test --rig-flag=<file>
//
// --fresh      drop and re-create the database first
// --forget-games  start as if the games of the previous run had been lost: their players
//              then sit at tables this server knows nothing about (tests/server_restart)
// --rig-flag   while this file exists, deals are fixed. What is in the file names the deal:
//                closed         the hands in CLOSED_DEAL (backend/src/testing/test-worker.js),
//                               for the Close Joker test
//                anything else  the deck as it comes out of the box, with the first card (A♠) cut
// --outage-flag  while this file exists, checking a login fails the way it does when the
//              database does not answer (tests/session_e2e: the app must stay logged in)
// --sms-code=123456  sign-up and password reset ask for an SMS code, and this one is right
//              for every number (tests/phone_tour). Without it numbers are not verified.
//              No real SMS is ever sent from here, whatever backend/.env says.
// --sms-resend=2     seconds a number waits before another code (default 30)
// --donkey-deal=<file>  while this file exists, Donkey Master deals the pack unshuffled
//              (♠ 2 to A, then ♥, ♣, ♦, one card to each seat in turn), so a test knows the
//              hands: with two players seat 0 gets 2♠ 4♠ ... A♠ ... and leads the A♠
// --bot-seconds=2  computer players fill a Play Now / Play Online table after this many
//              seconds of waiting. Without it they never do here, whatever the live default
//              (10 s), so the tests of searching see only their own players.
// The tests are given the same flags and create and remove the files themselves; this
// launcher tells the server which of them exist (POST /__test/flags) as soon as they change.
//
// The server's settings (NEXT_ROUND_SECONDS=2, DONKEY_TURN_SECONDS=600, ...) are taken from
// this launcher's environment, as before: every name the server code reads is passed on.
// Stop the server with Ctrl+C; killing this process stops it too. It refuses the real port
// and any database not named ..._test.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const BACKEND = path.join(__dirname, '..', '..', 'backend');

function option(name, fallback) {
  const prefix = `--${name}=`;
  const found = process.argv.find((argument) => argument.startsWith(prefix));
  return found ? found.slice(prefix.length) : fallback;
}

const port = option('port', '3101');
const database = option('db', 'My_Rummy_test');
const rigFlag = option('rig-flag', '');
const outageFlag = option('outage-flag', '');
const donkeyFlag = option('donkey-deal', '');

if (port === '3001' || !database.endsWith('_test')) {
  console.error('Refusing to run: use a port other than 3001 and a database whose name ends in _test.');
  process.exit(1);
}

process.chdir(BACKEND);
require(path.join(BACKEND, 'node_modules', 'dotenv')).config();
process.env.DB_NAME = database; // for --fresh and --forget-games below
// Only the local database: never a DATABASE_URL, which could be the live one
delete process.env.DATABASE_URL;

// The names of the settings the server code reads: process.env.NAME and seconds('NAME', ...)
function settingNames() {
  const names = new Set();
  const visit = (folder) => {
    for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
      const place = path.join(folder, entry.name);
      if (entry.isDirectory()) visit(place);
      else if (entry.name.endsWith('.js')) {
        const source = fs.readFileSync(place, 'utf8');
        for (const match of source.matchAll(/process\.env\.([A-Z][A-Z0-9_]*)|seconds\('([A-Z][A-Z0-9_]*)'/g)) {
          names.add(match[1] || match[2]);
        }
      }
    }
  };
  visit(path.join(BACKEND, 'src'));
  return names;
}

// What the server gets as its environment, written as a .env file for wrangler
function writeSettings() {
  const settings = {};
  for (const name of settingNames()) {
    if (process.env[name] !== undefined) settings[name] = process.env[name];
  }
  Object.assign(settings, {
    NODE_ENV: 'development',
    DB_NAME: database,
    DATABASE_URL: '',
    // No real SMS from a test server
    TWILIO_ACCOUNT_SID: '',
    TWILIO_AUTH_TOKEN: '',
    TWILIO_VERIFY_SERVICE_SID: '',
    SMS_TEST_CODE: option('sms-code', ''),
    MATCH_BOT_SECONDS: option('bot-seconds', 'off'),
  });
  if (option('sms-resend', '')) settings.SMS_RESEND_SECONDS = option('sms-resend', '');
  const file = path.join(os.tmpdir(), `rummy-test-server-${port}.env`);
  const quote = (value) => JSON.stringify(String(value)); // dotenv reads \n and \" in double quotes
  fs.writeFileSync(file, Object.entries(settings).map(([name, value]) => `${name}=${quote(value)}`).join('\n') + '\n');
  return file;
}

function pgClient(name) {
  const { Client } = require(path.join(BACKEND, 'node_modules', 'pg'));
  return new Client({
    host: process.env.DB_HOST,
    port: process.env.DB_PORT,
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    database: name,
  });
}

async function freshDatabase() {
  const client = pgClient('postgres');
  await client.connect();
  try {
    await client.query(`DROP DATABASE IF EXISTS "${database}" WITH (FORCE)`);
    await client.query(`CREATE DATABASE "${database}"`);
  } finally {
    await client.end();
  }
  execFileSync(process.execPath, ['src/database/migrate.js'], { cwd: BACKEND, env: process.env, stdio: 'inherit' });
}

// Throws away what the previous run kept of its games in progress.
async function forgetGames() {
  const client = pgClient(database);
  await client.connect();
  try {
    await client.query('UPDATE games SET snapshot = NULL');
  } finally {
    await client.end();
  }
}

// Which flag files exist, as the server is to know it
function flagState() {
  let rig = '';
  if (rigFlag && fs.existsSync(rigFlag)) rig = fs.readFileSync(rigFlag, 'utf8').trim() || 'plain';
  return JSON.stringify({
    rig,
    donkey: Boolean(donkeyFlag) && fs.existsSync(donkeyFlag),
    outage: Boolean(outageFlag) && fs.existsSync(outageFlag),
  });
}

// Tells the server whenever a flag file appears, changes or goes
async function followFlags(url) {
  let told = '';
  for (;;) {
    const state = flagState();
    if (state !== told) {
      try {
        const response = await fetch(new URL('/__test/flags', url), { method: 'POST', body: state });
        if (response.ok) told = state;
      } catch (error) {
        // the server is starting or stopping: try again
      }
    }
    await new Promise((resolve) => setTimeout(resolve, 15));
  }
}

// Waits until nothing listens on the port any more (a server killed a moment ago)
async function portIsFree() {
  const net = require('net');
  for (let tries = 0; tries < 100; tries++) {
    const free = await new Promise((resolve) => {
      const probe = net.createServer().once('error', () => resolve(false)).once('listening', () => probe.close(() => resolve(true)));
      probe.listen(Number(port), '127.0.0.1');
    });
    if (free) return;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`port ${port} is in use`);
}

(async () => {
  if (process.argv.includes('--fresh')) await freshDatabase();
  if (process.argv.includes('--forget-games')) await forgetGames();
  console.log(`Test server: port ${port}, database ${database}${rigFlag ? `, rig flag ${rigFlag}` : ''}${outageFlag ? `, outage flag ${outageFlag}` : ''}`);

  // A fresh Durable Object each run, as a restarted Node server had nothing but the database.
  // The folder of a server killed a moment ago may still be locked: each run gets its own,
  // and those of earlier runs go when they can.
  const prefix = `rummy-test-server-${port}-state-`;
  for (const old of fs.readdirSync(os.tmpdir()).filter((name) => name.startsWith(prefix))) {
    try {
      fs.rmSync(path.join(os.tmpdir(), old), { recursive: true, force: true });
    } catch (error) {
      // still in use: next time
    }
  }
  const state = path.join(os.tmpdir(), `${prefix}${process.pid}`);
  await portIsFree();

  process.env.WRANGLER_SEND_METRICS = 'false';
  process.env.WRANGLER_HIDE_BANNER = 'true';
  const { unstable_startWorker } = require(path.join(BACKEND, 'node_modules', 'wrangler'));
  // Run here, in this process: wrangler's workerd ends with it, however this process ends
  const worker = await unstable_startWorker({
    config: path.join(BACKEND, 'wrangler.jsonc'),
    entrypoint: path.join(BACKEND, 'src', 'testing', 'test-worker.js'),
    envFiles: [writeSettings()],
    dev: {
      server: { hostname: '127.0.0.1', port: Number(port) },
      inspector: false,
      persist: state,
      watch: false, // another session saving a backend file must not restart a test's server
      logLevel: 'log',
    },
  });
  await worker.ready;
  const url = String(await worker.url);
  followFlags(url);
  console.log(`🚀 Server running on port ${port}`);

  const stop = async () => {
    try {
      await worker.dispose();
    } finally {
      process.exit(0);
    }
  };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
})().catch((error) => {
  console.error('Test server error:', error.message);
  process.exit(1);
});
