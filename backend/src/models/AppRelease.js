const db = require('../database/db');

// The newest version of the app in each store, and the oldest one that may still play. The
// app asks at every start (GET /api/app/version) and offers the update when it is behind;
// below the oldest allowed it asks for nothing else until it is updated.
//
// Kept in the database rather than in the server's settings, so a release is announced without
// a new deploy (which would restart every table). Once Google Play shows the new version, run
//   set-app-version.bat 1.0.8            (in the repo root; the live database)
//   npm run app-version -- android 1.0.8 (wherever the database settings are)
// No row for a platform: nobody is ever asked to update there.

const PLATFORMS = ['android', 'ios'];
// Where each store has the game, unless the row names another page
const STORE_URLS = {
  android: 'https://play.google.com/store/apps/details?id=app.nammarummy.com',
};
// The table is read at most this often; tests set APP_RELEASE_CACHE_SECONDS=0
const CACHE_MS = (() => {
  const value = parseFloat(process.env.APP_RELEASE_CACHE_SECONDS);
  return (Number.isFinite(value) && value >= 0 ? value : 60) * 1000;
})();

// "1.0.8" -> [1, 0, 8]; null for anything that is not a version number
const parts = (version) => {
  const text = String(version == null ? '' : version).trim();
  if (!/^\d+(\.\d+){0,3}$/.test(text)) return null;
  return text.split('.').map(Number);
};

class AppRelease {
  // The server does this at every start as well as in migrate.js, so an existing database gets
  // the table without a migration.
  static async ensureSchema() {
    await db.query(`
      CREATE TABLE IF NOT EXISTS app_releases (
        platform VARCHAR(16) PRIMARY KEY,
        latest_version VARCHAR(32) NOT NULL,
        minimum_version VARCHAR(32),
        store_url TEXT,
        updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
      )
    `);
  }

  static isVersion(version) {
    return parts(version) !== null;
  }

  // Below 0, equal 0, above 1, the way sort() wants it: "1.0.10" comes after "1.0.9"
  static compare(a, b) {
    const left = parts(a) || [];
    const right = parts(b) || [];
    for (let i = 0; i < Math.max(left.length, right.length); i++) {
      const difference = (left[i] || 0) - (right[i] || 0);
      if (difference !== 0) return Math.sign(difference);
    }
    return 0;
  }

  // The row of one platform as { platform, latestVersion, minimumVersion, storeUrl, updatedAt },
  // or null when no release is announced there
  static async find(platform) {
    const cached = AppRelease.cache.get(platform);
    if (cached && cached.until > Date.now()) return cached.release;
    const result = await db.query(
      `SELECT platform, latest_version, minimum_version, store_url, updated_at
       FROM app_releases WHERE platform = $1`,
      [platform]
    );
    const row = result.rows[0];
    const release = row ? {
      platform: row.platform,
      latestVersion: row.latest_version,
      minimumVersion: row.minimum_version || null,
      storeUrl: row.store_url || STORE_URLS[row.platform] || null,
      updatedAt: row.updated_at,
    } : null;
    AppRelease.cache.set(platform, { release, until: Date.now() + CACHE_MS });
    return release;
  }

  // What the app on `platform` at `version` is told: { platform, version, latestVersion,
  // minimumVersion, storeUrl, updateAvailable, updateRequired }. A version that cannot be read
  // is never asked to update; neither is a platform with no store.
  static async check(platform, version) {
    const answer = {
      platform,
      version,
      latestVersion: null,
      minimumVersion: null,
      storeUrl: null,
      updateAvailable: false,
      updateRequired: false,
    };
    if (!PLATFORMS.includes(platform) || !AppRelease.isVersion(version)) return answer;
    const release = await AppRelease.find(platform);
    if (!release) return answer;
    answer.latestVersion = release.latestVersion;
    answer.minimumVersion = release.minimumVersion;
    answer.storeUrl = release.storeUrl;
    answer.updateAvailable = AppRelease.compare(version, release.latestVersion) < 0;
    answer.updateRequired = release.minimumVersion != null &&
      AppRelease.compare(version, release.minimumVersion) < 0;
    return answer;
  }

  // Announces a release (set-app-version.bat). `minimumVersion` null lets every older version
  // keep playing; `storeUrl` null uses the store page above, and leaving it out keeps the one
  // named before.
  static async set(platform, { latestVersion, minimumVersion = null, storeUrl }) {
    if (!PLATFORMS.includes(platform)) throw new Error(`The platform is one of: ${PLATFORMS.join(', ')}`);
    if (!AppRelease.isVersion(latestVersion)) throw new Error(`"${latestVersion}" is not a version number like 1.0.8`);
    if (minimumVersion != null) {
      if (!AppRelease.isVersion(minimumVersion)) throw new Error(`"${minimumVersion}" is not a version number like 1.0.8`);
      if (AppRelease.compare(minimumVersion, latestVersion) > 0) {
        throw new Error('The oldest version allowed cannot be newer than the latest version');
      }
    }
    if (storeUrl != null && !/^(https?|market):\/\/\S+$/.test(storeUrl)) {
      throw new Error(`"${storeUrl}" is not a web address`);
    }
    await db.query(
      `INSERT INTO app_releases (platform, latest_version, minimum_version, store_url, updated_at)
       VALUES ($1, $2, $3, $4, CURRENT_TIMESTAMP)
       ON CONFLICT (platform) DO UPDATE SET latest_version = EXCLUDED.latest_version,
         minimum_version = EXCLUDED.minimum_version,
         store_url = CASE WHEN $5 THEN app_releases.store_url ELSE EXCLUDED.store_url END,
         updated_at = CURRENT_TIMESTAMP`,
      [platform, latestVersion, minimumVersion, storeUrl === undefined ? null : storeUrl, storeUrl === undefined]
    );
    AppRelease.cache.delete(platform);
  }
}

AppRelease.PLATFORMS = PLATFORMS;
AppRelease.cache = new Map(); // platform -> { release, until }

module.exports = AppRelease;
