// The game connection: a Socket.IO v4 server (Engine.IO v4 over a WebSocket) for a Cloudflare
// Durable Object, where the socket.io package cannot run.
//
// The apps speak Socket.IO to the server (godot/net/socket_io_client.gd, the Expo app's
// socket.io-client, the backend tests), always over a WebSocket and never by long polling, so
// this speaks the same packets: the Engine.IO open packet and heartbeat, the Socket.IO
// connect with the login token, events, and replies to requests ("acknowledgements").
//
// The server side keeps the parts of Socket.IO's own API that the game code uses, so
// SocketManager, DonkeyManager and the rest work unchanged:
//   io.use((socket, next) => ...)           checks a connection before it is accepted
//   io.on('connection', (socket) => ...)
//   io.to(room).emit(...), io.in(room).fetchSockets(), io.in(room).disconnectSockets(true)
//   io.fetchSockets(), io.sockets.adapter.rooms, io.sockets.sockets
//   socket.id, .data, .handshake.auth, .connected, .join(), .leave(), .emit(), .on(), .disconnect()
// As in Socket.IO, a socket has left all its rooms by the time its 'disconnect' handlers run.

const crypto = require('crypto');

// Socket.IO's own defaults
const PING_INTERVAL_MS = 25000;
const PING_TIMEOUT_MS = 20000;
const CONNECT_TIMEOUT_MS = 45000;
const MAX_PAYLOAD = 1000000;

// Event names an app may not send: Socket.IO's parser refuses them, or an app could make the
// server run its 'disconnect' handlers while still connected
const RESERVED_EVENTS = new Set(['connect', 'connect_error', 'disconnect', 'disconnecting', 'newListener', 'removeListener']);

const newId = () => crypto.randomBytes(15).toString('base64url');

// Runs a handler without letting its failure reach the code that called it, as an exception
// in a Node event handler would have taken the whole server down
const safely = (what, fn, ...args) => {
  try {
    const result = fn(...args);
    if (result && typeof result.catch === 'function') {
      result.catch((error) => console.error(`Socket ${what} handler failed:`, error));
    }
  } catch (error) {
    console.error(`Socket ${what} handler failed:`, error);
  }
};

// Some sockets, picked by rooms: what io.to(room) and io.in(room) return
class Broadcast {
  constructor(io, rooms = new Set(), except = new Set()) {
    this.io = io;
    this.rooms = rooms;
    this.except = except;
  }

  to(room) {
    const rooms = new Set(this.rooms);
    for (const name of [].concat(room)) rooms.add(name);
    return new Broadcast(this.io, rooms, this.except);
  }

  in(room) {
    return this.to(room);
  }

  except(room) {
    const except = new Set(this.except);
    for (const name of [].concat(room)) except.add(name);
    return new Broadcast(this.io, this.rooms, except);
  }

  // The sockets in any of the rooms (every socket when no room was named), minus the excepted
  sockets() {
    const { adapter, sockets } = this.io.sockets;
    let ids;
    if (this.rooms.size === 0) {
      ids = new Set(sockets.keys());
    } else {
      ids = new Set();
      for (const room of this.rooms) for (const id of adapter.rooms.get(room) || []) ids.add(id);
    }
    for (const room of this.except) for (const id of adapter.rooms.get(room) || []) ids.delete(id);
    return [...ids].map((id) => sockets.get(id)).filter(Boolean);
  }

  emit(event, ...args) {
    const packet = eventPacket(event, args);
    for (const socket of this.sockets()) socket.sendPacket(packet);
    return true;
  }

  async fetchSockets() {
    return this.sockets();
  }

  disconnectSockets(close = false) {
    for (const socket of this.sockets()) socket.disconnect(close);
  }
}

// "42" + ["event", ...args]: an event for the app. Socket.IO leaves functions out.
function eventPacket(event, args) {
  return '42' + JSON.stringify([event, ...args.filter((arg) => typeof arg !== 'function')]);
}

// One player's connection, as the game code sees it
class Socket {
  constructor(io, connection, auth, request) {
    this.io = io;
    this.connection = connection;
    this.id = newId();
    this.data = {};
    this.connected = false;
    this.rooms = new Set();
    this.listeners = new Map(); // event -> handlers, in the order they were added
    const url = new URL(request.url);
    this.handshake = {
      auth: auth && typeof auth === 'object' ? auth : {},
      headers: Object.fromEntries(request.headers),
      address: request.headers.get('cf-connecting-ip') || '',
      time: new Date().toString(),
      issued: Date.now(),
      url: url.pathname + url.search,
      query: Object.fromEntries(url.searchParams),
      secure: url.protocol === 'https:',
      xdomain: Boolean(request.headers.get('origin')),
    };
  }

  // What VoiceRelay.congested looks at. A Cloudflare WebSocket does not say how much it still
  // has to send, so a connection only counts as behind once it has closed.
  get conn() {
    return {
      readyState: this.connection.closed ? 'closed' : 'open',
      writeBuffer: [],
      transport: { socket: { bufferedAmount: 0 } },
    };
  }

