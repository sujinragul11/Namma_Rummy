// The festival gifts (models/FestivalGift.js), on a throwaway database of its own: an existing
// player opens the app before, on and after New Year's Day; two phones of one player connect at
// the same moment; a computer player, a player who signs up during the festival and one who
// only comes back after it. Prints what happens to each balance, so it doubles as the demo of
// how the New Year coins are credited.
//
//   node tests/festival-gift.js [--db=My_Rummy_ny_test] [--keep]
//
// The database is made anew from migrate.js and dropped at the end (--keep leaves it, to look
// at). Only a local database whose name ends in _test is ever touched.
const path = require('path');
const { execFileSync } = require('child_process');

const option = (name, fallback) => {
  const found = process.argv.find((argument) => argument.startsWith(`--${name}=`));
  return found ? found.slice(name.length + 3) : fallback;
};
const DATABASE = option('db', 'My_Rummy_ny_test');
const KEEP = process.argv.includes('--keep');
const BACKEND = path.join(__dirname, '..');

require(path.join(BACKEND, 'node_modules', 'dotenv')).config({ path: path.join(BACKEND, '.env') });
delete process.env.DATABASE_URL; // never the live database
delete process.env.FESTIVAL_GIFT_NOW;
process.env.DB_NAME = DATABASE;
if (!DATABASE.endsWith('_test') || !['localhost', '127.0.0.1'].includes(process.env.DB_HOST)) {
  console.error(`Refusing to use ${DATABASE} on ${process.env.DB_HOST}: only a local *_test database`);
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
const DEC_31_LAST = IST('2026-12-31T23:59:59');
const JAN_1 = IST('2027-01-01T00:00:00');
const JAN_1_LATER = IST('2027-01-01T00:05:00');
const JAN_2 = IST('2027-01-02T09:00:00');
const JAN_3_LAST = IST('2027-01-03T23:59:59');
const JAN_4 = IST('2027-01-04T00:00:00');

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

(async () => {
  await freshDatabase();
  const db = require('../src/database/db');
  const Coins = require('../src/models/Coins');
  const FestivalGift = require('../src/models/FestivalGift');
  const format = Coins.format;
  const NEW_YEAR = 'newyear-2027';

  try {
    // What the server does at its start: the computer players' column, then the gifts' table
    await db.query(`ALTER TABLE users ADD COLUMN IF NOT EXISTS is_bot BOOLEAN NOT NULL DEFAULT FALSE`);
    await FestivalGift.ensureSchema();
    await FestivalGift.ensureSchema(); // again, as at every start: nothing changes

    const addPlayer = async (username, coins, extra = {}) => {
      const result = await db.query(
        `INSERT INTO users (username, phone, password_hash, coins, total_games, games_won, is_bot, created_at, updated_at)
         VALUES ($1, $2, '$2b$10$abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQ', $3, $4, $5, $6, $7, $7)
         RETURNING id`,
        [username, extra.phone || null, coins, extra.games || 0, extra.won || 0, !!extra.bot, extra.since || '2026-12-01']
      );
      return result.rows[0].id;
    };
    const coins = async (id) => (await db.query(`SELECT coins FROM users WHERE id = $1`, [id])).rows[0].coins;
    const account = async (id) => {
      const row = (await db.query(`SELECT * FROM users WHERE id = $1`, [id])).rows[0];
      delete row.coins;
      delete row.updated_at;
      return JSON.stringify(row);
    };
    const giftLines = async (id) =>
      (await db.query(`SELECT * FROM transactions WHERE user_id = $1 AND type = 'festival_gift' ORDER BY id`, [id])).rows;

    const meena = await addPlayer('Meena', 12345, { phone: '+919500000001', games: 42, won: 17, since: '2026-11-20' });
    const arun = await addPlayer('Arun', 3000, { phone: '+919500000002', games: 9, won: 2 });
    const bot = await addPlayer('Kavya R', 41000, { bot: true });
    const late = await addPlayer('Dinesh', 8000, { phone: '+919500000004' });
    const rich = await addPlayer('Rich', 2147460000, { phone: '+919500000005' }); // 23,647 short of what a balance can hold
    // Meena's history so far: a few games, a daily bonus
    await db.query(
      `INSERT INTO transactions (user_id, type, amount, balance_before, balance_after) VALUES
         ($1, 'entry', -1000, 13345, 12345), ($1, 'daily_bonus', 1200, 12145, 13345)`,
      [meena]
    );
    const meenaBefore = await account(meena);
    const othersTotal = async () =>
      Number((await db.query(`SELECT SUM(coins)::bigint AS total FROM users WHERE id <> $1`, [meena])).rows[0].total);

    console.log('\nWhen the New Year gift is handed out (Indian time)');
    check('not at 23:59:59 on 31 December', FestivalGift.open(DEC_31_LAST).length === 0);
    check('from 00:00 on 1 January', FestivalGift.open(JAN_1).some((festival) => festival.id === NEW_YEAR));
    check('still at 23:59:59 on 3 January', FestivalGift.open(JAN_3_LAST).some((festival) => festival.id === NEW_YEAR));
    check('no more from 00:00 on 4 January', FestivalGift.open(JAN_4).length === 0);
    process.env.FESTIVAL_GIFT_NOW = '2027-01-02T12:00:00+05:30';
    check('a test server can fix the clock (FESTIVAL_GIFT_NOW)', FestivalGift.open().length === 1);
    delete process.env.FESTIVAL_GIFT_NOW;
    const on = FestivalGift.current(JAN_2);
    check('the app can be told which festival is on',
      on.length === 1 && on[0].id === NEW_YEAR && on[0].closes === '2027-01-04T00:00:00+05:30' && FestivalGift.current(JAN_4).length === 0,
      JSON.stringify(on));

    console.log(`\nMeena, an existing player: ${format(12345)} coins, 42 games, 17 won`);
    const beforeOthers = await othersTotal();
    let news = await FestivalGift.greeting(meena, DEC_31_LAST);
    console.log(`  31 Dec 23:59  opens the app        -> nothing yet, ${format(await coins(meena))} coins`);
    check('nothing on New Year\'s Eve', news.length === 0 && (await coins(meena)) === 12345, JSON.stringify(news));

    news = await FestivalGift.greeting(meena, JAN_1);
    const after = await coins(meena);
    console.log(`   1 Jan 00:00  opens the app        -> +${format(50000)}: ${format(12345)} -> ${format(after)} coins`);
    if (news[0]) console.log(`                the app is told:      "${news[0].title} ${news[0].message}"`);
    check('50,000 coins added to what she had', after === 12345 + 50000, String(after));
    check('the app is told once, with the new balance',
      news.length === 1 && news[0].festival === NEW_YEAR && news[0].coins === 50000 && news[0].balance === after, JSON.stringify(news));
    check('the message is the New Year one',
      news[0] && `${news[0].title} ${news[0].message}` === "Happy New Year 2027! You've received 50,000 FREE COINS!");
    const lines = await giftLines(meena);
    const line = lines[0] || {};
    console.log(`                her coin history:     ${line.type} ${format(Number(line.amount))} (${format(Number(line.balance_before))} -> ${format(Number(line.balance_after))})`);
    check('one line in her coin history, before and after balances right',
      lines.length === 1 && Number(line.amount) === 50000 && Number(line.balance_before) === 12345 && Number(line.balance_after) === 62345 && line.game_id === null,
      JSON.stringify(lines));

    news = await FestivalGift.greeting(meena, JAN_1_LATER);
    console.log(`   1 Jan 00:05  opens again, the box was not shown yet -> told again, no coins: ${format(await coins(meena))}`);
    check('told again until the app has shown it, but paid nothing more', news.length === 1 && (await coins(meena)) === 62345 && (await giftLines(meena)).length === 1);

    await FestivalGift.markSeen(meena, NEW_YEAR);
    news = await FestivalGift.greeting(meena, JAN_2);
    console.log(`   2 Jan 09:00  reinstalls the app, logs in again -> nothing more: ${format(await coins(meena))} coins`);
    check('once shown, never again: no news, no coins', news.length === 0 && (await coins(meena)) === 62345 && (await giftLines(meena)).length === 1);
    check('nothing else about her account changed', (await account(meena)) === meenaBefore);
    const history = (await db.query(`SELECT COUNT(*)::int AS count FROM transactions WHERE user_id = $1`, [meena])).rows[0].count;
    check('her earlier history is kept', history === 3, String(history));
    check('no other player\'s coins moved', (await othersTotal()) === beforeOthers);

    console.log(`\nArun: two phones connect at the very same moment, twenty times over`);
    const results = await Promise.all(Array.from({ length: 20 }, () => FestivalGift.greeting(arun, JAN_1)));
    console.log(`   1 Jan 00:00  ${format(3000)} -> ${format(await coins(arun))} coins, ${(await giftLines(arun)).length} gift line`);
    check('paid exactly once', (await coins(arun)) === 53000 && (await giftLines(arun)).length === 1, String(await coins(arun)));
    check('every connection is told of it (until it is shown)', results.every((each) => each.length === 1 && each[0].balance === 53000));
    check('giving it again directly pays nothing', (await FestivalGift.give(arun, NEW_YEAR, JAN_2)) === null && (await coins(arun)) === 53000);

    console.log('\nArun\'s app (1.0.7) had no box to show it: he updates later');
    news = await FestivalGift.greeting(arun, IST('2027-01-17T23:59:00'));
    check('he is told of it up to two weeks after the festival', news.length === 1 && news[0].festival === NEW_YEAR, JSON.stringify(news));
    news = await FestivalGift.greeting(arun, IST('2027-01-18T00:00:00'));
    check('then no more: only the coins remain', news.length === 0 && (await coins(arun)) === 53000, JSON.stringify(news));
    const query = db.query;
    let asked = 0;
    db.query = (...args) => {
      asked += 1;
      return query.apply(db, args);
    };
    news = await FestivalGift.greeting(arun, IST('2027-01-30T00:00:00'));
    db.query = query;
    check('two weeks after the last festival, a connection asks the database nothing', news.length === 0 && asked === 0, String(asked));

    console.log('\nA computer player');
    news = await FestivalGift.greeting(bot, JAN_1);
    check('gets nothing', news.length === 0 && (await coins(bot)) === 41000);

    console.log('\nRavi signs up on 2 January');
    const ravi = await addPlayer('Ravi', Coins.STARTING_COINS, { phone: '+919500000006', since: '2027-01-02' });
    news = await FestivalGift.greeting(ravi, JAN_2);
    console.log(`   2 Jan 09:00  ${format(Coins.STARTING_COINS)} to start -> ${format(await coins(ravi))} coins`);
    check('a new player gets it too, on top of the coins every account starts with',
      news.length === 1 && (await coins(ravi)) === Coins.STARTING_COINS + 50000);

    console.log('\nDinesh only opens the app on 4 January');
    news = await FestivalGift.greeting(late, JAN_4);
    check('gets nothing: the gift is over', news.length === 0 && (await coins(late)) === 8000);

    console.log('\nA balance that cannot take 50,000 more');
    const errors = console.error;
    console.error = () => {}; // the expected "integer out of range" is logged by greeting
    news = await FestivalGift.greeting(rich, JAN_1);
    console.error = errors;
    check('nothing is given and nothing half-done', news.length === 0 && (await coins(rich)) === 2147460000 && (await giftLines(rich)).length === 0);

    console.log('\nOther cases');
    check('an unknown festival gives nothing', (await FestivalGift.give(late, 'no-such-festival', JAN_1)) === null);
    check('an account that does not exist gets nothing', (await FestivalGift.give(999999, NEW_YEAR, JAN_1)) === null);
    await db.query(`DELETE FROM transactions WHERE user_id = $1`, [ravi]);
    await db.query(`DELETE FROM users WHERE id = $1`, [ravi]);
    const kept = (await db.query(`SELECT COUNT(*)::int AS count FROM festival_gifts WHERE user_id = $1`, [ravi])).rows[0].count;
    check('a deleted account takes its gift row with it', kept === 0);
    const total = (await db.query(`SELECT COUNT(*)::int AS count, SUM(coins)::int AS coins FROM festival_gifts`)).rows[0];
    check('gifts given in all: Meena and Arun', total.count === 2 && total.coins === 100000, JSON.stringify(total));
  } finally {
    await db.pool.end();
    if (KEEP) console.log(`\nKept the database ${DATABASE}`);
    else await dropDatabase();
  }
  console.log(`\nfestival gift: ${passed} passed, ${failed} failed`);
  process.exitCode = failed > 0 ? 1 : 0;
})().catch(async (error) => {
  console.error(error);
  process.exitCode = 1;
});
