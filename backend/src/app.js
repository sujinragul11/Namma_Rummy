// The game server's HTTP API and web pages, made with Hono. It runs inside the GameServer
// Durable Object (src/GameServer.js) next to the game connections, so a route can reach the
// players' sockets as well as the database.
import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { secureHeaders } from 'hono/secure-headers';

const config = require('./config');
const pages = require('./pages');
const User = require('./models/User');
const Game = require('./models/Game');
const Avatar = require('./models/Avatar');
const DailyBonus = require('./models/DailyBonus');
const AdReward = require('./models/AdReward');
const AppRelease = require('./models/AppRelease');
const Session = require('./models/Session');
const PhoneVerification = require('./sms/PhoneVerification');
const {
  cleanPhone, displayPhone, looksMadeUp, cleanCode, MESSAGES, MAX_USERNAME_LENGTH, MIN_PASSWORD_LENGTH,
} = require('./validation');

// The largest JSON body read, as express.json() allowed
const MAX_JSON_BYTES = 100 * 1024;

// Ad networks allowed to sell the app's ad space (IAB app-ads.txt). AdMob reads it from
// the root of the developer website named on Google Play and the App Store.
const APP_ADS_TXT = 'google.com, pub-1137151357132919, DIRECT, f08c47fec0942fa0\n';

// The player's own address. Cloudflare puts it in a header of every request.
const clientAddress = (c) => c.req.header('cf-connecting-ip') || 'unknown';

// Counts each address's requests in a window, the way express-rate-limit did: the window
// starts with an address's first request, and past `limit` the request is refused with
// `message` (429) until the window is over. Kept in memory, like the game.
function rateLimit({ windowMs, limit, message }) {
  const windows = new Map(); // address -> { hits, endsAt }
  let nextSweep = 0;
  return async (c, next) => {
    const now = Date.now();
    if (now >= nextSweep) {
      for (const [address, window] of windows) if (window.endsAt <= now) windows.delete(address);
      nextSweep = now + windowMs;
    }
    const address = clientAddress(c);
    let window = windows.get(address);
    if (!window || window.endsAt <= now) {
      window = { hits: 0, endsAt: now + windowMs };
      windows.set(address, window);
    }
    window.hits += 1;
    const resetSeconds = Math.max(0, Math.ceil((window.endsAt - now) / 1000));
    c.header('RateLimit-Policy', `${limit};w=${Math.round(windowMs / 1000)}`);
    c.header('RateLimit-Limit', String(limit));
    c.header('RateLimit-Remaining', String(Math.max(0, limit - window.hits)));
    c.header('RateLimit-Reset', String(resetSeconds));
    if (window.hits > limit) {
      c.header('Retry-After', String(resetSeconds));
      return c.json(message, 429);
    }
    await next();
  };
}

// A body that cannot be used: answered with `status` by the error handler below
const badBody = (status, error) => Object.assign(new Error(error), { status, forBody: true });

// The request body as express.json() and express.urlencoded() made it: an object for JSON and
// for a web form, {} when there is none or it is of another type
async function readBody(c) {
  const type = (c.req.header('content-type') || '').toLowerCase();
  if (type.includes('application/json')) {
    if (Number(c.req.header('content-length')) > MAX_JSON_BYTES) throw badBody(413, 'The request is too large');
    const text = await c.req.text();
    if (text.length > MAX_JSON_BYTES) throw badBody(413, 'The request is too large');
    if (text.trim() === '') return {};
    let body;
    try {
      body = JSON.parse(text);
    } catch (error) {
      throw badBody(400, 'The request could not be read');
    }
    // express.json() takes objects and arrays only
    if (body === null || typeof body !== 'object') throw badBody(400, 'The request could not be read');
    return body;
  }
  if (type.includes('application/x-www-form-urlencoded')) {
    return Object.fromEntries(new URLSearchParams(await c.req.text()));
  }
  return {};
}

// Text typed on a phone keyboard often arrives with stray spaces, or not at all
const cleanText = (value) => (typeof value === 'string' ? value.trim() : '');

// The account behind what was typed at login: an email, a phone number or a username.
// A phone number is looked up the way it is stored, however it was typed ("+91 98765 43210").
const findAccount = async (identifier) => {
  const phone = cleanPhone(identifier);
  return (phone && (await User.findByIdentifier(phone))) || User.findByIdentifier(identifier);
};

const passwordProblem = (password) =>
  typeof password !== 'string' || password.length < MIN_PASSWORD_LENGTH ? MESSAGES.password : '';