  get disconnected() {
    return !this.connected;
  }

  on(event, handler) {
    if (!this.listeners.has(event)) this.listeners.set(event, []);
    this.listeners.get(event).push(handler);
    return this;
  }

  off(event, handler) {
    const handlers = this.listeners.get(event);
    if (handlers) this.listeners.set(event, handlers.filter((h) => h !== handler));
    return this;
  }

  dispatch(event, args) {
    for (const handler of [...(this.listeners.get(event) || [])]) safely(`"${event}"`, handler, ...args);
  }

  join(room) {
    for (const name of [].concat(room)) {
      if (this.rooms.has(name)) continue;
      this.rooms.add(name);
      const { rooms } = this.io.sockets.adapter;
      if (!rooms.has(name)) rooms.set(name, new Set());
      rooms.get(name).add(this.id);
    }
  }

  leave(room) {
    if (!this.rooms.delete(room)) return;
    const { rooms } = this.io.sockets.adapter;
    const members = rooms.get(room);
    if (!members) return;
    members.delete(this.id);
    if (members.size === 0) rooms.delete(room);
  }

  // The other sockets in a room: socket.to(room).emit(...)
  to(room) {
    return new Broadcast(this.io, new Set([].concat(room)), new Set([this.id]));
  }

  emit(event, ...args) {
    this.sendPacket(eventPacket(event, args));
    return true;
  }

  sendPacket(packet) {
    if (this.connected) this.connection.send(packet);
  }

  // Ends this connection to the game. With `close`, the WebSocket itself is closed as well.
  disconnect(close = false) {
    if (!this.connected) return this;
    this.connection.send('41');
    this.closed('server namespace disconnect');
    if (close) this.connection.close('forced close');
    return this;
  }

  // Socket.IO's order: 'disconnecting' with the rooms still joined, then out of every room
  // and out of io.sockets, then 'disconnect'
  closed(reason) {
    if (!this.connected) return;
    this.dispatch('disconnecting', [reason]);
    for (const room of [...this.rooms]) this.leave(room);
    this.io.sockets.sockets.delete(this.id);
    this.connected = false;
    if (this.connection.socket === this) this.connection.socket = null;
    this.dispatch('disconnect', [reason]);
  }
}

// One WebSocket: the Engine.IO layer under a Socket
class Connection {
  constructor(io, ws, request) {
    this.io = io;
    this.ws = ws;
    this.request = request;
    this.closed = false;
    this.socket = null; // once the app has connected with its login token
    this.connecting = false;

    ws.addEventListener('message', (event) => this.received(event.data));
    ws.addEventListener('close', () => this.close('transport close'));
    ws.addEventListener('error', () => this.close('transport error'));

    this.send('0' + JSON.stringify({
      sid: newId(),
      upgrades: [],
      pingInterval: PING_INTERVAL_MS,
      pingTimeout: PING_TIMEOUT_MS,
      maxPayload: MAX_PAYLOAD,
    }));
    this.connectTimer = setTimeout(() => {
      if (!this.socket) this.close('connect timeout');
    }, CONNECT_TIMEOUT_MS);
    this.schedulePing();
  }

  send(packet) {
    if (this.closed) return;
    try {
      this.ws.send(packet);
    } catch (error) {
      this.close('transport error');
    }
  }

  // The heartbeat: a ping every PING_INTERVAL_MS, and a connection that does not answer
  // within PING_TIMEOUT_MS is gone
  schedulePing() {
    clearTimeout(this.pingTimer);
    this.pingTimer = setTimeout(() => {
      this.send('2');
      this.pongTimer = setTimeout(() => this.close('ping timeout'), PING_TIMEOUT_MS);
    }, PING_INTERVAL_MS);
  }

  received(data) {
    if (this.closed) return;
    if (typeof data !== 'string') return; // binary packets are not used by the game
    if (data.length > MAX_PAYLOAD) {
      this.close('transport error');
      return;
    }
    switch (data[0]) {
      case '3': // pong
        clearTimeout(this.pongTimer);
        this.schedulePing();
        break;
      case '2': // a ping from the app (Engine.IO v3 habits): answer it
        this.send('3' + data.slice(1));
        break;
      case '4': // a Socket.IO packet
        this.receivedMessage(data.slice(1));
        break;
      case '1': // the app closes the connection
        this.close('transport close');
        break;
      default: // 5 upgrade, 6 noop
        break;
    }
  }

