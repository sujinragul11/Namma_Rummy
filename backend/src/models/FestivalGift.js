const db = require('../database/db');
const Coins = require('./Coins');

// Festival gifts: free coins for every player, once per festival. A player gets a festival's
// gift the first time they connect while it is handed out (Indian time), on whichever phone
// and app version. The coins are added to the balance like any win, with a line in the
// history; nothing else about the account changes.
//
// Once means once: a gift is a row in festival_gifts, keyed by the account and the festival,
// and it is written in the same transaction as the coins. Logging in again, on another phone
// or after reinstalling the app finds the row and pays nothing; two connections at the same
// moment meet at the key, one waits for the other, and only the first pays. Computer players
// (is_bot) get nothing.
//
// The app shows the festival's greeting when it is told of a gift, and then says it has shown
// it (seen_at). Until it does, every connection tells it again, also for TOLD_FOR_MS after the
// festival, so a player whose app closed at that moment, or whose app had no box for it yet
// (1.0.7), still sees it after updating. Later only the coins and the history line remain, and
// once every festival is that far past, a connection costs no question to the database.

// When each gift is handed out: from `opens` up to (not including) `closes`
const FESTIVALS = [
  {
    id: 'newyear-2027',
    opens: '2027-01-01T00:00:00+05:30',
    closes: '2027-01-04T00:00:00+05:30', // 1, 2 and 3 January
    coins: 50000,
    title: 'Happy New Year 2027!',
    message: "You've received 50,000 FREE COINS!",
  },
  {
    id: 'pongal-2027',
    opens: '2027-01-14T00:00:00+05:30',
    closes: '2027-01-16T00:00:00+05:30', // 14 and 15 January; the app's Pongal page shows then too
    coins: 25000,
    title: 'HAPPY PONGAL 2027!',
    message: "You've received 25,000 FREE COINS!",
  },
].map((festival) => ({ ...festival, opensAt: Date.parse(festival.opens), closesAt: Date.parse(festival.closes) }));

const TOLD_FOR_MS = 14 * 24 * 60 * 60 * 1000;
const FIRST_OPENS = Math.min(...FESTIVALS.map((festival) => festival.opensAt));
const LAST_TOLD = Math.max(...FESTIVALS.map((festival) => festival.closesAt)) + TOLD_FOR_MS;

// The time that decides which festivals are on. Tests fix it with FESTIVAL_GIFT_NOW (an ISO time).
const now = () => {
  const fixed = Date.parse(process.env.FESTIVAL_GIFT_NOW || '');
  return Number.isFinite(fixed) ? fixed : Date.now();
};

class FestivalGift {
  // The server does this at every start as well as in migrate.js. A gift goes with the account
  // (ON DELETE CASCADE).
  static async ensureSchema() {
    await db.query(`
      CREATE TABLE IF NOT EXISTS festival_gifts (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        festival VARCHAR(40) NOT NULL,
        coins INTEGER NOT NULL,
        given_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        seen_at TIMESTAMPTZ,
        PRIMARY KEY (user_id, festival)
      )
    `);
  }

  // The festivals whose gift is handed out at that time
  static open(at = now()) {
    return FESTIVALS.filter((festival) => at >= festival.opensAt && at < festival.closesAt);
  }

  static find(id) {
    return FESTIVALS.find((festival) => festival.id === id) || null;
  }

  // The festivals whose gift is handed out at that time, by the server's clock: [{ id, opens,
  // closes }]. (The app's festival screens go by the phone's calendar.)
  static current(at = now()) {
    return FestivalGift.open(at).map(({ id, opens, closes }) => ({ id, opens, closes }));
  }

  // Gives the player the festival's gift if it is handed out at that time and they have not had
  // it. Returns what the app is told (see news), or null when nothing was given.
  static async give(userId, festivalId, at = now()) {
    const festival = FestivalGift.open(at).find((each) => each.id === festivalId);
    if (!festival) return null;
    return Coins.transaction(async (client) => {
      const claimed = await client.query(
        `INSERT INTO festival_gifts (user_id, festival, coins)
         SELECT id, $2, $3 FROM users WHERE id = $1 AND NOT is_bot
         ON CONFLICT (user_id, festival) DO NOTHING
         RETURNING user_id`,
        [userId, festival.id, festival.coins]
      );
      if (claimed.rowCount === 0) return null; // had it already, a computer player, or no such account
      const balance = await Coins.move(client, userId, null, 'festival_gift', festival.coins);
      if (balance === null) throw new Error('User not found'); // rolls the gift back
      return FestivalGift.news(festival, festival.coins, balance);
    });
  }

  // For a new connection: the gifts of the festivals on now, given if the player has not had
  // them, and every gift given before that the app has not shown yet; oldest first.
  static async greeting(userId, at = now()) {
    if (at < FIRST_OPENS || at >= LAST_TOLD) return []; // nothing to give, nor to tell of any more
    for (const festival of FestivalGift.open(at)) {
      try {
        await FestivalGift.give(userId, festival.id, at);
      } catch (error) {
        console.error(`Failed to give the ${festival.id} gift to user ${userId}:`, error.message);
      }
    }
    const result = await db.query(
      `SELECT g.festival, g.coins, u.coins AS balance
       FROM festival_gifts g JOIN users u ON u.id = g.user_id
       WHERE g.user_id = $1 AND g.seen_at IS NULL
       ORDER BY g.given_at`,
      [userId]
    );
    return result.rows
      .map((row) => {
        const festival = FestivalGift.find(row.festival);
        const told = festival && at < festival.closesAt + TOLD_FOR_MS;
        return told ? FestivalGift.news(festival, row.coins, row.balance) : null;
      })
      .filter(Boolean);
  }

  // The app has shown the gift: it is not told again
  static async markSeen(userId, festivalId) {
    await db.query(
      `UPDATE festival_gifts SET seen_at = now() WHERE user_id = $1 AND festival = $2 AND seen_at IS NULL`,
      [userId, String(festivalId)]
    );
  }

  // What the app is told of a gift; `balance` is the player's coins now
  static news(festival, coins, balance) {
    return { festival: festival.id, coins, balance, title: festival.title, message: festival.message };
  }
}

FestivalGift.FESTIVALS = FESTIVALS;
FestivalGift.TOLD_FOR_MS = TOLD_FOR_MS;

module.exports = FestivalGift;
