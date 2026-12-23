// The Pongal 2027 coins (models/FestivalGift.js, 'pongal-2027') credited to the real accounts:
// a copy of the live database's players, games and coin history from a local backup is put in a
// throwaway database, and every account connects on 14 January as the server would let it.
// Checks that each person gets 25,000 coins exactly once on top of what they had, that computer
// players get nothing, that logging in again pays nothing, and that nothing else about any
// account, game or earlier coin history changes. The live database is never touched.
//
//   node tests/pongal-gift.js [--db=My_Rummy_pongal_test] [--snapshot=<backup folder>] [--keep]
//
// The backup is a folder of CSV files made with psql's \copy ... CSV HEADER, by default the newest
// C:\Users\<you>\namma-rummy-backups\neon-*. The database is made anew from migrate.js and dropped
// at the end (--keep leaves it, to look at). Only a local database whose name ends in _test is
// ever used.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const option = (name, fallback) => {
  const found = process.argv.find((argument) => argument.startsWith(`--${name}=`));
  return found ? found.slice(name.length + 3) : fallback;
};
const DATABASE = option('db', 'My_Rummy_pongal_test');
const KEEP = process.argv.includes('--keep');
const BACKEND = path.join(__dirname, '..');
const BACKUPS = path.join(os.homedir(), 'namma-rummy-backups');
const PSQL = option('psql', 'C:\\Program Files\\PostgreSQL\\17\\bin\\psql.exe');

const newestBackup = () => {
  const folders = fs.existsSync(BACKUPS)
    ? fs.readdirSync(BACKUPS).filter((name) => name.startsWith('neon-')).sort()
    : [];
  return folders.length > 0 ? path.join(BACKUPS, folders[folders.length - 1]) : '';
};
const SNAPSHOT = option('snapshot', newestBackup());

require(path.join(BACKEND, 'node_modules', 'dotenv')).config({ path: path.join(BACKEND, '.env') });
delete process.env.DATABASE_URL; // never the live database
delete process.env.FESTIVAL_GIFT_NOW;
process.env.DB_NAME = DATABASE;
if (!DATABASE.endsWith('_test') || !['localhost', '127.0.0.1'].includes(process.env.DB_HOST)) {
  console.error(`Refusing to use ${DATABASE} on ${process.env.DB_HOST}: only a local *_test database`);
  process.exit(1);
}
if (!SNAPSHOT || !fs.existsSync(path.join(SNAPSHOT, 'users.csv'))) {
  console.error(`No backup with users.csv found (looked for ${SNAPSHOT || `${BACKUPS}\\neon-*`}); give one with --snapshot=`);
  process.exit(1);
}

const { Client } = require(path.join(BACKEND, 'node_modules', 'pg'));
const maintenance = () => new Client({
  host: process.env.DB_HOST,
  port: process.env.DB_PORT,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: 'postgres',
});

const IST = (text) => Date.parse(`${text}+05:30`);
const JAN_13_LAST = IST('2027-01-13T23:59:59');
const JAN_14 = IST('2027-01-14T00:00:00');
const JAN_14_MORNING = IST('2027-01-14T09:30:00');
const JAN_14_EVENING = IST('2027-01-14T19:00:00');
const JAN_15_LAST = IST('2027-01-15T23:59:59');
const JAN_16 = IST('2027-01-16T00:00:00');
const PONGAL = 'pongal-2027';
const GIFT = 25000;
const MAX_COINS = 2147483647; // what users.coins (INTEGER) can hold
// The tables copied from the backup, in an order their references allow
const TABLES = ['users', 'games', 'player_games', 'transactions'];

let passed = 0;
let failed = 0;
const check = (what, ok, detail = '') => {
  if (ok) passed += 1;
  else failed += 1;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'}  ${what}${!ok && detail ? `  (${detail})` : ''}`);
};