  receivedMessage(message) {
    const type = message[0];
    let body = message.slice(1);
    // Only the main namespace "/" exists here
    if (body[0] === '/') {
      const comma = body.indexOf(',');
      const namespace = comma === -1 ? body : body.slice(0, comma);
      body = comma === -1 ? '' : body.slice(comma + 1);
      if (namespace !== '/') {
        this.send(`44${namespace},${JSON.stringify({ message: 'Invalid namespace' })}`);
        return;
      }
    }

    switch (type) {
      case '0': { // connect, with the login token
        let auth = {};
        if (body) {
          try {
            auth = JSON.parse(body);
          } catch (error) {
            this.close('parse error');
            return;
          }
        }
        this.connect(auth);
        break;
      }
      case '1': // the app disconnects
        if (this.socket) this.socket.closed('client namespace disconnect');
        break;
      case '2': // an event, perhaps with a reply id
        this.receivedEvent(body);
        break;
      default: // 3: a reply to the server (the server asks nothing); 5, 6: binary
        break;
    }
  }

  receivedEvent(body) {
    let digits = 0;
    while (digits < body.length && body[digits] >= '0' && body[digits] <= '9') digits++;
    const replyId = digits > 0 ? body.slice(0, digits) : null;
    let packet;
    try {
      packet = JSON.parse(body.slice(digits));
    } catch (error) {
      this.close('parse error');
      return;
    }
    if (!Array.isArray(packet) || typeof packet[0] !== 'string' || RESERVED_EVENTS.has(packet[0])) {
      this.close('parse error');
      return;
    }
    const socket = this.socket;
    if (!socket || !socket.connected) return;

    const args = packet.slice(1);
    if (replyId !== null) {
      let replied = false;
      args.push((...response) => {
        if (replied) return;
        replied = true;
        socket.sendPacket(`43${replyId}${JSON.stringify(response)}`);
      });
    }
    socket.dispatch(packet[0], args);
  }

  // The app asks to join with its login: every io.use() check runs in turn, then the socket
  // is in, or the app hears why not ("44" with { message, data })
  async connect(auth) {
    if (this.socket || this.connecting) return;
    this.connecting = true;
    const socket = new Socket(this.io, this, auth, this.request);
    let refusal = null;
    for (const check of this.io.middlewares) {
      refusal = await new Promise((resolve) => {
        try {
          check(socket, (error) => resolve(error || null));
        } catch (error) {
          resolve(error);
        }
      });
      if (refusal) break;
    }
    this.connecting = false;
    if (this.closed) return;
    if (refusal) {
      const reply = { message: refusal.message };
      if (refusal.data !== undefined) reply.data = refusal.data;
      this.send('44' + JSON.stringify(reply));
      return;
    }

    clearTimeout(this.connectTimer);
    this.socket = socket;
    socket.connected = true;
    this.io.sockets.sockets.set(socket.id, socket);
    socket.join(socket.id);
    this.send('40' + JSON.stringify({ sid: socket.id }));
    for (const listener of this.io.connectionListeners) safely('connection', listener, socket);
  }

  close(reason) {
    if (this.closed) return;
    this.closed = true;
    clearTimeout(this.connectTimer);
    clearTimeout(this.pingTimer);
    clearTimeout(this.pongTimer);
    if (this.socket) this.socket.closed(reason);
    try {
      this.ws.close(1000, '');
    } catch (error) {
      // already closed by the other side
    }
  }
}

class SocketServer {
  constructor() {
    this.middlewares = [];
    this.connectionListeners = [];
    // Socket.IO's main namespace: every socket by id, and each room's socket ids
    this.sockets = { sockets: new Map(), adapter: { rooms: new Map() } };
  }

  use(check) {
    this.middlewares.push(check);
    return this;
  }

  on(event, listener) {
    if (event !== 'connection' && event !== 'connect') throw new Error(`Unsupported server event: ${event}`);
    this.connectionListeners.push(listener);
    return this;
  }

  to(room) {
    return new Broadcast(this).to(room);
  }

  in(room) {
    return this.to(room);
  }

  except(room) {
    return new Broadcast(this).except(room);
  }

  emit(event, ...args) {
    return new Broadcast(this).emit(event, ...args);
  }

  fetchSockets() {
    return new Broadcast(this).fetchSockets();
  }

  disconnectSockets(close = false) {
    new Broadcast(this).disconnectSockets(close);
  }

  // A request to /socket.io/: the app opening its WebSocket
  handleRequest(request) {
    const url = new URL(request.url);
    const refuse = (code, message) => new Response(JSON.stringify({ code, message }), {
      status: 400,
      headers: { 'Content-Type': 'application/json' },
    });
    if (url.searchParams.get('EIO') !== '4') return refuse(5, 'Unsupported protocol version');
    if (url.searchParams.get('transport') !== 'websocket') return refuse(0, 'Transport unknown');
    if ((request.headers.get('upgrade') || '').toLowerCase() !== 'websocket') return refuse(3, 'Bad request');

    const [client, server] = Object.values(new WebSocketPair());
    server.accept();
    new Connection(this, server, request); // eslint-disable-line no-new
    return new Response(null, { status: 101, webSocket: client });
  }
}

module.exports = SocketServer;
