# Rummy Multiplayer Game

A real-time multiplayer Rummy card game: a game server made with Hono on Cloudflare Workers,
and a Godot game client (the older React Native app in `mobile/` uses the same server).

## Features

- **Real-time Multiplayer**: Play with friends using WebSocket connections
- **Play Now (automatic matchmaking)**: pick a game and tap Play Now; the server seats you with other players who want the same table, without a room code. Players in the same region (the phone's time zone) are matched first; after 8 seconds the search widens to time zones up to 3 hours away, after 16 seconds to everyone. A 2-seat table starts as soon as two are found; a 6-seat table starts when it is full, or 15 seconds after its second player is found, with whoever is there
- **Computer players** (since 18 November 2026): once the player who has waited longest has waited 10 seconds (`MATCH_BOT_SECONDS`), computer players take every empty seat of a Play Now (rummy) or Play Online (Donkey Master) table and it starts. The owner's choice: they look exactly like people in the app (a username, a letter picture, a profile with games and coins); only the rules and the terms say that computer players fill empty seats. Each is an ordinary account marked `is_bot` (`backend/src/bots/BotAccounts.js`; 40 are made at server start, more when all are busy) that nobody can log in to. It pays entries and wins pots like anyone, and is topped up with coins when short (type `bot_topup`). Rummy: `RummyBrain` finds the best grouping of a hand, takes the open card only when it clearly helps, discards, declares a ready hand and drops a hopeless one at the start (about 8 hands in 100); it knows only what a player in its seat knows (a closed joker stays unknown until it has a pure sequence). Donkey Master: `DonkeyBrain` ducks under the best card, dumps high cards on a cut. They pause 1 to 4.5 seconds over a move like people; once every person has left a table they play it out at once so the pot is settled. Private tables never get computer players.
- **Request Card (Donkey Master)** (since 19 November 2026, the owner's rules): between tricks a player may ask the player next to them (the nearest player still in play on the left or the right, never anyone else) for their cards, with the "Request Your Card" pill beside that seat. The asked player gets Accept and Reject and 10 seconds (`DONKEY_REQUEST_SECONDS`); unanswered, the request expires. Only an Accept moves cards, and then ALL of the asked player's cards go to the one who asked, and the asked player is out and safe at once (the Master if nobody is out yet). They cannot accept while a card of theirs is in the trick being played. Whoever asked waits 10 seconds (`DONKEY_REQUEST_GAP_SECONDS`) before asking again, whatever the answer. Everyone at the table sees each request on the seats (ASKED / ASKING with the time running down, then ACCEPTED, REJECTED or NO ANSWER) and the cards fly between the seats. The server checks all of it (`backend/src/donkey/DonkeyEngine.js`, `requestCard` / `answerRequest`). Computer players always accept, answering before they play; now and then one asks a neighbour holding 4 cards or fewer.
- **Multiple Game Modes**: Close Joker 240 (the joker stays hidden until you make a pure sequence; a green dot on a player's avatar shows who has seen it), Pool 101, Pool 201, and Deals Rummy (2 or 3 deals). The server also still plays Points Rummy, but the app's menu no longer offers it: Close Joker took its tile
- **Coins**: Every account starts with 50,000 play coins. Points Rummy (server only, see above) is played for coins a point (free, 5, 10, 20, 50, 100, 200 or 500): each loser pays the winner their points times that value, and what 80 points cost is held while playing. A Pool or Deals table has an entry (free, 500, 1,000, 2,000, 5,000, 10,000, 25,000 or 50,000); each player pays it to sit down and the winner of the game takes the whole pot. Leaving before the cards are dealt gives the entry back; a game that ends without a winner returns every entry. Coins are play money: they cannot be bought, transferred or cashed out
- **Profile photos**: Settings > Profile photo picks a picture from the phone's gallery (Android, and the PC test builds; Godot has no picker on iOS yet). The phone turns it upright, cuts it square and sends a small JPEG; it shows at the table, in the lobby, in friends lists and in the top bar. It can be removed again, and goes with a deleted account
- **Friends**: Add friends by username, see who is online or in a game, open a private table (Play with Friends) and invite a friend to it with one tap, share the room code on WhatsApp
- **Turn Timer**: 30 seconds per turn; the server plays for a player who runs out of time and drops them after three misses in a row
- **Cross-platform**: Works on iOS and Android
- **Persistent Games**: Finished games and results are saved to PostgreSQL database
- **Games survive a server restart**: every game in progress is kept in the database after each move; when the server comes back the players are put back at their table with the same cards, and the turn clock starts again
- **Stay logged in**: a login lasts until the player logs out, through closing the app, restarts and days away. The server keeps each login (only a hash of its token) and checks it on every request and connection, so logging out, deleting the account or `npm run revoke-logins` ends it at once
- **Things to throw**: a small button beside each opponent at the table opens 20 playful items (an aruval, a knife, a ghost, a cake, chocolate, a tomato, an egg, a bomb, a chappal, a coconut, a hammer, a boxing glove, a firecracker, a chili, ice, a balloon, a rose, a crown, chai, money). The chosen one flies from the thrower's picture to that player's and plays its own cartoon scene there, seen by the whole table. It never touches the cards, the turn or the clock (`godot/scenes/table_throws.gd`, `backend/src/socket/Throwables.js`)

## Tech Stack

### Close Joker rejoin

After reaching 240 points or more, a player who stays at the table can tap **Rejoin** on the
round scorecard before the between-round countdown ends. Each rejoin costs 50% of the table's
original entry (free tables remain free), added to the winner's pot. The player returns next
round with one point more than the highest score among players still in the match: for
example, 130 and 144 means rejoining at 145. If this would be 240 or more, rejoining is not
available. Leaving voluntarily does not qualify. Rejoining needs at least two players still
in the match: when a round leaves only one, that player has won and is paid at once, and
nobody can rejoin. Each player can rejoin the same game at most 3 times. Payment and the
restored seat are saved together; insufficient coins leave both the balance and eliminated
seat unchanged.

### Backend
- **Cloudflare Workers** with one **Durable Object** (`GameServer`) that runs the whole game:
  every connection, the tables in play, matchmaking and the computer players live in it, as
  they lived in one Node process before (moved from Render and Express on 2026-12-22)
- **Hono** for the HTTP API and the web pages (`backend/src/app.js`)
- **Socket.IO v4** wire protocol for real-time play, spoken by `backend/src/realtime/SocketServer.js`
  (the socket.io package cannot run on Cloudflare; the apps' clients are unchanged)
- **PostgreSQL** on Neon for data persistence, through `pg` over Cloudflare's TCP sockets
- **Login tokens** kept as server-side sessions (`backend/src/models/Session.js`)
- **bcrypt** password hashes, checked with a copy of bcryptjs that lets the game run on while
  it works (`backend/src/vendor/bcryptjs.js`)

### Mobile App
- **React Native** with Expo
- **Zustand** for state management
- **React Navigation** for navigation
- **React Native Paper** for UI components
- **Socket.IO Client** for real-time connection

## Project Structure

```
rummy-multiplayer/
├── backend/
│   ├── src/
│   │   ├── worker.js              # Cloudflare Worker: sends every request to the GameServer
│   │   ├── GameServer.js          # The Durable Object that runs the game
│   │   ├── app.js                 # HTTP API and web pages (Hono)
│   │   ├── realtime/
│   │   │   └── SocketServer.js    # Socket.IO v4 server on Cloudflare WebSockets
│   │   ├── testing/
│   │   │   └── test-worker.js     # The server as the tests run it (fixed deals, outages)
│   │   ├── config.js              # Settings that must be set before going public
│   │   ├── pages.js               # Privacy policy, terms and account deletion web pages
│   │   ├── database/
│   │   │   ├── db.js              # Database connection
│   │   │   └── migrate.js         # Database migrations
│   │   ├── models/
│   │   │   ├── User.js            # User model
│   │   │   ├── Friend.js          # Friendships and friend requests
│   │   │   └── Game.js            # Game model
│   │   ├── game/
│   │   │   ├── GameEngine.js      # Core game logic
│   │   │   ├── DeckManager.js     # Card deck management
│   │   │   └── Validator.js       # Game rules validation
│   │   └── socket/
│   │       ├── SocketManager.js   # WebSocket management
│   │       └── FriendsManager.js  # Friends lists, who is online, invitations
│   ├── package.json
│   ├── wrangler.jsonc             # The Worker's Cloudflare settings
│   ├── .env                       # This PC's database (npm start)
│   └── .env.example
├── mobile/
│   ├── src/
│   │   ├── screens/
│   │   │   ├── HomeScreen.js      # Home screen
│   │   │   ├── GameLobbyScreen.js # Game lobby
│   │   │   ├── GameScreen.js      # Main game screen (landscape table)
│   │   │   └── ProfileScreen.js   # User profile
│   │   ├── store/
│   │   │   ├── authStore.js       # Login state
│   │   │   └── gameStore.js       # Game socket and table state
│   │   ├── services/
│   │   │   └── api.js             # HTTP client
│   │   ├── utils/
│   │   │   ├── constants.js       # Server URLs, colors
│   │   │   ├── rummy.js           # Meld rules for on-screen hints (mirrors backend Validator.js)
│   │   │   └── dialogs.js         # Alerts that also work on web
│   │   └── components/
│   │       └── PlayingCard.js     # A single card
│   ├── App.js                     # Main app component
│   ├── package.json
│   └── .env
├── godot/                         # Godot 4 game client (replacing mobile/)
│   ├── project.godot
│   ├── autoload/
│   │   ├── config.gd              # Server address, saved login, sound switches
│   │   ├── sound.gd               # Music and sound effects (the `Sound` autoload)
│   │   ├── ui.gd                  # Theme, message boxes, notices
│   │   └── fx.gd                  # Fireworks, confetti, sparkles, flash, shake, banners (`Fx`)
│   ├── audio/                     # The sounds and the two tunes, as .wav files
│   ├── tools/
│   │   └── make_audio.js          # Makes every file in audio/ from code (no recordings)
│   ├── net/
│   │   ├── socket_io_client.gd    # Socket.IO v4 client for Godot
│   │   └── game_client.gd         # Login, game socket, table state (the `Game` autoload)
│   ├── rules/
│   │   └── rummy.gd               # Meld rules for on-screen hints (mirrors backend Validator.js)
│   ├── scenes/
│   │   ├── main.tscn              # Picks the screen: home, lobby or table
│   │   ├── home.tscn              # Login / register; the menu: player bar, game tiles, bottom bar
│   │   ├── game_tile.gd           # A big coloured tile of the menu, drawn in code
│   │   ├── menu_overlay.gd        # A box over the menu: table setup, room code, the rules
│   │   ├── lobby.tscn             # Room code and players
│   │   ├── friends.tscn           # The friends list, over the home screen or the lobby
│   │   ├── profile.gd             # The player's own account (code-built box): photo, name, coins, statistics
│   │   ├── table.tscn             # The card table: oval felt with a wooden rim, seats, piles, the hand
│   │   ├── table_cloth.gd         # The table itself, drawn in code: floor, wooden rim, lit felt
│   │   ├── card.gd                # A playing card, drawn in code; can be tapped or carried
│   │   ├── player_badge.gd        # A player's avatar with the turn clock as a ring around it
│   │   ├── sound_switches.gd      # The music and sound on/off buttons
│   │   ├── drifting_suits.gd      # Faint card suits rising behind the home screen and lobby
│   │   └── felt.gd                # The green table cloth behind every screen
│   ├── assets/                    # Logo, boot splash and app icons, made from the Namma Rummy logo
│   ├── export_presets.cfg         # Android and iOS export settings (package name, icons, version code)
│   └── tests/                     # Rule cross-check, two-player client test, UI tour, effects preview, store rules
├── store/                         # Store listing texts, form answers and graphics
├── docs/                          # Static web pages: the privacy policy (publish with GitHub Pages)
├── build-android.bat              # Builds the .aab for Google Play and an .apk for a phone
├── sign-android.bat               # Signs a bundle that was built without the upload key
└── README.md
```

## Setup Instructions

**Quick start on Windows:** once the steps below have been done once, double-click
`start-dev.bat` in this folder. It opens the backend and the Expo dev server in their own
windows, each in the right folder, and leaves alone whichever is already running.
The backend runs from `backend/`; every `expo` command runs from `mobile/`.

### Prerequisites

1. **Node.js** (v20 or higher)
2. **PostgreSQL** database
4. **Expo Go** from the Play Store / App Store on your phone, on the same Wi-Fi as your PC.
   The store version only runs the newest Expo SDK; this project is on SDK 57. If Expo Go says
   the project is incompatible, upgrade the project (`npx expo install expo@latest`, then
   `npx expo install --fix`, in `mobile/`).
   Some office Wi-Fi networks block phone-to-PC traffic; if the phone cannot load the app,
   connect the PC to the phone's hotspot instead.

### Database Setup

1. Install PostgreSQL and create a database:
```bash
createdb My_Rummy -U postgres
```

2. Set password for PostgreSQL user:
```bash
psql -U postgres
ALTER USER postgres WITH PASSWORD 'sujin';
\q
```

### Backend Setup

1. Navigate to backend directory:
```bash
cd rummy-multiplayer/backend
```

2. Install dependencies:
```bash
npm install
```

3. Run database migrations:
```bash
npm run migrate
```
   Run this again whenever you update the code. It is safe to repeat, and it brings a
   database made by an older version up to date (for example, it lets an account be
   registered with a phone number and no email).

4. Start the backend server:
```bash
npm start
```

The backend will run on `http://localhost:3001`. `npm start` runs the same Cloudflare Worker
that runs live, on this PC (`wrangler dev`, with the database in `backend/.env`), and restarts
it whenever a backend file is saved. The first time, Windows may ask whether `workerd` may use
the network: allow it on private networks, or phones on the Wi-Fi cannot reach the server.

Games in progress survive a restart of the server: each one is written into its row of the
`games` table (column `snapshot`, which the server adds by itself) before a move is answered,
and loaded again at startup. The players see "Reconnecting..." for a few seconds and then play
on, so a restart after saving a file does not end the games on it.

### Mobile App Setup

1. Navigate to mobile directory:
```bash
cd rummy-multiplayer/mobile
```

2. Install dependencies:
```bash
npm install
```

3. Start the Expo development server:
```bash
npm start
```

4. Scan the QR code from the terminal with Expo Go (Android) or the Camera app (iOS).

The app finds the backend by itself: it uses port 3001 on the machine that is running Expo,
so there is no IP address to edit. To use a server somewhere else, set `EXPO_PUBLIC_API_URL`
and `EXPO_PUBLIC_SOCKET_URL` in `mobile/.env`.

5. Or run on an emulator / in a browser:
```bash
# For Android
npm run android

# For iOS
npm run ios

# For web
npm run web
```

### Godot Client

`godot/` is the game client made with Godot 4.7. It uses the same backend as the Expo app,
so start the backend first (`npm start` in `backend/`).

1. In Godot's Project Manager choose **Import** and pick `rummy-multiplayer/godot/project.godot`.
2. Press **F5** to run. Register or log in, then create a game or join one with a room code.

**Quickest way to play on Windows:** double-click `play-godot.bat` in this folder. It starts
the backend if needed and opens the game twice, player 1 on the left half of the screen and
player 2 on the right, each with its own login. (If Godot is not in your Downloads folder,
correct the `GODOT` line at the top of that file.)

**Two players on one PC:** every running copy needs its own login. In the editor open
**Debug → Customize Run Instances…**, enable multiple instances (2), and give the second
instance the launch argument `--profile=two`. From a terminal the same thing is
`godot --path godot --profile=two`.

**Server address:** the client looks for the backend at `http://127.0.0.1:3001`. To use
another machine, type its address into the **Server** field on the login form
(for example `192.168.1.5:3001`); it is remembered.

**On a phone** (the test `.apk` from `build-android.bat debug`): the phone and the PC that
runs the backend must be on the same network, and not every Wi-Fi lets a phone reach a PC
(office networks often do not). What always works is the PC's own hotspot: switch on
Settings > Network & internet > Mobile hotspot, connect the phone to it, and open the game.
The test build starts with `192.168.137.1:3001` in the Server field, which is the PC's
address on its own hotspot. On any other network, type one of the addresses the backend
prints when it starts ("To play from a phone on the same network...").

What it does so far: login and register, lobby, the full table (draw, group, discard, declare,
drop, turn clock), round and game results, pool rounds, and coming back after a lost
connection.

It is laid out for a phone held sideways (the screen is 720 units tall, buttons and cards are
finger-sized, wider phones get wider cards). Cards can be tapped to select them or carried
with a finger: onto another group, between two groups or beside either end of the hand to
start a new group, or onto the open pile to discard. Every move is shown as a card travelling: the deal, a draw, a
discard, and what the other players do. On a phone the form moves above the on-screen
keyboard, the back button asks before leaving a game, and the screen stays clear of the
notch; those four were written against the engine's API and have not been tried on a device
yet. It runs on the PC; `build-android.bat` makes the Android files (see
[Publishing to Google Play and the App Store](#publishing-to-google-play-and-the-app-store)).

**Sound and effects:** the home screen and the lobby play one tune, the table another, and
every move has its sound: cards, turns, the clock's last five seconds, melds, declaring,
winning and losing. Big moments get a show on top: a banner when a round is dealt, stars over
a meld just made, the table shaking on a declaration, fireworks and confetti for the winner,
red at the edges of the screen when time runs out. The two round buttons (on the home screen
and in the table's top bar) switch music and sound off; the choice is remembered. A window
that is not in front is silent, so two copies on one PC do not play over each other, and
`--mute` silences a whole run.

Every sound is made by `godot/tools/make_audio.js` from code alone (no recordings, so nothing
to license). To change one, edit its recipe and run `node tools/make_audio.js` in `godot/`,
then open the project in the Godot editor once so it is imported. To use a recording instead,
replace the `.wav` in `godot/audio/` and keep its name. Loudness of each effect is set in the
`EFFECTS` table at the top of `autoload/sound.gd`.

**Tests** (run from `godot/`, against a test backend, never the real one: they register
throwaway accounts). `tests/test_server.js` is that backend: the real server code on its own
port and database, dealing fixed hands while the flag file exists.

```bash
# The test backend, with a fresh throwaway database (stop it with Ctrl+C when done)
node tests/test_server.js --fresh --port=3101 --db=My_Rummy_test --rig-flag=<file>

# Rules: compare rules/rummy.gd with answers from the server's Validator
godot --headless --path . res://tests/rules_crosscheck.tscn -- --vectors=<file.json>

# Network: two players play through real games
godot --headless --path . res://tests/client_e2e.tscn -- --server=http://127.0.0.1:3101 --rig-flag=<file>

# Coins: entries, refunds, the pot to the winner, tables one cannot afford
godot --headless --path . res://tests/coins_e2e.tscn -- --server=http://127.0.0.1:3101

# Profile photos: made on the phone (EXIF turning, square cut), saved, seen by another player at
# the table, in the friends list and in a badge, replaced, removed, refused when not a small picture
godot --headless --path . res://tests/avatar_e2e.tscn -- --server=http://127.0.0.1:3101 --mute

# Restarts: kills the server in the middle of a game and checks the players play on with the same
# cards. This one starts and stops its own test backend, on the port and database given here
godot --headless --path . res://tests/server_restart.tscn -- --port=3112 --db=My_Rummy_restart_test

# Logins: still valid 400 days later and after a server restart, kept while the server cannot check
# them, ended by logging out, by revoke-logins and with the account. Starts its own test backend too
godot --headless --path . res://tests/session_e2e.tscn -- --port=3141 --db=My_Rummy_session_test

# Things to throw, through a real server: who sees a throw, what is refused, the pace limit, blocked
# players. Starts its own test backend too
godot --headless --path . res://tests/throw_e2e.tscn -- --port=3181 --db=My_Rummy_throw_test

# Things to throw, on a table with no server: the buttons beside the seats at 2, 4 and 6 players,
# the choice opened and closed with a finger, every item's scene (pictures with a window)
godot --path . res://tests/throw_preview.tscn -- --profile=throwpreview --mute --shots=<folder>

# Loading screen: the logo stays until the server answers and accepts the login (no server yet, a new
# server address, a saved login, a server away or unable to check logins, an ended login, a game in
# progress). Starts its own test backend; nothing may answer on the port after the one given
godot --headless --path . res://tests/loading_tour.tscn -- --port=3171 --db=My_Rummy_load_test --profile=loadtour --mute

# Phone sign-up with SMS codes, through the real login form: no email field, a code to type
# (wrong code, a new code after the countdown, changing the number), then "Forgot password?"
# with a code and a new password, which ends the account's other logins. Its test backend sends
# no SMS: start it with a fixed code and a short wait between codes:
#   node tests/test_server.js --fresh --port=3131 --db=My_Rummy_phone_test --sms-code=246810 --sms-resend=3
godot --headless --path . res://tests/phone_tour.tscn -- --profile=phonetour --server=http://127.0.0.1:3131 --mute

# Ads: shown only when leaving a finished game, never before sitting down or between rounds
# (stand-in ads; needs the normal 12 s break between rounds, so not a server started with
# NEXT_ROUND_SECONDS)
godot --headless --path . res://tests/ads_policy.tscn -- --profile=adstest --server=http://127.0.0.1:3101

# The game connection packet by packet (run from backend/, about a minute): what the apps'
# Socket.IO clients rely on, and what a broken or hostile client must not get away with
node tests/socket-protocol.js --url=http://127.0.0.1:3101

# Computer players (run from backend/). Whole games of computer players only, no server:
node tests/bots-brain.js --games=40
# and at real tables over sockets: a lone player's Play Now and Play Online tables filled, games
# played out, coins, two people seated together, private tables left alone, a deserted table
# finished by them. The test backend must let them in after 2 s (the others keep them out):
#   NEXT_ROUND_SECONDS=2 node ../godot/tests/test_server.js --fresh --port=3221 --db=My_Rummy_bots_test --bot-seconds=2
node tests/bots-e2e.js --url=http://127.0.0.1:3221 --db=My_Rummy_bots_test

# Donkey Master Request Card over sockets (run from backend/): only between tricks, only the
# neighbours, the wait, reject, expiry, the whole hand on accept, a computer player accepting.
# Its test backend needs short request times and computer players after 2 s:
#   DONKEY_TURN_SECONDS=20 DONKEY_TRICK_PAUSE_SECONDS=0.2 DONKEY_DEAL_SECONDS=0 DONKEY_REQUEST_SECONDS=3 DONKEY_REQUEST_GAP_SECONDS=3 \
#     node ../godot/tests/test_server.js --fresh --port=3241 --db=My_Rummy_requests_test --bot-seconds=2
node tests/donkey-requests-e2e.js --url=http://127.0.0.1:3241
# and on screen, no server (pills, the answer box, tags, a hand received; pictures with a window)
godot --path . res://tests/donkey_request_preview.tscn --position -6000,-6000 -- --profile=requestpreview --mute --server=http://127.0.0.1:9 --shots=<folder>

# Free coins for watching ads: the pill, the box, stand-in videos counted by the server, collecting,
# the day's limit and a new day (about two minutes). Its test backend's day lasts a minute:
#   set AD_REWARD_DAY_SECONDS=60
#   node tests/test_server.js --fresh --port=3101 --db=My_Rummy_test
godot --headless --path . res://tests/reward_tour.tscn -- --profile=rewardtour --server=http://127.0.0.1:3101 --mute

# Play Now: tiles, setup boxes, the search box and matched tables, through the real screens with two
# screenless players. Start its test backend with short waits first:
#   MATCH_REGION_SECONDS=2 MATCH_NEARBY_SECONDS=4 MATCH_FILL_SECONDS=3 NEXT_ROUND_SECONDS=2 node tests/test_server.js --fresh --port=3101 --db=My_Rummy_test
godot --headless --path . res://tests/match_e2e.tscn -- --profile=matchtest --server=http://127.0.0.1:3101 --mute

# Screens: drives the real UI through three games (points, pool, Close Joker) and saves a picture of each step
godot --path . res://tests/ui_tour.tscn -- --profile=uitour --server=http://127.0.0.1:3101 --shots=<folder> --rig-flag=<file>

# Effects: plays every sound and effect once, checks sound reaches the mixer, saves pictures (needs no server)
godot --path . res://tests/fx_preview.tscn -- --profile=fxpreview --mute --shots=<folder>

# Scorecard and game result: a Pool round, the end of a Pool game, a Deals round and six players, from
# made-up results; checks them and saves a picture of each (needs no server; --headless only checks)
godot --path . res://tests/scorecard_preview.tscn -- --profile=scorepreview --mute --shots=<folder>

# Friends, play again, profile: drives them through the real screens with two more players.
# With a window and --shots it saves pictures; with --headless and without --shots it only checks
godot --path . res://tests/friends_tour.tscn -- --profile=friendstour --server=http://127.0.0.1:3101 --shots=<folder> --mute

# Store rules: delete an account in the app, privacy links, no developer options in a store build
godot --headless --path . res://tests/store_release.tscn -- --profile=storetest --server=http://127.0.0.1:3101 --store-build

# "Update available": the box an older phone app shows when it starts (Update now / Later,
# "Update needed" with no way past it, never over a table, asked again after a long time in the
# background), and the server side (run from backend/): the version check, the script behind
# set-app-version.bat, and the message for 1.0.7, which cannot ask. Its test backend must read a
# new announcement at once:
#   APP_RELEASE_CACHE_SECONDS=0 node tests/test_server.js --fresh --port=3101 --db=My_Rummy_test
godot --headless --path . res://tests/update_tour.tscn -- --profile=updatetest --server=http://127.0.0.1:3101 --db=My_Rummy_test
node tests/app-version.js --url=http://127.0.0.1:3101 --db=My_Rummy_test
# and pictures of the box, with no server
godot --path . res://tests/update_preview.tscn -- --profile=updatepreview --mute --shots=<folder>
```

## Game Rules

### Basic Rummy Rules
- Each player gets 13 cards (one deck for 2 players, two decks for 3 to 6)
- A card is cut as the joker: every card of that rank is wild, along with the printed jokers
- On your turn: draw from the deck or the open pile, then discard one card
- **Pure Sequence**: 3+ consecutive cards of same suit, no wild card standing in (mandatory)
- **Impure Sequence**: Consecutive cards with joker wildcards
- **Set**: 3 or 4 cards of same rank, different suits
- To declare, all 13 cards must be in melds, with at least two sequences, one of them pure
- After a valid declaration the round is won, but the hands are not counted at once: every
  other player still in the round gets 15 seconds to arrange their own cards and press
  **Submit**. The round ends when all of them have submitted or the 15 seconds are over;
  a hand not submitted is counted as it lies. Nobody can draw, discard or drop meanwhile,
  and leaving then is counted like staying (`ARRANGE_TIMEOUT_SECONDS` in `backend/.env`
  changes the time)
- **Drop**: give up the round at the start of your turn

### Scoring
- Face cards (J, Q, K) = 10 points
- Aces = 10 points
- Number cards = face value
- Jokers = 0 points
- The winner scores 0; a losing hand scores its unmelded cards, up to 80
  (everything counts without a pure sequence; only the pure sequence is safe without a second sequence)
- Drop = 20 points before your first turn, 40 after; a wrong declaration = 80
- **Points** games are a single round. **Pool** games continue round after round; a player
  reaching 101 (or 201 in Pool 201) is eliminated and the last player left wins

### Deals Rummy
- A fixed number of deals, 2 or 3, played for chips. Every player starts with 80 chips for each deal
- The winner of a deal takes from each loser as many chips as the loser's points
- After the last deal the player with the most chips wins the game and the pot. Players level
  on chips at the top play one more deal between them (the tie-breaker)

### Close Joker
- Played and scored like a pool game, with a limit of 240 points instead of 101
- The joker is cut face down. A player gets to see it once their own hand holds a pure
  sequence (the "first life") in a group of its own; from then on it is open for that player
  for the rest of the round, and they can use the wild cards as usual
- Each player opens it for themselves: the others are told that it happened, not which card it is.
  The server does not send the joker to a player who has not opened it
- A hand that is dealt a whole suit as one run opens the joker at once, since the cards are
  grouped by suit when dealt
- When the round ends the joker is shown to everyone; the next round starts with a new one, closed again

## API Endpoints

### Authentication
- `POST /api/auth/register/start` `{ username, phone, password }` - Signing up, first step.
  Checks the form (username free and at most 20 characters, password of 6 or more, a mobile
  number that is free and real: an Indian mobile of 10 digits starting 6 to 9, stored without
  `+91`, or `+` and the country code for any other country; numbers like 9999999999 or
  9876543210 are refused) and sends a 6-digit code to the number by SMS. Answers
  `{ codeSent: true, phone, resendSeconds }`, or `{ codeSent: false }` when the server sends no
  codes (no Twilio settings; see below), in which case `/register` needs no code. Another code
  for the same number only after `resendSeconds` (30), else `429` with `waitSeconds`
- `POST /api/auth/register` `{ username, phone, password, code }` - Makes the account with the
  code from the SMS (5 tries, 10 minutes). Accounts have no email address any more. The rules
  are in `backend/src/validation.js`; the app checks the same in `godot/net/account_rules.gd`
- `POST /api/auth/password/start` `{ phone }` - A forgotten password: sends a code to the
  account's number (`404` when no account has it)
- `POST /api/auth/password/reset` `{ phone, code, password }` - Sets the new password, ends every
  other login of the account, and answers like login
- `POST /api/auth/login` - User login with mobile number (typed any way) or username; an older
  account's email address still works
- `POST /api/auth/logout` - Ends this login on the server; its token is refused from then on

Register and login return `{ user, token }`. The token is sent as `Authorization: Bearer <token>`
and when the socket connects. It does not run out: it works until the player logs out, the
account is deleted, or the logins are ended for the account's safety with
`npm run revoke-logins -- <username, mobile number, email or user id>` (run in `backend/`,
or wherever the server's database settings are; open game connections close within a minute).
A token that no longer works is answered `401` with `code: "session_ended"`, and the socket is
refused with `data.code` `"session_ended"`; only then does the app log out. When the server
cannot check a login just then (`503`, or `data.code` `"retry"`), the app keeps it and tries again.

### Games
- `GET /api/games/active` - Get active games
- `POST /api/games/create` - Create new game
- `GET /api/games/:id` - Get game details

### User
- `GET /api/user/profile` - Profile with games played / won
- `PATCH /api/user/profile` - Update the username
- `POST /api/user/delete` `{ password }` - Delete the account and its game results for good
- `PUT /api/user/avatar` - Save a profile photo: the body is the picture itself
  (`Content-Type: image/jpeg` or `image/png`), at most 200 KB and 512 pixels a side; the app
  sends a 256 pixel square JPEG it made. Answers `{ avatar }`, the photo's new version
- `DELETE /api/user/avatar` - Remove the photo; answers `{ avatar: 0 }`
- `GET /api/avatars/:userId?v=<version>` - A player's photo (404 when there is none). The
  version only goes up, so a phone can keep a photo it has under that version
- Wherever a player appears (the `user` of login and register, the profile, `players[]` of
  `gameState`, every entry of `friendsState`) `avatar` is the photo's version, 0 for none. A
  change is pushed at once to the player's table and to everyone whose lists show them

Register, login and delete accept 40 requests per 5 minutes from one address, then answer 429.

### Web pages
- `/privacy`, `/terms` - Privacy policy and terms of use, linked from the app and the store listings
- `/delete-account` - Delete an account without the app (Google Play asks for this link)

### App updates
- `GET /api/app/version?platform=android&version=1.0.8` - Is a newer app out? Answers `latestVersion`,
  `minimumVersion`, `storeUrl`, `updateAvailable` and `updateRequired`; asked by the app at every start,
  no login needed. Set with `set-app-version.bat` (see Publishing)

### WebSocket Events

The socket connects with the login token (`auth: { token }`); the server takes the player's
identity from it. Every client event is answered through its acknowledgement callback with
`{ ok: true, ... }` or `{ ok: false, error }`.

#### Client → Server
- `createGame` `{ gameType, maxPlayers, stake | pointValue, private, username }` - Create new game, returns `roomCode`.
  `gameType` is `points`, `pool`, `pool_201`, `close_joker`, `deals_2` or `deals_3`. `stake` is the
  entry; a Points table can instead have `pointValue` (coins a point). `private` tables are
  joined with the room code only
- `findMatch` `{ gameType, maxPlayers, stake | pointValue, timezone }` - Play Now: search for
  players who want the same table, nearest region first. `timezone` is the phone's offset from
  UTC in minutes (330 in India). The answer is `{ searching, region }`; `matchStatus` events
  follow until `matchFound` and the table's `gameState`. A player waiting in a lobby leaves it;
  one in a game is refused. Disconnecting ends the search
- `cancelMatch` - End the search, answers `{ cancelled }`
- `joinGameByRoomCode` `{ roomCode, username }` - Join (or rejoin) a game
- `joinGame` `{ gameId }` - Join by game id
- `startGame` - Host starts before the table is full
- `drawCard` `{ fromDiscard }` - Draw a card
- `discardCard` `{ cardId }` - Discard a card
- `arrangeHand` `{ groups }` - Save how the hand is grouped (arrays of card ids)
- `declare` `{ cardId, groups }` - Discard the finishing card and declare. If it is valid the
  game stays `playing` with `declaredBy` set and `turnPhase` `arrange` while the others arrange
  their cards; `turnTimeLeft` is then the time they have left
- `submitHand` `{ groups }` - After someone else's declaration: hand in one's own arrangement
  (`players[].submitted` in the state says who has)
- `drop` - Drop out of the round
- `leaveGame` - Leave the lobby or forfeit the game
- `friends` - The friends lists (the same content as `friendsState` below)
- `friendRequest` `{ username }` - Ask a player to be friends; accepts if that player had already asked
- `friendRespond` `{ userId, action }` - Answer a request: `accept`, `decline` or `block`
- `friendRemove` `{ userId }` - End a friendship, or take back a request
- `inviteFriend` `{ userId }` - Call a friend who is online to the table you are waiting at.
  A player you finished a game with in the last 15 minutes can be called too, friend or not
  (the app's "Play again" opens a table with the same rules and calls the others to it)
- `throwItem` `{ to, item }` - Throw one of the items (`Throwables.ITEMS`) at another player at
  the table. Refused for oneself, someone at another table or an unknown item, and after 4
  throws in 8 seconds

#### Server → Client
- `gameState` - The whole table after every change, with only the receiver's own hand.
  `poolLimit` is the points limit (`null` in a points game). In Close Joker `closedJoker` is
  true, and while `jokerHidden` is true `joker` and `wildRank` are `null`;
  `players[].seenJoker` says who has opened it
  `deals` is the number of deals in Deals Rummy (`round` is the deal, `players[].chips` the chips);
  `pointValue` is the coins a point at a Points table (the round result then has `coins` per player)
- `matchStatus` `{ found, needed, inQueue, scope, region, waited, startsIn }` - Where a Play Now
  search stands: players found for the table so far (with the searcher), `scope` `region`,
  `nearby` or `everywhere`, and `startsIn` (ms) once a table with free seats will start anyway
- `matchFound` `{ gameId, roomCode, players }` - The search is over: the player is seated and dealt in
- `matchFailed` `{ message }` - The player could not be seated (e.g. not enough coins any more)
- `playerJoined`, `playerLeft`, `playerDisconnected`, `playerReconnected` - Table notices
- `playerDropped`, `wrongDeclaration` - Round notices
- `gameOver` - Game ended, with every player's result
- `friendsState` `{ friends, incoming, outgoing, recent }` - The player's whole friends lists,
  sent on connecting and after every change. Each friend has a `status`: `online`, `lobby`
  (waiting at a table), `playing` or `offline`. `recent` are players met at a table who are in
  none of the lists yet
- `gameInvite` `{ username, roomCode, poolLimit, closedJoker, deals, maxPlayers, stake, pointValue, again }` - A friend invites
  the player to their table; joining is `joinGameByRoomCode`. `stake` is the entry in coins,
  `again` is true when the two have just played together
- `itemThrown` `{ id, gameId, from, to, item, at }` - Someone at the table threw an item; every
  player there gets it, the thrower included, except those who blocked the thrower in the chat

## Development

### Running Tests
```bash
# Backend tests
cd backend
npm test

# Mobile tests
cd mobile
npm test
```

### Code Quality
- ESLint for code linting
- Prettier for code formatting
- Husky for pre-commit hooks

## Deployment

### Backend Deployment

The game server runs on **Cloudflare**: a Worker that sends every request to one Durable
Object, `GameServer`, which runs the whole game (connections, tables, matchmaking, computer
players, the HTTP API). There is one game server for all players, as before; Cloudflare starts
it near India the first time (`locationHint: "apac"`, the database is in Singapore) and keeps
it there. The database stays on **Neon** (PostgreSQL), reached over TLS.

What it needs:
- A Cloudflare account on the **Workers Paid** plan (5 USD a month, includes 10 million
  requests, 1 million Durable Object requests and 400,000 GB-s, which one always-on game server
  fits in). Outgoing traffic is not charged, so voice chat costs no bandwidth. On the free plan
  every 20 messages a phone sends count as one of its 100,000 requests a day, and voice chat
  sends 25 a second per player talking.
- `backend/.env.neon` with the Neon address (`NEON_DATABASE_URL=...`), or the address at hand.

To deploy, double-click **`deploy-cloudflare.bat`** in this folder. The first run logs in to
Cloudflare in the browser (and asks for a `workers.dev` subdomain if the account has none),
asks who publishes the app and a support email (they appear on the privacy policy), and keeps
them with the database address and a new `JWT_SECRET` in `backend/.env.cloudflare.json` (keep
it private). Every run then runs `migrate.js` against the database (safe to repeat), deploys
with `wrangler deploy`, and checks `/health`. It prints the address, for example
`https://namma-rummy.<subdomain>.workers.dev`; open `/health`, `/privacy`, `/terms` and
`/delete-account` there.

Then put the address into `RELEASE_SERVER_URL` in `godot/autoload/config.gd` and build the
apps (next section). Better: a domain of your own on Cloudflare (the `routes` line in
`backend/wrangler.jsonc`), so the next change of host needs no app update. Moving away from
Render needed one, because every installed app knew only `namma-rummy.onrender.com`.

**SMS codes for sign-up and forgotten passwords.** Until this is done the server makes
accounts without checking the number (its log says "Phone numbers are NOT verified"), and
"Forgot password?" cannot work. Make an account on twilio.com, then in the Twilio console:
*Verify > Services > Create new*, name it "Namma Rummy", code length 6. Copy the **Account
SID** and **Auth Token** (console home page) and the service's **Service SID** (starts with
`VA`), add them to `backend/.env.cloudflare.json` as `TWILIO_ACCOUNT_SID`,
`TWILIO_AUTH_TOKEN` and `TWILIO_VERIFY_SERVICE_SID`, and run `deploy-cloudflare.bat` again.
Twilio charges per code sent (see twilio.com/verify/pricing); a trial account only sends to
numbers you have verified in the console. Under *Verify > Geo permissions*, allow the
countries players are in.

Every deployment restarts the game server: players see "Reconnecting..." for a few seconds,
and games in progress carry on (they are kept in the database). The server's log is in the
Cloudflare dashboard (*Workers & Pages > namma-rummy > Logs*), or live with
`npx wrangler tail` in `backend/`. `npm run revoke-logins` and `npm run chat-reports` run on
this PC: give them the live database with `DATABASE_URL` set in that window.

Run one game server against a database, never two: each one closes, at its start, the games
it did not bring back itself, and gives back their entries. So the old Render service must
stay off once the Cloudflare one plays on the same database.

### Publishing to Google Play and the App Store

The store texts, the graphics and the answers for the store forms are in `store/listing.md`.

**Once, for both stores**

1. Put the public server address into `RELEASE_SERVER_URL` in `godot/autoload/config.gd`.
   Store builds play on that server only and hide the Server field.
2. The package name is `app.nammarummy.com` (in `godot/export_presets.cfg`). It cannot
   be changed after the first upload, so change it now if you want another one.

**Android**

1. Double-click `build-android.bat`. The first run creates your upload key in
   `%USERPROFILE%\namma-rummy-keys` and asks you to choose its password. Keep a copy of the
   key file and the password: Google Play accepts updates only when they are signed with it.
2. It writes two files into `build/`: the `.aab` for Google Play and the same game as an
   `.apk`. Copy the `.apk` to a phone, install it and play a game against the public server.
3. In Google Play Console create the app, fill in "App content" from `store/listing.md`, and
   upload the `.aab` to a testing track first.
4. For every later upload run `build-android.bat bump` (Google Play refuses a version code it
   has already seen). For a new version number shown to players, change `config/version` in
   `godot/project.godot` as well. Raise it for every release: the update box below compares
   these numbers.
5. Once Google Play shows the new version (after review), tell the apps already on phones:
   open a Command Prompt in this folder and run `set-app-version.bat 1.0.9` (with the new
   `config/version`). From their next start, the older apps show **Update available** with
   *Update now* (opens the game's Play Store page) and *Later*: every version from 1.0.8 on,
   the first with this box (for 1.0.7 see below). It never opens over a game in progress,
   only on the login screen or the menu, and comes back each time the app is opened again.
   Do it only after Play shows the update; before that the button opens a page without it.
   It changes one row in the live database: no deployment, and nobody's game is interrupted.
   - `set-app-version.bat 1.0.8 --minimum 1.0.8` also makes every older version **Update
     needed**: no Later, and the box stays until the app is updated. Keep it for a change
     the older apps cannot play with.
   - `set-app-version.bat` alone shows what is announced; `--minimum none` lifts the minimum.
   - The account, coins, friends and the login live on the server, so an updated app starts
     logged in, exactly where the player left off.
   - 1.0.7 was released before the box existed and cannot show it. Instead the server sends
     it a message box ("A new version of Namma Rummy (1.0.8) is out. Open the Play Store...")
     a few seconds after it connects, at most once an hour and never at a table.

`build-android.bat debug` makes a test `.apk` that keeps the Server field, for playing
against the backend on your PC before the public server exists.

`sign-android.bat` signs a bundle that was built without the key, such as
`build/namma-rummy-<version>-<code>-unsigned.aab` made by a helper that could not ask for
your password. It asks for the password and writes the signed `.aab` next to it.

**Ads (Google AdMob)**

The Android app shows a full-screen ad at one moment only: when the player leaves the result
of a whole game that has finished, by Leave Game, Play Again or another table straight from
the result (rummy and Donkey Master alike). The ad comes before the server is asked, so it
covers only the result, never a lobby or a deal. `godot/autoload/ads.gd` decides,
`godot/tests/ads_policy` checks it.

No ad before sitting down, none between the rounds of Pool, Deals or Close Joker, none during
anyone's turn (the owner's rule since 18 November 2026). At most one every 90 seconds, and
only when an ad has already been downloaded, so nobody waits for one.
Players in the EEA, the UK and Switzerland first see Google's consent form, and Settings offers
"Privacy choices for ads" where the law requires it.

Players who want more coins can also watch videos (AdMob "rewarded" ads) in the **Free Coins**
box, which opens from the pill right of the Daily Bonus. Two videos fill a reward of 1,000
coins, which the player then collects; five rewards a day, and the day turns at midnight India
time. A video plays only when the player taps "Watch video". The app reports each video watched
to the server, which counts them, pays the coins and keeps the daily limit
(`backend/src/models/AdReward.js`; the numbers are at its top). A player who fakes the reports
gets no more than one who watches every video. `godot/tests/reward_tour` checks it all.

Test builds (`build-android.bat debug`) show Google's test ads. Store builds show no ads until
you fill in your own AdMob ids:

1. Create an AdMob account, add the app (Android, package `app.nammarummy.com`) and create two
   ad units: one "Interstitial" and one "Rewarded".
2. Put the app's App ID (it contains `~`) into `godot/project.godot`:
   ```
   [admob]

   general/android/app_id="ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX"
   ```
3. Put the ad unit IDs (they contain `/`) into `godot/autoload/config.gd`: the interstitial one
   into `RELEASE_INTERSTITIAL_ID`, the rewarded one into `RELEASE_REWARDED_ID`.
4. In Play Console answer "Contains ads" with Yes and fill in Data safety as `store/listing.md`
   describes.

Never tap your own real ads, and never use your real ad unit in a test build: Google closes
accounts for invalid clicks. The ads come from the Poing Studios AdMob plugin in
`godot/addons/admob/`; its Android and iOS libraries (`android/bin`, `ios/bin`) are not in git,
and the first headless editor run of a fresh clone downloads them.

The build needs JDK 17 and the Android SDK (platform 36, build-tools 36.1.0) in
`%LOCALAPPDATA%\Android`, and the Godot 4.7.2 export templates. Their paths are at the top of
`build-app.ps1`.

**iPhone and iPad**

Apple's build tools run only on a Mac, so the last step needs one (your own, a borrowed one,
or a rented cloud Mac) with Xcode.

1. Join the Apple Developer Program and put your Team ID into the iOS preset:
   `application/app_store_team_id` in `godot/export_presets.cfg`.
2. Double-click `build-ios.bat`. It writes the Xcode project into `build/ios/`.
3. Copy that folder to the Mac, open `namma-rummy.xcodeproj` in Xcode, choose
   Product > Archive, then Distribute App > App Store Connect.
4. In App Store Connect fill in the listing from `store/listing.md`, pick the build and
   submit it for review.

## Contributing

1. Fork the repository
2. Create feature branch
3. Commit changes
4. Push to branch
5. Create Pull Request

## License

This project is licensed under the MIT License.

## Support

For support, email support@rummymultiplayer.com or join our Discord community.
