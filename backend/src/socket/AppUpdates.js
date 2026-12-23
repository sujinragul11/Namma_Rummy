const AppRelease = require('../models/AppRelease');

// Tells the players of the one app version that cannot ask for itself that a newer one is out.
//
// From 1.0.8 the app asks at every start (GET /api/app/version), names its version when it
// connects ({ token, app: { version, platform } }) and shows its own box with an Update button.
// 1.0.7, the first version on this server, does neither: an app that connects without naming
// its version is 1.0.7 for Android (older ones only know the Render server). It has no update
// box, but it shows the message of a "matchFailed" event in a message box with an OK button,
// whatever screen is up. So once a release newer than 1.0.7 is announced, such a player gets
// that message a moment after connecting: never while seated at a table or looking for one,
// and at most once every NOTICE_EVERY_MS.

const OLD_APP = { platform: 'android', version: '1.0.7' };
// Long enough for the app to have left its loading screen
const DELAY_MS = 3000;
const NOTICE_EVERY_MS = (() => {
  const value = parseFloat(process.env.APP_UPDATE_NOTICE_SECONDS);
  return (Number.isFinite(value) && value >= 0 ? value : 60 * 60) * 1000;
})();

class AppUpdates {
  constructor(manager) {
    this.manager = manager; // the SocketManager
    this.told = new Map(); // userId -> when the message was last sent
  }

  // What the app named when it connected: { version, platform }, or null for 1.0.7
  static appOf(socket) {
    const app = socket.handshake.auth && socket.handshake.auth.app;
    if (!app || typeof app !== 'object') return null;
    return { version: String(app.version || ''), platform: String(app.platform || '').toLowerCase() };
  }

  // A player has connected (and the games of the previous run are back)
  greet(socket) {
    if (AppUpdates.appOf(socket)) return; // it asks for itself and shows its own box
    setTimeout(() => {
      this.tellOldApp(socket).catch((error) => console.warn('⚠️  Failed to check for an app update:', error.message));
    }, DELAY_MS);
  }

  async tellOldApp(socket) {
    const { userId } = socket.data;
    if (!socket.connected || this.busy(userId)) return;
    const last = this.told.get(userId);
    if (last !== undefined && Date.now() - last < NOTICE_EVERY_MS) return;

    const release = await AppRelease.check(OLD_APP.platform, OLD_APP.version);
    if (!release.updateAvailable || !socket.connected || this.busy(userId)) return;
    this.told.set(userId, Date.now());
    socket.emit('matchFailed', { message: AppUpdates.message(release) });
    console.log(`📲 Told user ${userId} that Namma Rummy ${release.latestVersion} is out`);
  }

  // At a rummy or Donkey Master table, in its lobby, or looking for one: not now
  busy(userId) {
    const { manager } = this;
    return Boolean(
      manager.getUserGame(userId) ||
      manager.matchmaker.isSearching(userId) ||
      (manager.donkey && (manager.donkey.roomOf(userId) || manager.donkey.matchmaker.isSearching(userId)))
    );
  }

  static message(release) {
    const first = release.updateRequired
      ? `This version of Namma Rummy is too old. Please update to ${release.latestVersion} to keep playing.`
      : `A new version of Namma Rummy (${release.latestVersion}) is out.`;
    return `${first}\n\nOpen the Play Store, search for Namma Rummy and tap Update. ` +
      'Your account, coins and friends stay just as they are.';
  }
}

module.exports = AppUpdates;