async function freshDatabase() {
  const client = maintenance();
  await client.connect();
  try {
    await client.query(`DROP DATABASE IF EXISTS "${DATABASE}" WITH (FORCE)`);
    await client.query(`CREATE DATABASE "${DATABASE}"`);
  } finally {
    await client.end();
  }
  execFileSync(process.execPath, ['src/database/migrate.js'], { cwd: BACKEND, env: process.env, stdio: 'ignore' });
}

async function dropDatabase() {
  const client = maintenance();
  await client.connect();
  try {
    await client.query(`DROP DATABASE IF EXISTS "${DATABASE}" WITH (FORCE)`);
  } finally {
    await client.end();
  }
}

// Puts a table's CSV from the backup into the test database, by the column names in its header
function load(table) {
  const file = path.join(SNAPSHOT, `${table}.csv`);
  const columns = fs.readFileSync(file, 'utf8').split(/\r?\n/, 1)[0];
  execFileSync(PSQL, [
    '-h', process.env.DB_HOST, '-p', String(process.env.DB_PORT || 5432), '-U', process.env.DB_USER,
    '-d', DATABASE, '-v', 'ON_ERROR_STOP=1', '-q',
    '-c', `\\copy ${table} (${columns}) FROM '${file.replace(/\\/g, '/')}' WITH (FORMAT csv, HEADER true)`,
  ], { env: { ...process.env, PGPASSWORD: process.env.DB_PASSWORD }, stdio: ['ignore', 'ignore', 'pipe'] });
}

