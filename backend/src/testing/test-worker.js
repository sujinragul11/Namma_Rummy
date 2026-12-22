// The game server as the tests run it (godot/tests/test_server.js starts it): the real Worker,
// plus what the tests need to know which cards are dealt and to fake a database outage.
// Never deployed: wrangler.jsonc's `main` is src/worker.js.
//
// The test launcher tells this server which of its flag files exist with POST /__test/flags
// { rig: '' | 'closed' | 'plain', donkey: true | false, outage: true | false }:
//   rig      rummy deals are fixed: 'closed' deals CLOSED_DEAL below (Close Joker test),
//            'plain' the deck as it comes out of the box, with the first card (A♠) cut
//   donkey   Donkey Master deals the pack unshuffled
//   outage   checking a login fails the way it does when the database does not answer
import worker, { GameServer as LiveGameServer } from '../worker';

const DeckManager = require('../game/DeckManager');
const DonkeyEngine = require('../donkey/DonkeyEngine');
const Session = require('../models/Session');

const flags = { rig: '', donkey: false, outage: false };

// Two hands that sorting by suit leaves without a run, so the joker stays closed for both;
// the first player can make 2-3-4 of spades to open it, the second can make nothing.
const CLOSED_DEAL = {
  joker: '7♥',
  hands: [
    ['2♠', '3♠', '4♠', '9♠', '5♥', '6♥', 'J♥', '2♦', '8♦', 'K♦', '3♣', '10♣', 'Q♣'],
    ['A♠', '5♠', '10♠', 'K♠', '2♥', '9♥', 'Q♥', '4♦', '6♦', 'J♦', '5♣', '8♣', 'A♣'],
  ],
  open: '9♦',
};

// Lays the deck out so that dealing hands out exactly the cards of `deal`:
// the cut card first, then the rest, the open card, and the hands on top.
function stack(deck, deal) {
  const byCode = new Map(deck.map((card) => [card.code, card]));
  const take = (code) => {
    const card = byCode.get(code);
    byCode.delete(code);
    return card;
  };
  const cut = take(deal.joker);
  const hands = deal.hands.map((hand) => hand.map(take));
  const open = take(deal.open);
  // Cards are dealt from the end: the first hand, the second, then the open card
  const onTop = hands.slice().reverse().flatMap((hand) => hand.slice().reverse());
  return [cut, ...byCode.values(), open, ...onTop];
}

const realShuffle = DeckManager.prototype.shuffle;
const realPick = DeckManager.prototype.pickRandomCard;
DeckManager.prototype.shuffle = function () {
  if (!flags.rig) return realShuffle.call(this);
  // The stacked deal is written for one pack of cards, which is what two players get
  if (flags.rig === 'closed' && this.numDecks === 1) this.deck = stack(this.deck, CLOSED_DEAL);
  return this.deck;
};
DeckManager.prototype.pickRandomCard = function () {
  return flags.rig ? this.deck.splice(0, 1)[0] : realPick.call(this);
};

const realDonkeyShuffle = DonkeyEngine.shuffle;
DonkeyEngine.shuffle = (deck) => (flags.donkey ? deck : realDonkeyShuffle(deck));

const realVerify = Session.verify;
Session.verify = function (token) {
  if (flags.outage) return Promise.reject(new Error('connect ECONNREFUSED (test outage)'));
  return realVerify.call(this, token);
};

export class GameServer extends LiveGameServer {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/__test/flags' && request.method === 'POST') {
      const asked = await request.json();
      flags.rig = typeof asked.rig === 'string' ? asked.rig : '';
      flags.donkey = asked.donkey === true;
      flags.outage = asked.outage === true;
      return Response.json(flags);
    }
    return super.fetch(request);
  }
}

export default worker;
