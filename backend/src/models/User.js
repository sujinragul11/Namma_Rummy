const db = require('../database/db');
const bcrypt = require('../vendor/bcryptjs'); // see the note at its top

class User {
  // helper that hashes password, called by both register and update if needed
  static async _hashPassword(password) {
    return await bcrypt.hash(password, 10);
  }

  // A new account has no email address: its mobile number is how the player is reached
  // (older accounts may still have one, and can log in with it)
  static async create({ username, phone, password }) {
    const passwordHash = await User._hashPassword(password);
    const result = await db.query(
      `INSERT INTO users (username, phone, password_hash)
       VALUES ($1, $2, $3)
       RETURNING id, username, email, phone, coins, total_games, games_won`,
      [username, phone, passwordHash]
    );
    return result.rows[0];
  }

  // A new password, e.g. after a reset with an SMS code
  static async setPassword(userId, password) {
    const passwordHash = await User._hashPassword(password);
    await db.query(
      `UPDATE users SET password_hash = $1, updated_at = CURRENT_TIMESTAMP WHERE id = $2`,
      [passwordHash, userId]
    );
  }

  static async findByEmail(email) {
    const result = await db.query(
      `SELECT * FROM users WHERE LOWER(email) = LOWER($1)`,
      [email]
    );
    return result.rows[0];
  }

  static async findByUsername(username) {
    const result = await db.query(
      `SELECT * FROM users WHERE LOWER(username) = LOWER($1)`,
      [username]
    );
    return result.rows[0];
  }

  static async findByPhone(phone) {
    const result = await db.query(
      `SELECT * FROM users WHERE phone = $1`,
      [phone]
    );
    return result.rows[0];
  }

  // Login accepts email, phone or username; capital letters don't matter for email and username.
  // An email or phone match wins over a username match.
  static async findByIdentifier(identifier) {
    const result = await db.query(
      `SELECT * FROM users
       WHERE LOWER(email) = LOWER($1) OR phone = $1 OR LOWER(username) = LOWER($1)
       ORDER BY
         (LOWER(email) IS NOT DISTINCT FROM LOWER($1) OR phone IS NOT DISTINCT FROM $1) DESC,
         (username = $1) DESC
       LIMIT 1`,
      [identifier]
    );
    return result.rows[0];
  }

  // `avatar` is the profile photo's version, 0 when there is none (see Avatar)
  static async findById(id) {
    const result = await db.query(
      `SELECT
        u.id,
        u.username,
        u.email,
        u.phone,
        u.coins,
        u.total_games,
        u.games_won,
        u.created_at,
        u.updated_at,
        CASE WHEN a.image IS NULL THEN 0 ELSE a.version END AS avatar
       FROM users u LEFT JOIN avatars a ON a.user_id = u.id
       WHERE u.id = $1`,
      [id]
    );
    return result.rows[0];
  }

  // Only for checking the password again, e.g. before deleting the account
  static async findByIdWithPassword(id) {
    const result = await db.query(
      `SELECT id, password_hash FROM users WHERE id = $1`,
      [id]
    );
    return result.rows[0];
  }

  static async updateProfile(userId, { username }) {
    const result = await db.query(
      `UPDATE users
       SET username = $1, updated_at = CURRENT_TIMESTAMP
       WHERE id = $2
       RETURNING id, username, email, phone, coins, created_at`,
      [username, userId]
    );
    return result.rows[0];
  }

  // Removes the account and everything that identifies its owner. Tables they played at stay,
  // without them: their results go with the account (player_games cascades).
  static async deleteAccount(userId) {
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(`UPDATE games SET created_by = NULL WHERE created_by = $1`, [userId]);
      await client.query(`UPDATE game_moves SET user_id = NULL WHERE user_id = $1`, [userId]);
      await client.query(`DELETE FROM transactions WHERE user_id = $1`, [userId]);
      const result = await client.query(`DELETE FROM users WHERE id = $1`, [userId]);
      await client.query('COMMIT');
      return result.rowCount > 0;
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }

  // convenience method to compute stats from player_games
  static async getStats(userId) {
    const result = await db.query(
      `SELECT 
          COUNT(*)::int AS total_games,
          COALESCE(SUM(CASE WHEN is_winner THEN 1 ELSE 0 END),0)::int AS games_won
       FROM player_games
       WHERE user_id = $1`,
      [userId]
    );
    return result.rows[0];
  }

  // Explicit public fields only: never return phone, email, credentials or sessions.
  static async publicProfile(userId) {
    const result = await db.query(`
      SELECT u.id, u.username, u.coins,
        CASE WHEN a.image IS NULL THEN 0 ELSE a.version END AS avatar,
        (SELECT COUNT(*)::int FROM player_games p WHERE p.user_id = u.id) AS "totalGames",
        (SELECT COUNT(*)::int FROM player_games p WHERE p.user_id = u.id AND p.is_winner) AS "gamesWon",
        (SELECT COUNT(*)::int FROM friendships f WHERE f.status = 'accepted'
          AND (f.requester_id = u.id OR f.addressee_id = u.id)) AS friends
      FROM users u LEFT JOIN avatars a ON a.user_id = u.id WHERE u.id = $1`, [userId]);
    const profile = result.rows[0];
    if (!profile) return null;
    profile.winPercentage = profile.totalGames > 0
      ? Math.round(profile.gamesWon / profile.totalGames * 1000) / 10 : 0;
    return profile;
  }

  static async comparePassword(password, hash) {
    return await bcrypt.compare(password, hash);
  }
}


module.exports = User;