(async () => {
  console.log(`Copy of the live accounts: ${SNAPSHOT}`);
  await freshDatabase();
  const db = require('../src/database/db');
  const Coins = require('../src/models/Coins');
  const Game = require('../src/models/Game');
  const FestivalGift = require('../src/models/FestivalGift');
  const format = Coins.format;

  try {
    // What the server does at its start, so the backup's columns all have a place
    await db.query(`ALTER TABLE users ADD COLUMN IF NOT EXISTS is_bot BOOLEAN NOT NULL DEFAULT FALSE`);
    await Game.ensureSnapshotColumn();
    await Game.ensurePrivateColumn();
    await FestivalGift.ensureSchema();
    for (const table of TABLES) load(table);
    for (const table of ['users', 'player_games', 'transactions']) { // games are keyed by UUID
      await db.query(`SELECT setval(pg_get_serial_sequence('${table}', 'id'), GREATEST(1, (SELECT MAX(id) FROM ${table})))`);
    }

    const users = (await db.query(`SELECT id, username, coins, is_bot FROM users ORDER BY id`)).rows;
    const people = users.filter((user) => !user.is_bot);
    const bots = users.filter((user) => user.is_bot);
    const before = new Map(users.map((user) => [user.id, user.coins]));
    // People whose balance could not hold 25,000 more (none expected): they must get nothing
    const full = new Set(people.filter((user) => user.coins + GIFT > MAX_COINS).map((user) => user.id));
    const credited = people.filter((user) => !full.has(user.id));
    const fingerprint = async (sql) => (await db.query(sql)).rows[0].hash;
    const ACCOUNTS = `SELECT md5(string_agg(row_to_json(u)::text, '|' ORDER BY u.id)) AS hash
      FROM (SELECT id, username, email, phone, password_hash, wallet, total_games, games_won, created_at, is_bot FROM users) u`;
    const GAMES = `SELECT md5(string_agg(row_to_json(g)::text, '|' ORDER BY g.id)) AS hash FROM games g`;
    const SEATS = `SELECT md5(string_agg(row_to_json(p)::text, '|' ORDER BY p.id)) AS hash FROM player_games p`;
    const HISTORY = `SELECT md5(string_agg(row_to_json(t)::text, '|' ORDER BY t.id)) AS hash FROM transactions t WHERE type IS DISTINCT FROM 'festival_gift'`;
    const accountsBefore = await fingerprint(ACCOUNTS);
    const gamesBefore = await fingerprint(GAMES);
    const seatsBefore = await fingerprint(SEATS);
    const historyBefore = await fingerprint(HISTORY);
    const counts = async () => (await db.query(`SELECT
        (SELECT COUNT(*)::int FROM games) AS games, (SELECT COUNT(*)::int FROM player_games) AS seats,
        (SELECT COUNT(*)::int FROM transactions) AS history`)).rows[0];
    const countsBefore = await counts();
    console.log(`  ${users.length} accounts (${people.length} people, ${bots.length} computer players), `
      + `${countsBefore.games} games, ${countsBefore.seats} seats at them, ${countsBefore.history} lines of coin history`);
    check('the backup has people in it', people.length > 0 && countsBefore.history > 0);

    console.log('\nWhen the Pongal coins are given (Indian time)');
    const pongalOn = (at) => FestivalGift.open(at).some((festival) => festival.id === PONGAL);
    check('not at 23:59:59 on 13 January', !pongalOn(JAN_13_LAST));
    check('from 00:00 on 14 January', pongalOn(JAN_14));
    check('still at 23:59:59 on 15 January', pongalOn(JAN_15_LAST));
    check('no more from 00:00 on 16 January', !pongalOn(JAN_16));
    const on = FestivalGift.current(JAN_14_MORNING);
    check('the app is told Pongal is on, and until when',
      on.length === 1 && on[0].id === PONGAL && on[0].closes === '2027-01-16T00:00:00+05:30', JSON.stringify(on));
    const early = people[0];
    const tooEarly = await FestivalGift.greeting(early.id, JAN_13_LAST);
    check('opening the app on 13 January gives nothing', tooEarly.length === 0 && (await Coins.balance(early.id)) === early.coins);

    console.log('\nFive people open the app on two phones at the same moment, ten times over');
    const rushed = credited.slice(0, 5);
    await Promise.all(rushed.flatMap((user) => Array.from({ length: 10 }, () => FestivalGift.greeting(user.id, JAN_14))));
    for (const user of rushed) {
      const now = await Coins.balance(user.id);
      check(`${user.username}: ${format(user.coins)} -> ${format(now)}, paid once`, now === user.coins + GIFT, String(now));
    }

    console.log(`\nEvery account opens the app on the morning of 14 January`);
    const told = new Map();
    for (const user of users) told.set(user.id, await FestivalGift.greeting(user.id, JAN_14_MORNING));
    let right = 0;
    const wrong = [];
    for (const user of credited) {
      const news = told.get(user.id);
      const now = await Coins.balance(user.id);
      const ok = now === user.coins + GIFT && news.length === 1 && news[0].festival === PONGAL
        && news[0].coins === GIFT && news[0].balance === now
        && news[0].title === 'HAPPY PONGAL 2027!' && news[0].message === "You've received 25,000 FREE COINS!";
      if (ok) right += 1;
      else wrong.push(`${user.id} ${user.username}: ${user.coins} -> ${now}, told ${JSON.stringify(news)}`);
    }
    for (const user of credited.slice(0, 6)) {
      console.log(`    ${String(user.id).padStart(4)}  ${user.username.padEnd(18)} ${format(user.coins).padStart(14)} -> ${format(await Coins.balance(user.id))}`);
    }
    if (credited.length > 6) console.log(`    ... and ${credited.length - 6} more`);
    check(`all ${credited.length} people got 25,000 on top of what they had, and are told so with the Pongal words`,
      right === credited.length, wrong.slice(0, 5).join('; '));
    const botsPaid = [];
    for (const bot of bots) {
      if ((await Coins.balance(bot.id)) !== bot.coins || told.get(bot.id).length > 0) botsPaid.push(bot.id);
    }
    check(`none of the ${bots.length} computer players got anything`, botsPaid.length === 0, botsPaid.join(', '));
    for (const id of full) {
      check(`account ${id} cannot hold 25,000 more and got nothing`, (await Coins.balance(id)) === before.get(id));
    }

    const lines = (await db.query(
      `SELECT user_id, amount, balance_before, balance_after, game_id FROM transactions WHERE type = 'festival_gift' ORDER BY user_id`
    )).rows;
    const byUser = new Map();
    for (const line of lines) byUser.set(line.user_id, [...(byUser.get(line.user_id) || []), line]);
    const badLines = credited.filter((user) => {
      const mine = byUser.get(user.id) || [];
      return mine.length !== 1 || Number(mine[0].amount) !== GIFT || Number(mine[0].balance_before) !== user.coins
        || Number(mine[0].balance_after) !== user.coins + GIFT || mine[0].game_id !== null;
    });
    check('each of them has one line in their coin history, with the right before and after',
      badLines.length === 0 && lines.length === credited.length, `${lines.length} lines; wrong for ${badLines.map((user) => user.id).join(', ')}`);

    console.log('\nThey open the app again that evening, before the card was shown');
    for (const user of credited) await FestivalGift.greeting(user.id, JAN_14_EVENING);
    const paidTwice = [];
    for (const user of credited) if ((await Coins.balance(user.id)) !== user.coins + GIFT) paidTwice.push(user.id);
    check('told again, but nobody is paid a second time', paidTwice.length === 0, paidTwice.join(', '));

    console.log('\nThe app shows the card and says so; then they log in again on 15 January');
    for (const user of credited) await FestivalGift.markSeen(user.id, PONGAL);
    let quiet = 0;
    for (const user of credited) {
      const news = await FestivalGift.greeting(user.id, JAN_15_LAST);
      if (news.length === 0 && (await Coins.balance(user.id)) === user.coins + GIFT) quiet += 1;
    }
    check('no card and no coins any more', quiet === credited.length, `${credited.length - quiet} were told or paid again`);

    console.log('\nSomeone who signs up on 16 January');
    const late = (await db.query(
      `INSERT INTO users (username, phone, password_hash, coins) VALUES ('pongal_latecomer', '+919500000099', 'x', $1) RETURNING id`,
      [Coins.STARTING_COINS]
    )).rows[0].id;
    const lateNews = await FestivalGift.greeting(late, JAN_16);
    check('gets nothing: Pongal is over', lateNews.length === 0 && (await Coins.balance(late)) === Coins.STARTING_COINS);
    await db.query(`DELETE FROM users WHERE id = $1`, [late]);

    console.log('\nNothing else changed');
    check('every account is as it was, apart from its coins', (await fingerprint(ACCOUNTS)) === accountsBefore);
    check('every game is as it was', (await fingerprint(GAMES)) === gamesBefore);
    check('every seat at every game, with its score, is as it was', (await fingerprint(SEATS)) === seatsBefore);
    check('the earlier coin history is as it was', (await fingerprint(HISTORY)) === historyBefore);
    const countsAfter = await counts();
    check('only the gift lines were added', countsAfter.games === countsBefore.games && countsAfter.seats === countsBefore.seats
      && countsAfter.history === countsBefore.history + credited.length, JSON.stringify(countsAfter));
    const given = (await db.query(`SELECT COUNT(*)::int AS count, COALESCE(SUM(coins), 0)::bigint AS coins FROM festival_gifts WHERE festival = $1`, [PONGAL])).rows[0];
    console.log(`  Pongal coins given: ${format(Number(given.coins))} to ${given.count} people`);
    check('the gifts add up', given.count === credited.length && Number(given.coins) === GIFT * credited.length, JSON.stringify(given));
  } finally {
    await db.pool.end();
    if (KEEP) console.log(`\nKept the database ${DATABASE}`);
    else await dropDatabase();
  }
  console.log(`\npongal gift: ${passed} passed, ${failed} failed`);
  process.exitCode = failed > 0 ? 1 : 0;
})().catch(async (error) => {
  console.error(error.stderr ? String(error.stderr) : error);
  process.exitCode = 1;
});
