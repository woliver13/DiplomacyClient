# Diplomacy Client

A browser client for the board game [Diplomacy](https://en.wikipedia.org/wiki/Diplomacy_(game)), written in TypeScript. You enter seasonal orders and adjustments on a board. The client sends them to an adjudicator, shows the results, and moves the game on to the next phase. You can play all seven powers on one screen, or give each player their own browser.

The first adjudicator target is [DiplomacyAdjudicator](https://github.com/woliver13/DiplomacyAdjudicator), a stateless REST service. Other adjudicators can be used if they implement the same small interface.

> **Status: specification stage.** The specs and the verify script are written. The code is not. See [Project status](#project-status).

## Why a client?

The adjudicator is stateless. For each request the caller must send every unit, every supply center and every order, then work out the new game state from the response. Doing that by hand is error-prone. This client does the bookkeeping:

- It holds the game state and treats every change as an explicit, validated step.
- It collects orders for each power and replaces an earlier order for the same unit.
- It sends the right request for the phase: movement, retreat or build.
- It applies the results: units move, units are dislodged, supply centers change hands, units are built or disbanded.
- It works out the next phase, and skips retreat and build phases that nobody needs.
- It draws the board and lets you enter orders by clicking.
- It saves the game in the browser, and can export and import it as a JSON file.

## What it does not do

- It does not adjudicate. It never predicts whether an order will succeed. Illegal orders go to the adjudicator, which marks them `Void`.
- It has no messaging or chat, no accounts, no public lobby and no timers. Online games are shared by secret links.
- It does not hide or block orders that look illegal. You can click any target, and the adjudicator marks bad orders `Void`.
- It supports the standard map only.
- It has no command-line front end yet. The core library runs on Node.js, so one can be added later.

## Two ways to play

Choose when you create the game. The mode cannot be changed later.

| | Hot-seat | Online |
|---|---|---|
| Who plays | One person or one group at one screen, all seven powers | One browser per power, or one browser holding several powers |
| Where the game lives | In your browser (local storage) | On the game server in this project |
| Who talks to the adjudicator | Your browser | The game server only |
| Secret orders | A "Hide other powers' orders" switch for a shared screen | The server never sends one power's orders to another player before the phase resolves |
| Resolving a phase | Press Resolve | When every power is marked ready, or when the game master presses Resolve |
| Needs the game server | No | Yes |

**Why online play needs a server.** The adjudicator is stateless. It resolves whatever units and orders it is given, and it keeps no game, no list of players and no secrets. With one browser per power, something has to hold the shared game, keep each power's orders private, notice when everyone is ready, and call the adjudicator once. That is the game server. It is small and uses only Node's built-in modules. It also serves the web app, so the browser needs no CORS setup to reach it.

**Starting an online game.** The game master creates the game and gets one link per power, shown once. Send each link to a player. A link stores a secret seat token in that browser, so the player is back in their seat after a reload. Anyone holding a link can play that power. There are no accounts, so treat the links like passwords, and use HTTPS if the server is not on your own machine.

## The board

The board is a diagram, not a map. Each of the 76 provinces and seas of the standard map is a labelled rectangle. The **code and the full name are shown inside every boundary** (for example `LON` and `London`). Where the rectangles sit only roughly follows the real layout, and their shape and size mean nothing.

- Land, coast and sea use different fills. Seas also have a dashed boundary, so colour is never the only cue.
- Supply centers have a marker. A center takes the border colour of the power that owns it.
- Units are badges: `A` for army, `F` for fleet, in the colour of their power. A fleet on a split coast (Spain, St Petersburg, Bulgaria) also shows `nc`, `sc` or `ec`.
- Orders you have entered are drawn as arrows: solid for move, dashed for support, wavy for convoy, a ring for hold.
- Switzerland is drawn hatched and cannot be used.
- You can zoom, pan and use the keyboard.

To enter an order: pick a power, click one of its units, pick a verb (hold, move, support, convoy), then click the province or provinces it needs. The order text appears as it forms. A fleet entering a split-coast province asks which coast. Press Resolve when every power is done. The results panel shows each order and its outcome.

## Planned usage

This is the planned interface from the spec. It does not exist yet.

**Hot-seat, in the browser:** start a game, choose England, click the army in `LVP`, choose Move, click `YOR`, confirm, then press Resolve.

**Online:** the game master starts an online game and shares the links. England opens theirs, enters the same move, and marks ready. When every power is ready, the phase resolves and every browser updates.

**From code** (the same core, with no browser):

This is the planned interface from the spec. It does not exist yet.

```ts
import { createGame, submitOrders, resolvePhase, HttpAdjudicator, FileStore } from "diplomacy-client";

const adjudicator = new HttpAdjudicator({ baseUrl: "http://localhost:5000" });
const store = new FileStore("./games");                      // in a browser the app uses LocalStorageStore

let game = createGame({ id: "demo" });                      // Spring 1901, movement

const book = submitOrders(game, "england", [
  { power: "england", unitType: "army", province: "lvp", text: "move yor" },
  { power: "england", unitType: "fleet", province: "edi", text: "support army lvp move yor" },
]);

const result = await resolvePhase(game, book, { adjudicator, store });
game = result.state;                                         // Fall 1901, movement
```

## How a game turn flows

```
createGame -> submitOrders (per power) -> resolvePhase -> new GameState
                                              |
                                              +-> Retreat phase, if a unit was dislodged
                                              +-> Build phase, after Fall, if a power has a build obligation
                                              +-> next Spring
```

The phases follow the standard rules: Spring movement, optional Spring retreat, Fall movement, optional Fall retreat, optional Build.

## Configuration

Set these in the settings dialog (saved in the browser). A build can also set them with the same names prefixed `VITE_`. Node.js hosts read the plain names.

| Setting | Environment variable | Default |
|---------|----------------------|---------|
| Adjudicator URL | `DIPLOMACY_ADJUDICATOR_URL` | `http://localhost:5000` |
| Request timeout (ms) | `DIPLOMACY_ADJUDICATOR_TIMEOUT_MS` | `10000` |
| Retries on network error or HTTP 5xx | `DIPLOMACY_ADJUDICATOR_RETRIES` | `2` |
| Game save folder (Node.js only) | `DIPLOMACY_DATA_DIR` | `./games` |

The client never retries an HTTP 4xx answer, because the adjudicator is telling you the request is wrong.

**Browser access to the adjudicator (hot-seat only).** A page can call the adjudicator only if the adjudicator sends CORS headers that allow the page's origin. During development, `npm run dev` proxies `/adjudicator` to the adjudicator, so no CORS setup is needed. If a request is blocked, the app tells you so. In online mode the browsers never call the adjudicator, so this does not apply.

**Game server settings.**

| Setting | Environment variable | Default |
|---------|----------------------|---------|
| Port | `DIPLOMACY_SERVER_PORT` | `8080` |
| Game files folder | `DIPLOMACY_DATA_DIR` | `./server-data` |
| Adjudicator URL | `DIPLOMACY_ADJUDICATOR_URL` | `http://localhost:5000` |
| Folder of the built web app | `DIPLOMACY_STATIC_DIR` | `./dist` |
| Game server address, in the browser | `DIPLOMACY_SERVER_URL` | the page's own origin |

## Specifications

This project is specification-driven. The specs say what to build, and the scenarios decide when it is done.

| File | Format | Purpose |
|------|--------|---------|
| [`specs/spec.md`](specs/spec.md) | [NLSpec](https://github.com/sddiv/NLSpec-Specification) | What the client is: architecture, data model, functions, errors, configuration |
| [`specs/scenarios.md`](specs/scenarios.md) | NLSpec scenarios | Holdout acceptance scenarios. An implementation must pass all of them and must not edit them |
| [`specs/opspec.md`](specs/opspec.md) | [OpSpec](https://github.com/sddiv/OpSpec-Specification) | How the client is built, checked and released: stages, gates, approvals, rollback |
| [`verify.sh`](verify.sh) | Shell script | Checks the specs and, once code exists, the code |

Rules for working on the specs:

- Scenarios are append-only. Add a scenario for every bug you fix. Do not edit or remove an existing one without approval.
- If a failure shows a gap or an ambiguity in the spec, change the spec first. Do not change the code to match a guess.
- Words follow the adjudicator's glossary: Power, Province, Supply Center, Unit, Order, Void, Failure, Bounced, Cut, Dislodged, NoOrder. In particular, `Void` means illegal before adjudication and `Failure` means a legal order that lost.

## Checking your work

```
./verify.sh --specs   # spec files only
./verify.sh --fast    # specs, typecheck, lint, unit tests
./verify.sh --full    # everything, including the build, the browser end-to-end run, and .verify/report.json
```

`verify.sh` prints `PASS`, `FAIL` or `SKIP` for each check. A `SKIP` is not a pass. Until `package.json` exists, the code checks print `SKIP` with a reason, and the last line counts them. It needs only Bash, and runs in Git Bash on Windows.

The opt-in live scenarios run against a real adjudicator when `DIPLOMACY_ADJUDICATOR_URL` is set. The end-to-end scenarios need Chromium (`npx playwright install chromium`).

## Project status

| Area | State |
|------|-------|
| Specs (`spec.md`, `scenarios.md`, `opspec.md`) | Draft v0.1.0 |
| `verify.sh` | Spec checks work. Code checks wait for `package.json` |
| Source code, tests, game server, package | Not started |

Open points in the spec to confirm before building:

- Online games use secret links with no accounts. That is enough for friends on a trusted network. It is not enough for the open internet: there is no rate limit, no expiry and no lobby.
- The game server is part of this project (`server/`), uses no web framework, and stores games as JSON files.
- The UI is plain TypeScript and SVG with no UI framework, built with Vite. Say so if you want React or similar.
- The board layout (76 rectangles) still has to be drawn by hand. The spec sets the rules for it and tests that every label fits.
- Phones are out of scope for version 0.1.0.
- The DiplomacyAdjudicator README and its controller disagree on field names and base path (`/api/v1/adjudicate/...` against `/adjudicate/...`, `order` against `orderText`). The spec follows the controller source. Check it against the running service.
- Node.js 20 or later and ESM are assumed.

## Requirements

- A running game server, for online play only
- A current browser (Chrome, Edge, Firefox or Safari) at 1024 px wide or more
- Node.js 20 or later, to build and test (when the code exists)
- A running adjudicator that implements the interface in `specs/spec.md`, section `API`

## License

Not yet chosen.
