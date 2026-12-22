// The game server: one Cloudflare Durable Object holds what the Node server's process held,
// every game connection, the tables in play (rummy and Donkey Master), the matchmaking queues,
// the computer players and the HTTP API (src/app.js). Every request reaches this one object
// (src/worker.js), so players see each other exactly as when the game ran on one machine.
//
// It runs as long as anyone is connected. When everyone has gone but a table still has
// something to do (computer players finishing a game, a turn clock, a table waiting to be
// closed), an alarm wakes it every KEEP_ALIVE_MS so Cloudflare does not put it away meanwhile.
// When it does restart (a new version is deployed, or Cloudflare moves it), the games come
// back from the database as after a server restart (SocketManager.restoreGames).
import { DurableObject } from 'cloudflare:workers';
import { createApp, closeEndedLogins } from './app';

const config = require('./config');
const Session = require('./models/Session');
const SocketServer = require('./realtime/SocketServer');
const SocketManager = require('./socket/SocketManager');
const DonkeyManager = require('./socket/DonkeyManager');
const PhoneVerification = require('./sms/PhoneVerification');

const KEEP_ALIVE_MS = 30 * 1000;

export class GameServer extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    if (config.isProduction && config.problems.length > 0) {
      console.error('❌ The server is not ready for production. Set these with `wrangler secret put` (see backend/.env.example):');
      for (const problem of config.problems) console.error(`   - ${problem}`);
      return; // every request is refused until they are set (see fetch)
    }

    this.io = new SocketServer();
    this.socketManager = new SocketManager(this.io);
    // Donkey Master, the second game: same connection, same logins, same coins
    this.donkeyManager = new DonkeyManager(this.io, this.socketManager);
    this.app = createApp({ io: this.io, socketManager: this.socketManager, donkeyManager: this.donkeyManager });
    console.log('📡 Game server ready');
    console.log(PhoneVerification.describe());

    this.alarmSet = false;
    // A player leaving may leave tables with nobody connected: keep them going
    this.io.on('connection', (socket) => socket.on('disconnect', () => this.keepAlive()));
    Promise.all([this.socketManager.ready, this.donkeyManager.ready]).then(() => this.keepAlive());

    this.checkLogins();
  }

  async fetch(request) {
    if (!this.app) {
      return new Response('The game server is not configured yet. Its log says what is missing.', { status: 503 });
    }
    const { pathname } = new URL(request.url);
    if (pathname === '/socket.io' || pathname.startsWith('/socket.io/')) return this.io.handleRequest(request);
    return this.app.fetch(request);
  }

  async alarm() {
    this.alarmSet = false;
    this.keepAlive();
  }

  // Something still happens at a table, or a player is still being looked for
  busy() {
    return this.socketManager.games.size > 0 ||
      this.donkeyManager.rooms.size > 0 ||
      this.io.sockets.sockets.size > 0;
  }

  keepAlive() {
    if (!this.app || this.alarmSet || !this.busy()) return;
    this.alarmSet = true;
    this.ctx.storage.setAlarm(Date.now() + KEEP_ALIVE_MS).catch((error) => {
      this.alarmSet = false;
      console.warn('⚠️  Failed to set the keep-alive alarm:', error.message);
    });
  }

  // A login can also be ended from outside this server (src/database/revoke-logins.js).
  // Every so often the connections still open are checked, so it reaches them within a minute.
  checkLogins() {
    const everyMs = (Number(process.env.LOGIN_CHECK_SECONDS) || 60) * 1000;
    setInterval(async () => {
      try {
        const sockets = await this.io.fetchSockets();
        const sessionIds = [...new Set(sockets.map((socket) => socket.data.sessionId).filter(Boolean))];
        if (sessionIds.length === 0) return;
        const active = await Session.activeAmong(sessionIds);
        closeEndedLogins(sockets, (sessionId) => active.has(sessionId));
      } catch (error) {
        console.warn('⚠️  Failed to check open logins:', error.message);
      }
    }, everyMs);
  }
}