// Checks a sign-up form. Returns { error } for the first thing wrong with it, or the account
// to make: { username, phone, password }. Nothing is sent by SMS before all of it is right.
const checkSignUp = async (body) => {
  const username = cleanText(body.username);
  const phone = cleanPhone(body.phone);
  if (!username || username.length > MAX_USERNAME_LENGTH) return { error: MESSAGES.username };
  if (!phone) return { error: MESSAGES.phone };
  if (looksMadeUp(phone)) return { error: MESSAGES.madeUpPhone };
  const passwordError = passwordProblem(body.password);
  if (passwordError) return { error: passwordError };
  if (await User.findByUsername(username)) return { error: 'That username is taken. Choose another one.' };
  if (await User.findByPhone(phone)) {
    return { error: 'An account with this mobile number already exists. Log in, or use "Forgot password?".' };
  }
  return { username, phone, password: body.password };
};

// What the app shows once a code is on its way.
const codeSentReply = (phone, sent) => ({ codeSent: true, phone: displayPhone(phone), resendSeconds: sent.resendSeconds });

// The login a register or password reset ends with, as /api/auth/login answers it.
const loginReply = async (user) => {
  const token = await Session.create(user.id); // lasts until the player logs out
  delete user.password_hash;
  delete user.wallet; // a column left from an earlier idea; nothing uses it
  user.avatar = await Avatar.versionOf(user.id);
  return { user, token };
};

// Closes the game connections opened with logins that have ended. The app then tries to
// connect again, is told its login has ended, and shows the login screen.
export const closeEndedLogins = (sockets, isActive) => {
  for (const socket of sockets) {
    if (socket.data.sessionId && !isActive(socket.data.sessionId)) socket.disconnect(true);
  }
};

