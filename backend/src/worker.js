// The Cloudflare Worker: every request, web page, API call or game connection, goes to the one
// GameServer Durable Object (src/GameServer.js), which runs the whole game.
export { GameServer } from './GameServer';

// The object's name. Changing it would start an empty server beside the old one.
const SERVER_NAME = 'namma-rummy';

export default {
  fetch(request, env) {
    const id = env.GAME_SERVER.idFromName(SERVER_NAME);
    // Created near India the first time (the database is in Singapore); it stays where it is
    return env.GAME_SERVER.get(id, { locationHint: 'apac' }).fetch(request);
  },
};