export function createApp({ io, socketManager, donkeyManager }) {
  const app = new Hono();

  // Security headers, as helmet set them
  app.use(secureHeaders({
    contentSecurityPolicy: {
      defaultSrc: ["'self'"],
      baseUri: ["'self'"],
      fontSrc: ["'self'", 'https:', 'data:'],
      formAction: ["'self'"],
      frameAncestors: ["'self'"],
      imgSrc: ["'self'", 'data:'],
      objectSrc: ["'none'"],
      scriptSrc: ["'self'"],
      scriptSrcAttr: ["'none'"],
      styleSrc: ["'self'", 'https:', "'unsafe-inline'"],
      upgradeInsecureRequests: [],
    },
  }));

  // Allow mobile devices/emulators to call the backend.
  // A permissive mode; it can be tightened later.
  app.use(cors({
    origin: (origin) => origin || '*',
    credentials: true,
    allowMethods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowHeaders: ['Content-Type', 'Authorization'],
  }));

  // Basic request logging (helps diagnose "Network request failed" from the client)
  app.use(async (c, next) => {
    if (['/api/auth/register', '/api/auth/login', '/health'].includes(c.req.path)) {
      console.log(`[HTTP] ${c.req.method} ${c.req.path}`);
    }
    await next();
  });

  // The body, read once per request: c.get('body')
  const body = async (c, next) => {
    c.set('body', await readBody(c));
    await next();
  };

  // Password guessing protection for everything that checks a password.
  // Generous, because many phones can share one address on a mobile network.
  const passwordLimiter = rateLimit({
    windowMs: 5 * 60 * 1000,
    limit: 40,
    message: { error: 'Too many attempts. Please wait a few minutes and try again.' },
  });

  // Sending SMS codes costs money and can be used to pester a stranger's phone: a few per address.
  // Each number also waits between two codes (src/sms/PhoneVerification.js).
  const codeLimiter = rateLimit({
    windowMs: 10 * 60 * 1000,
    limit: 20,
    message: { error: 'Too many codes were asked for. Please wait a few minutes and try again.' },
  });

  // Auth middleware: the token the app was given at login (see models/Session.js).
  // A login that has ended is answered 401 with code "session_ended", and only that makes the
  // app log out. Any other failure says nothing about the login, so the app keeps it.
  const authenticateToken = async (c, next) => {
    const authHeader = c.req.header('authorization');
    const token = authHeader && authHeader.split(' ')[1];

    if (!token) return c.json({ error: 'Access token required' }, 401);

    let login;
    try {
      login = await Session.verify(token);
    } catch (error) {
      if (error.sessionEnded) return c.json({ error: error.message, code: 'session_ended' }, 401);
      console.error('Login check error:', error.message);
      return c.json({ error: 'The game server is busy. Please try again in a moment.' }, 503);
    }
    c.set('user', { id: login.userId });
    c.set('sessionId', login.sessionId); // null for a token from before logins were kept
    await next();
  };

  const internalError = (c) => c.json({ error: 'Internal server error' }, 500);

  // Auth routes. Signing up takes two steps while SMS codes are on: the form is checked and a
  // code is sent (/register/start), then the account is made with that code (/register).
  // With codes off, /register/start answers { codeSent: false } and /register needs no code.
  app.post('/api/auth/register/start', codeLimiter, body, async (c) => {
    try {
      const account = await checkSignUp(c.get('body'));
      if (account.error) return c.json({ error: account.error }, 400);
      if (!PhoneVerification.enabled()) return c.json({ codeSent: false });

      const sent = await PhoneVerification.send(account.phone);
      if (!sent.ok) return c.json({ error: sent.error, waitSeconds: sent.waitSeconds }, sent.status);
      return c.json(codeSentReply(account.phone, sent));
    } catch (error) {
      console.error('Registration start error:', error);
      return internalError(c);
    }
  });

  app.post('/api/auth/register', passwordLimiter, body, async (c) => {
    const form = c.get('body');
    try {
      const account = await checkSignUp(form);
      if (account.error) return c.json({ error: account.error }, 400);

      if (PhoneVerification.enabled()) {
        // An app from before codes sends no code at all; it cannot show the step that asks for it
        if (form.code === undefined) {
          return c.json({ error: 'Please update Namma Rummy to the newest version to create an account.' }, 400);
        }
        const code = cleanCode(form.code);
        if (!code) return c.json({ error: MESSAGES.code }, 400);
        const checked = await PhoneVerification.check(account.phone, code);
        if (!checked.ok) return c.json({ error: checked.error }, checked.status);
      }

      const user = await User.create(account);
      const token = await Session.create(user.id); // lasts until the player logs out
      return c.json({ user: { ...user, avatar: 0 }, token }, 201);
    } catch (error) {
      // 23505: the same name or number was registered a moment ago
      if (error.code === '23505') {
        return c.json({ error: 'That username or mobile number was registered a moment ago. Try another one.' }, 400);
      }
      console.error('Registration error:', error);
      return internalError(c);
    }
  });

  // A forgotten password: a code goes to the account's mobile number (/password/start), and with
  // it the password is replaced (/password/reset). Every other login of the account then ends,
  // and the player is logged in here.
  app.post('/api/auth/password/start', codeLimiter, body, async (c) => {
    try {
      const phone = cleanPhone(c.get('body').phone);
      if (!phone) return c.json({ error: MESSAGES.phone }, 400);
      if (!PhoneVerification.enabled()) {
        const contact = config.supportEmail || 'the support address in the app store listing';
        return c.json({ error: `Resetting a password by SMS is not available yet. For help, write to ${contact} with your username and mobile number.` }, 503);
      }
      if (!(await User.findByPhone(phone))) {
        return c.json({ error: 'No account has this mobile number. Check it, or register a new account.' }, 404);
      }
      const sent = await PhoneVerification.send(phone);
      if (!sent.ok) return c.json({ error: sent.error, waitSeconds: sent.waitSeconds }, sent.status);
      return c.json(codeSentReply(phone, sent));
    } catch (error) {
      console.error('Password reset start error:', error);
      return internalError(c);
    }
  });

  app.post('/api/auth/password/reset', passwordLimiter, body, async (c) => {
    const form = c.get('body');
    try {
      const phone = cleanPhone(form.phone);
      const code = cleanCode(form.code);
      if (!phone) return c.json({ error: MESSAGES.phone }, 400);
      if (!code) return c.json({ error: MESSAGES.code }, 400);
      const passwordError = passwordProblem(form.password);
      if (passwordError) return c.json({ error: passwordError }, 400);
      if (!PhoneVerification.enabled()) {
        return c.json({ error: 'Resetting a password by SMS is not available yet.' }, 503);
      }
      const user = await User.findByPhone(phone);
      if (!user) return c.json({ error: 'No account has this mobile number.' }, 404);

      const checked = await PhoneVerification.check(phone, code);
      if (!checked.ok) return c.json({ error: checked.error }, checked.status);

      await User.setPassword(user.id, form.password);
      // Whoever knew the old password is logged out everywhere, at once
      await Session.revokeAll(user.id, 'password_reset');
      const sockets = await io.in(socketManager.userRoom(String(user.id))).fetchSockets();
      closeEndedLogins(sockets, () => false);
      console.log(`🔑 Password of account ${user.id} reset by SMS code`);
      return c.json(await loginReply(user));
    } catch (error) {
      console.error('Password reset error:', error);
      return internalError(c);
    }
  });

  app.post('/api/auth/login', passwordLimiter, body, async (c) => {
    try {
      const { password } = c.get('body');
      const identifier = cleanText(c.get('body').identifier); // email, phone or username

      if (!identifier || !password) {
        return c.json({ error: 'Identifier and password required' }, 400);
      }

      const user = await findAccount(identifier);
      if (!user) {
        return c.json({ error: 'Invalid credentials' }, 401);
      }

      const isValidPassword = await User.comparePassword(password, user.password_hash);
      if (!isValidPassword) {
        return c.json({ error: 'Invalid credentials' }, 401);
      }

      return c.json(await loginReply(user)); // with the profile photo's version, 0 for none
    } catch (error) {
      console.error('Login error:', error);
      return internalError(c);
    }
  });

  // Game routes
  app.get('/api/games/active', authenticateToken, async (c) => {
    try {
      const games = await Game.findActive();
      return c.json({ games });
    } catch (error) {
      console.error('Get active games error:', error);
      return internalError(c);
    }
  });

  app.post('/api/games/create', authenticateToken, body, async (c) => {
    try {
      const { gameType = 'points', maxPlayers = 2 } = c.get('body');
      const game = await Game.create({
        gameType,
        maxPlayers,
        createdBy: c.get('user').id,
      });
      return c.json({ game }, 201);
    } catch (error) {
      console.error('Create game error:', error);
      return internalError(c);
    }
  });

  app.get('/api/games/:id', authenticateToken, async (c) => {
    try {
      const game = await Game.findById(c.req.param('id'));
      if (!game) {
        return c.json({ error: 'Game not found' }, 404);
      }
      return c.json({ game });
    } catch (error) {
      console.error('Get game error:', error);
      return internalError(c);
    }
  });

  // User profile route (includes stats)
  app.get('/api/user/profile', authenticateToken, async (c) => {
    try {
      const userId = c.get('user').id;
      const user = await User.findById(userId);
      if (!user) {
        return c.json({ error: 'User not found' }, 404);
      }
      const stats = await User.getStats(userId);
      const total = stats.total_games || 0;
      const won = stats.games_won || 0;
      const winPct = total > 0 ? Math.round((won / total) * 1000) / 10 : 0; // one decimal

      return c.json({
        user: {
          id: user.id,
          username: user.username,
          email: user.email,
          phone: user.phone,
          coins: user.coins,
          totalGames: total,
          gamesWon: won,
          winPercentage: winPct,
          avatar: user.avatar,
          created_at: user.created_at,
        },
      });
    } catch (error) {
      console.error('Get profile error:', error);
      return internalError(c);
    }
  });

  // Update the username. The mobile number stays: it was proven by SMS when the account was made.
  // (An email address sent by an older app is ignored; accounts no longer have one.)
  app.patch('/api/user/profile', authenticateToken, body, async (c) => {
    try {
      const username = cleanText(c.get('body').username);

      if (!username || username.length > 50) {
        return c.json({ error: 'Username must be 1 to 50 characters' }, 400);
      }

      const current = await User.findById(c.get('user').id);
      if (!current) {
        return c.json({ error: 'User not found' }, 404);
      }
      const taken = await User.findByUsername(username);
      if (taken && taken.id !== current.id) {
        return c.json({ error: 'That username is taken. Choose another one.' }, 400);
      }

      const user = await User.updateProfile(c.get('user').id, { username });
      return c.json({ user });
    } catch (error) {
      // 23505 = unique violation on the username
      if (error.code === '23505') {
        return c.json({ error: 'That username is taken. Choose another one.' }, 400);
      }
      console.error('Update profile error:', error);
      return internalError(c);
    }
  });

  // Logging out ends the login on the server too, so its token cannot be used again
  app.post('/api/auth/logout', authenticateToken, async (c) => {
    try {
      const sessionId = c.get('sessionId');
      if (sessionId) {
        await Session.end(sessionId);
        const sockets = await io.in(socketManager.userRoom(String(c.get('user').id))).fetchSockets();
        closeEndedLogins(sockets, (id) => id !== sessionId);
      }
      return c.json({ loggedOut: true });
    } catch (error) {
      console.error('Logout error:', error);
      return internalError(c);
    }
  });

  // Account deletion. Both app stores require it wherever an account can be created:
  // inside the app (the route below) and on a web page (further down).
  const deleteAccount = async (user) => {
    const contacts = await socketManager.friends.contactsOf(user.id);
    await socketManager.removeUser(String(user.id));
    await donkeyManager.removeUser(String(user.id));
    await User.deleteAccount(user.id);
    socketManager.friends.pushAll(contacts); // their friends lists no longer hold this player
    console.log(`🗑️  Account ${user.id} deleted`);
  };

  app.post('/api/user/delete', passwordLimiter, authenticateToken, body, async (c) => {
    try {
      const user = await User.findByIdWithPassword(c.get('user').id);
      if (!user) {
        return c.json({ error: 'User not found' }, 404);
      }
      const { password } = c.get('body');
      if (typeof password !== 'string' || !(await User.comparePassword(password, user.password_hash))) {
        return c.json({ error: 'That password is not correct' }, 401);
      }

      await deleteAccount(user);
      return c.json({ deleted: true });
    } catch (error) {
      console.error('Delete account error:', error);
      return internalError(c);
    }
  });

  // Profile photos. The app sends the photo itself as the request body: a small square JPEG it
  // made from the picture the player chose. Everyone who sees the player at a table or in a
  // friends list sees it; it goes away with the account.
  const avatarLimiter = rateLimit({
    windowMs: 10 * 60 * 1000,
    limit: 30,
    message: { error: 'Too many photo changes. Please wait a few minutes and try again.' },
  });

  // The photo's bytes as a Buffer, as express.raw() read them for a JPEG or PNG body ({} for
  // any other type, which Avatar.save refuses)
  const photoBody = async (c, next) => {
    const type = (c.req.header('content-type') || '').split(';')[0].trim().toLowerCase();
    if (type !== 'image/jpeg' && type !== 'image/png') {
      c.set('body', {});
      return next();
    }
    const tooLarge = () => c.json({ error: 'That picture is too large' }, 413);
    if (Number(c.req.header('content-length')) > Avatar.MAX_BYTES) return tooLarge();
    let bytes;
    try {
      bytes = await c.req.arrayBuffer();
    } catch (error) {
      return c.json({ error: 'The picture could not be read' }, 400);
    }
    if (bytes.byteLength > Avatar.MAX_BYTES) return tooLarge();
    c.set('body', Buffer.from(bytes));
    await next();
  };

  app.put('/api/user/avatar', avatarLimiter, authenticateToken, photoBody, async (c) => {
    try {
      const userId = c.get('user').id;
      const version = await Avatar.save(userId, c.get('body'));
      socketManager.avatarChanged(String(userId), version);
      return c.json({ avatar: version });
    } catch (error) {
      if (error.forPlayer) return c.json({ error: error.message }, 400);
      console.error('Save photo error:', error);
      return internalError(c);
    }
  });

  app.delete('/api/user/avatar', avatarLimiter, authenticateToken, async (c) => {
    try {
      const userId = c.get('user').id;
      await Avatar.remove(userId);
      socketManager.avatarChanged(String(userId), 0);
      return c.json({ avatar: 0 });
    } catch (error) {
      console.error('Remove photo error:', error);
      return internalError(c);
    }
  });

  // A player's photo. The app asks with the version it was told about (?v=), so a changed photo
  // is a new address and the old one may be kept as long as the phone likes.
  app.get('/api/avatars/:userId', authenticateToken, async (c) => {
    try {
      const userId = Number(c.req.param('userId'));
      const photo = Number.isInteger(userId) ? await Avatar.load(userId) : undefined;
      if (!photo) return c.json({ error: 'No photo' }, 404);
      return c.body(photo.image, 200, {
        'Content-Type': photo.mime,
        'Cache-Control': 'private, max-age=604800',
      });
    } catch (error) {
      console.error('Get photo error:', error);
      return internalError(c);
    }
  });

  // The daily bonus wheel: one spin every 24 hours. The server keeps when each player last spun
  // and draws the slot the wheel stops on; the app only shows it. See models/DailyBonus.js.
  app.get('/api/bonus/daily', authenticateToken, async (c) => {
    try {
      return c.json(await DailyBonus.status(c.get('user').id));
    } catch (error) {
      console.error('Daily bonus status error:', error);
      return internalError(c);
    }
  });

  app.post('/api/bonus/daily/spin', authenticateToken, async (c) => {
    const userId = String(c.get('user').id);
    try {
      const result = await DailyBonus.spin(c.get('user').id);
      // The new balance, and the wheel closing for a day, reach every phone the player is on
      socketManager.sendCoins(userId, result.coins);
      socketManager.bonusChanged(userId, { available: false, nextSpinIn: result.nextSpinIn });
      console.log(`🎡 Daily bonus: user ${userId} won ${result.prize} coins`);
      return c.json(result);
    } catch (error) {
      if (error.tooEarly) {
        c.header('Retry-After', String(Math.ceil(error.nextSpinIn / 1000)));
        return c.json({ error: error.message, available: false, nextSpinIn: error.nextSpinIn }, 429);
      }
      if (error.notFound) return c.json({ error: 'User not found' }, 404);
      console.error('Daily bonus spin error:', error);
      return internalError(c);
    }
  });

  // Free coins for watching ads: a few videos fill a reward the player then collects, a few
  // times a day. The app reports each video watched; the server counts, pays and keeps the
  // daily limit. See models/AdReward.js.
  const adRewardRefused = (c, error) => {
    if (error.notFound) return c.json({ error: 'User not found' }, 404);
    return c.json({ error: error.message, ...error.status }, error.limitReached ? 429 : 409);
  };

  app.get('/api/rewards/ads', authenticateToken, async (c) => {
    try {
      return c.json(await AdReward.status(c.get('user').id));
    } catch (error) {
      console.error('Ad reward status error:', error);
      return internalError(c);
    }
  });

  app.post('/api/rewards/ads/watched', authenticateToken, async (c) => {
    const userId = String(c.get('user').id);
    try {
      const status = await AdReward.watched(c.get('user').id);
      socketManager.adRewardChanged(userId, status); // the player's other phones count along
      return c.json(status);
    } catch (error) {
      if (error.forPlayer) return adRewardRefused(c, error);
      console.error('Ad watched error:', error);
      return internalError(c);
    }
  });

  app.post('/api/rewards/ads/collect', authenticateToken, async (c) => {
    const userId = String(c.get('user').id);
    try {
      const result = await AdReward.collect(c.get('user').id);
      socketManager.sendCoins(userId, result.coins);
      const { prize, coins, ...status } = result;
      socketManager.adRewardChanged(userId, status);
      console.log(`📺 Ad reward: user ${userId} collected ${prize} coins`);
      return c.json(result);
    } catch (error) {
      if (error.forPlayer) return adRewardRefused(c, error);
      console.error('Ad reward collect error:', error);
      return internalError(c);
    }
  });

  // Web pages: what the store listings link to
  app.get('/app-ads.txt', (c) => c.text(APP_ADS_TXT));
  app.get('/', (c) => c.html(pages.home()));
  app.get('/privacy', (c) => c.html(pages.privacy()));
  app.get('/terms', (c) => c.html(pages.terms()));
  app.get('/delete-account', (c) => c.html(pages.deleteAccount()));

  app.post('/delete-account', passwordLimiter, body, async (c) => {
    try {
      const identifier = cleanText(c.get('body').identifier);
      const { password } = c.get('body');
      const user = identifier && typeof password === 'string' ? await findAccount(identifier) : null;

      if (!user || !(await User.comparePassword(password, user.password_hash))) {
        return c.html(pages.deleteAccount({ error: 'Those details do not match an account.' }), 401);
      }

      await deleteAccount(user);
      return c.html(pages.deleteAccount({ done: true }));
    } catch (error) {
      console.error('Delete account error:', error);
      return c.html(pages.deleteAccount({ error: 'Something went wrong. Please try again.' }), 500);
    }
  });

  // Health check
  app.get('/health', (c) => c.json({ status: 'OK', timestamp: new Date().toISOString() }));

  // Is there a newer app? Asked at every start, before logging in:
  // /api/app/version?platform=android&version=1.0.8 (see models/AppRelease.js)
  app.get('/api/app/version', async (c) => {
    const platform = cleanText(c.req.query('platform')).toLowerCase();
    const version = cleanText(c.req.query('version'));
    try {
      return c.json(await AppRelease.check(platform, version));
    } catch (error) {
      console.error('App version check error:', error.message);
      return internalError(c);
    }
  });

  app.onError((error, c) => {
    if (error.forBody) return c.json({ error: error.message }, error.status);
    console.error('Unhandled request error:', error);
    return internalError(c);
  });

  return app;
}
