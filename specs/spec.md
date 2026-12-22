# DiplomacyClient — Natural Language Specification

> Version: 0.1.0
> Author: woliver13
> Date: 2026-12-21
> Type: SYSTEM
> Language Target: TypeScript (`strict` mode, ESM). Browser front end; the core library also runs on Node.js >= 20
> Status: Draft

```
SECTIONS:
  Abstract, Problem, Architecture, DataModel, Functions, API, Hub, Server, UI, Errors, Config,
  Scenarios, TestGeneration, Dependencies, FileStructure, BuildAndRun, Boundaries
```

Format notes. This document follows the NLSpec template (sddiv/NLSpec-Specification). Section names are stable. Cross-references use a SEC tag: the word SEC, a colon, and a section name with an optional number, in square brackets. The key words MUST, MUST NOT and SHOULD are normative. Scenarios live in `specs/scenarios.md`. Operational delivery rules live in `specs/opspec.md`.

---

## Abstract

DiplomacyClient is a browser application, built on a framework-free TypeScript core library, that plays the *caller* role for a stateless Diplomacy adjudication service such as DiplomacyAdjudicator. It shows the game on a minimal schematic board, lets the user enter seasonal orders by clicking, submits them to an adjudicator, shows the results, and advances the game to the next phase. The board draws every province and sea as a labelled boundary, with its name and code inside. The board is a diagram. It does NOT show real geography. The client does NOT adjudicate orders, does NOT handle player-to-player negotiation, and does NOT provide accounts, a public lobby or matchmaking. A game can be played in two ways, chosen when the game is created. In **hot-seat** mode one browser holds all seven powers and nothing leaves the browser except calls to the adjudicator. In **online** mode each power is played from its own browser (or several powers from one browser), and a small game server that is part of this project keeps the shared state, keeps each power's orders secret until the phase is resolved, and resolves the phase. Both modes use the same board and the same core code.

---

## Problem

### Problem.1 Current State

DiplomacyAdjudicator resolves one phase per call and keeps no state. The caller must send the complete set of units, supply centers and orders for every request, and must work out the next game state from the response.

### Problem.2 Deficiency

There is no client that does this bookkeeping. A caller has to build requests by hand, interpret outcomes such as `Bounced`, `Cut`, `Void` and `Dislodged`, compute retreat and build obligations, and track the game year, season and phase. Mistakes here corrupt the game state silently.

### Problem.3 Target State

A user can open the page, start a game, click orders onto a board, and see the new board state and the next required phase. Either one person enters the orders for every power on one screen (hot-seat), or each player opens a link, plays one power from their own browser, and sees only their own orders until the phase resolves. A developer can also call the same steps from code, with no browser. The client works with any adjudicator that implements the `AdjudicatorPort` contract [SEC:API.1], so other adjudicators can replace DiplomacyAdjudicator.

### Problem.4 Key Insight

The adjudicator is stateless and the client is the system of record. Therefore the client MUST treat every state change as an explicit, validated transition, and MUST never mutate state in place.

---

## Architecture

```
  Browser UI (src/ui) ---- BoardView, OrderPanel, PhaseBar, ResultsPanel, SeatBar, SettingsDialog
     |   reads BoardLayout (src/board)
     v
  GameHub (src/hub/port.ts)                       <- what the UI talks to
     |
     +--> LocalHub  (hot-seat, in the browser) --> GameService + LocalStorageStore
     |
     +--> RemoteHub (online) ---HTTP + SSE---> Game server (server/)
                                                    |
                                                    +--> GameService + FileStore
                                                    +--> AdjudicatorPort

  GameService (src/game) ---- GameStore (src/store)  -> LocalStorageStore (browser)
     |         |                                       -> FileStore (Node: server and tests)
     |         +--> OrderBook (src/orders)  -> OrderValidator
     |
     v
  AdjudicatorPort (src/adjudicator/port)
     |
     +--> HttpAdjudicator (src/adjudicator/http)  -> DiplomacyAdjudicator REST API
     +--> FakeAdjudicator (test/support)           -> scripted results for tests
```

In online mode the browser never calls the adjudicator. Only the game server does, so the adjudicator needs no CORS setup for online play. In hot-seat mode the browser calls it directly.

Everything in `src/` except `src/ui`, `LocalStorageStore` and `src/hub/remote-hub.ts` MUST run in both a browser and Node.js. It MUST NOT import Node-only modules (`fs`, `path`) or touch `window` or `document`. The `server/` folder is Node.js only and reuses the core.

### Architecture.1 Component Inventory

**GameService**
- Responsibility: owns the game life cycle and the phase state machine.
- Owns: the current `GameState`.
- Calls: `OrderBook`, `AdjudicatorPort`, `GameStore`.
- Called by: the browser UI and any host application.
- Concurrency: one phase resolution at a time per game. A second call while one is in flight MUST throw `PhaseBusyError`.
- Lifecycle: created per game, holds no open resources.

**OrderBook**
- Responsibility: collects orders per power for the current phase, replaces earlier orders for the same unit, and reports which units have no order.
- Owns: the pending orders for one phase.
- Calls: `OrderValidator`.
- Called by: `GameService`.

**OrderValidator**
- Responsibility: checks that an order is well formed and refers to a unit and provinces that exist. It does NOT judge legality under the rules (adjacency, support, convoy). The adjudicator reports those as `Void`.
- Calls: nothing.

**AdjudicatorPort**
- Responsibility: the one interface to any adjudicator. Defined in [SEC:API.1].

**HttpAdjudicator**
- Responsibility: maps `AdjudicatorPort` calls to HTTP requests and maps responses back to domain types.
- Calls: `fetch`.
- Concurrency: stateless. Safe to share.

**GameStore**
- Responsibility: saves and loads `GameState` as JSON.
- Adapters: `LocalStorageStore` (browser, the default), `FileStore` (Node, optional, used by tests and scripts).

**BoardLayout**
- Responsibility: static data that says where each province is drawn: its code, name, kind, rectangle on the board grid and supply center flag. See [SEC:DataModel.4].
- Owns: no state. It is bundled with the app.

**GameHub**
- Responsibility: the one interface the UI uses to read and change a game, in either mode. See [SEC:Hub].
- Adapters: `LocalHub` (hot-seat) and `RemoteHub` (online).

**Game server**
- Responsibility: stores online games, checks seat tokens, keeps orders secret, decides when a phase can be resolved, resolves it through `GameService`, and pushes changes to the browsers. See [SEC:Server].
- Calls: `GameService`, `AdjudicatorPort`, `FileStore`.
- Concurrency: one resolution at a time per game. Requests for different games run in parallel.

**Browser UI**
- Responsibility: draws the board, turns clicks into `Order` records, shows phase, results and errors, and calls `GameHub`. The UI holds no game rules. See [SEC:UI].
- Calls: `GameHub`, `BoardLayout`.

### Architecture.2 Data Flow

1. The user starts a game and chooses hot-seat or online. The hub calls `createGame` and returns a `GameState` in Spring 1901 Movement. In online mode the server also returns one seat link per power and one game-master link.
2. The user (or each player) picks a power, clicks units and provinces, and the UI calls `submitOrders` through the hub. In online mode the server stores each power's orders and shows the other browsers only that the power has orders in.
3. Resolution starts. In hot-seat mode the user presses Resolve. In online mode it starts when every power is marked ready, or when the game master presses Resolve. The hub calls `resolvePhase`.
4. `GameService` builds an `AdjudicationRequest` from the state and the orders, then calls the adjudicator.
5. `GameService` applies the result with `applyResult` [SEC:Functions.5] and returns a new `GameState`.
6. If the next phase is Retreat or Build, `GameService` computes the obligations for each power. If no power has an obligation, it skips the phase [SEC:Functions.6].
7. `GameStore` saves the new state before `resolvePhase` returns.
8. The UI redraws the board from the new state and shows the order results. In online mode the server first pushes the new state to every connected browser.

### Architecture.3 Patterns and Assets

```
USES PATTERN: Ports and Adapters
  applied_to   : AdjudicatorPort, GameStore
  customization: "Core code imports only the port interfaces. Adapters are chosen at the composition root."

USES PATTERN: Immutable State Transitions
  applied_to   : GameService, applyResult
  customization: "Every transition returns a new GameState. Inputs are never mutated."

USES PATTERN: Hub and Adapters
  applied_to   : GameHub, LocalHub, RemoteHub
  customization: "The UI never knows which mode it is in. It sees the same GameView and the same calls. Differences (which powers the viewer controls, who may resolve) are data in the view, not branches in the UI."

USES PATTERN: Unidirectional Data Flow
  applied_to   : Browser UI
  customization: "The UI renders from one UiState value (GameState plus selection and draft). User events call functions that return a new UiState. Views never edit state in place."
```

---

## DataModel

Terms follow the adjudicator's UBIQUITOUS_LANGUAGE.md: Power, Province, Supply Center, Home Center, Unit, Order, Void, Failure, Bounced, Cut, Dislodged, NoOrder.

### DataModel.1 Core Records

```
RECORD Unit
  power    : Power
  type     : UnitType
  province : ProvinceCode
  CONSTRAINT: province MUST match the pattern ^[a-z]{3}(_(nc|sc|ec))?$
  USED BY: GameState, AdjudicationRequest, DislodgedUnit

RECORD Order
  power    : Power
  unitType : UnitType
  province : ProvinceCode          -- province the ordered unit occupies
  text     : string                -- e.g. "move yor", "support army lon move yor"
  CONSTRAINT: text MUST NOT be empty after trimming
  USED BY: OrderBook, AdjudicationRequest

RECORD OrderResult
  province : ProvinceCode
  outcome  : Outcome
  reason   : string | null
  USED BY: PhaseResult

RECORD DislodgedUnit
  unit           : Unit
  attackedFrom   : ProvinceCode
  retreatOptions : ProvinceCode[]
  USED BY: GameState, PhaseResult

RECORD GamePhase
  year   : integer
  season : Season
  type   : PhaseType
  CONSTRAINT: year >= 1901
  CONSTRAINT: type = Build only when season = Fall
  USED BY: GameState

RECORD GameState
  id             : string
  ruleset        : RulesetId
  phase          : GamePhase
  units          : Unit[]
  supplyCenters  : Map<Power, ProvinceCode[]>
  dislodged      : DislodgedUnit[]        -- non-empty only in a Retreat phase
  history        : PhaseRecord[]
  INVARIANT: no two units share a province
  INVARIANT: every supply center is owned by at most one power
  INVARIANT: dislodged is empty unless phase.type = Retreat
  USED BY: GameService, GameStore

RECORD PhaseRecord
  phase   : GamePhase
  orders  : Order[]
  results : OrderResult[]
  USED BY: GameState.history

RECORD BuildObligation
  power : Power
  delta : integer          -- supply centers minus units. Positive = may build, negative = must disband
  USED BY: GameService
```

### DataModel.2 Enumerations

```
ENUM Power      : austria | england | france | germany | italy | russia | turkey
ENUM UnitType   : army | fleet
ENUM Season     : spring | fall
ENUM PhaseType  : movement | retreat | build
ENUM Outcome    : Success | Failure | Bounced | Cut | Void | Dislodged | NoOrder
ENUM RulesetId  : standard_2000 | standard_1971
ENUM Role       : seat | master            -- online token kinds
ENUM ProvinceKind : land | coast | sea | impassable   -- impassable is Switzerland only
ENUM Coast      : nc | sc | ec
```

### DataModel.3 Type Aliases

```
ALIAS ProvinceCode = string   -- lowercase three-letter code, with a coast suffix where needed, e.g. "spa_nc"
```

### DataModel.4 Board Layout

```
RECORD ProvinceShape
  code          : ProvinceCode            -- base code, no coast suffix, e.g. "spa"
  name          : string                  -- e.g. "Spain"
  kind          : ProvinceKind
  supplyCenter  : boolean
  homeOf        : Power | null
  coasts        : Coast[]                 -- empty, or ["nc","sc"] / ["ec","sc"] for split-coast provinces
  rect          : { x: integer, y: integer, w: integer, h: integer }   -- board grid units
  CONSTRAINT: code MUST match ^[a-z]{3}$
  CONSTRAINT: w >= 2 AND h >= 2
  CONSTRAINT: rect MUST NOT overlap the rect of any other province
  USED BY: BoardLayout

RECORD BoardLayout
  gridWidth  : integer
  gridHeight : integer
  provinces  : ProvinceShape[]
  INVARIANT: provinces holds exactly the 76 provinces of the standard map (75 playable and Switzerland), each once
  INVARIANT: every rect lies inside the grid
  INVARIANT: every province label fits inside its rect [SEC:UI.2]
  USED BY: Browser UI
```

The layout is schematic. A rectangle need not touch the rectangles of the provinces it borders on the real map. Rough relative position (north at the top, Russia at the right, the Atlantic at the left) SHOULD be kept so that players can find provinces quickly. Exact shape and size carry no meaning.

### DataModel.6 Hub Records

```
ENUM GameMode : hotseat | online

ALIAS PhaseId = string        -- "{year}-{season}-{type}", e.g. "1901-spring-movement"

RECORD GameView                 -- what one browser is allowed to see
  state          : GameState
  phaseId        : PhaseId
  mode           : GameMode
  controls       : Power[]      -- powers this viewer may give orders for. Hot-seat: all seven.
  isGameMaster   : boolean      -- may resolve at any time. Hot-seat: true.
  ready          : Power[]      -- powers marked ready in this phase
  hasOrders      : Power[]      -- powers with at least one order in this phase (the orders themselves are not included)
  myOrders       : Order[]      -- orders of the powers in `controls`, this phase
  lastResult     : PhaseResult | null
  revision       : integer      -- increases on every change, so browsers can ignore old pushes
  INVARIANT: myOrders holds only orders whose power is in controls
  INVARIANT: in online mode, no field of GameView reveals another power's orders for the current phase
  USED BY: GameHub, UiState

RECORD PhaseResult
  phase      : GamePhase
  orders     : Order[]          -- all orders of the phase, now public
  results    : OrderResult[]
  USED BY: GameView, PhaseRecord

RECORD Seat
  power      : Power
  token      : string           -- secret. Shown once to the game master, kept by the player's browser
  USED BY: RemoteHub

RECORD ServerGame             -- stored by the game server
  state          : GameState
  orders         : Map<Power, Order[]>     -- this phase only. Cleared when the phase resolves
  ready          : Power[]
  seatTokenHash  : Map<Power, string>      -- SHA-256 of each seat token. Raw tokens are never stored
  masterTokenHash: string
  autoResolve    : boolean                 -- resolve when every power is ready. Default true
  revision       : integer
  INVARIANT: orders only holds powers that have a seat
  INVARIANT: ready is cleared whenever the phase changes
  USED BY: Server
```

### DataModel.5 UI State

```
RECORD UiState
  view        : GameView
  activePower : Power | null
  selection   : Selection | null        -- the unit or province the user has clicked
  draft       : OrderDraft | null       -- an order being built, step by step
  pending     : OrderBook               -- the viewer's own orders for this phase
  lastResult  : PhaseResult | null
  error       : DiplomacyClientError | null
  busy        : boolean                 -- true while resolvePhase is running

RECORD OrderDraft
  power      : Power
  unit       : Unit
  verb       : hold | move | support | convoy | retreat | disband | build | waive
  targets    : ProvinceCode[]           -- provinces clicked so far, in order
  coast      : Coast | null             -- chosen when a fleet enters a split-coast province

ALIAS Selection = { kind: "unit", province: ProvinceCode } | { kind: "province", province: ProvinceCode }
```

---

## Functions

### Functions.1 createGame

The standard starting position is stored in `src/game/opening.ts` as data, not as code.

```
FUNCTION createGame(options: { id?: string, ruleset?: RulesetId }) -> GameState
  USES: GameState, GamePhase
  THROWS: UnknownRulesetError
  BEHAVIOR:
    1. Default ruleset to standard_2000.
    2. Return the standard 1901 opening position: 22 units and 22 supply centers, phase = Spring 1901 movement.
  POSTCONDITIONS:
    - Every power has its home supply centers and starting units.
    - history is empty.
```

### Functions.2 submitOrders

```
FUNCTION submitOrders(state: GameState, power: Power, orders: Order[]) -> OrderBook
  USES: Order, GameState
  THROWS: InvalidOrderError, WrongPhaseError, UnitNotFoundError
  PRECONDITIONS: state.phase.type is movement, retreat or build
  BEHAVIOR:
    1. For each order, check it with OrderValidator [SEC:Functions.3].
    2. Check that order.power equals power.
    3. For movement and retreat orders, check that a unit of that power occupies order.province. For a retreat order, the unit MUST be in state.dislodged.
    4. If an earlier order exists for the same unit, replace it.
    5. Return the updated OrderBook.
  ERRORS: no order is stored if any order in the call is invalid. The call is all or nothing.
```

### Functions.3 validateOrder

```
FUNCTION validateOrder(order: Order) -> ValidationIssue[]
  BEHAVIOR:
    1. Return an issue if the province is not a known code.
    2. Return an issue if the text is empty, or does not start with one of: hold, move, support, convoy, retreat, disband, build, waive.
    3. Return an empty list when the order is well formed.
  NOTES: This function MUST NOT check rule legality. Illegal but well-formed orders go to the adjudicator, which returns Void.
```

### Functions.4 resolvePhase

```
FUNCTION resolvePhase(state: GameState, book: OrderBook) -> PhaseResult
  USES: GameState, OrderBook, PhaseResult
  THROWS: AdjudicatorUnavailableError, AdjudicatorRejectedError, PhaseBusyError
  BEHAVIOR:
    1. Fail with PhaseBusyError if a resolution is in flight.
    2. Build the request for the phase type: movement, retreat or build.
    3. Call the adjudicator through AdjudicatorPort.
    4. Check that every submitted order has a result. If any result is missing, throw AdjudicatorRejectedError. Orders MUST NOT be dropped silently.
    5. Call applyResult [SEC:Functions.5].
    6. Save the new state with GameStore, then return.
  ERRORS: on any error the stored state and the in-memory state stay unchanged.
```

### Functions.5 applyResult

```
FUNCTION applyResult(state: GameState, book: OrderBook, result: AdjudicatorResult) -> GameState
  BEHAVIOR:
    1. Movement: move each unit with a Success move order to its destination. Record dislodged units from the result. Update supply center ownership only after a Fall movement phase, once any retreat phase is finished.
    2. Retreat: move each unit with a Success retreat order. Remove each unit with a disband order or a failed retreat.
    3. Build: add each built unit, remove each disbanded unit.
    4. Append a PhaseRecord to history.
    5. Set the next phase [SEC:Functions.6].
  POSTCONDITIONS: all invariants of GameState hold.
```

### Functions.6 nextPhase

```
FUNCTION nextPhase(state: GameState, hasDislodged: boolean) -> GamePhase
  BEHAVIOR:
    Spring movement  -> spring retreat if hasDislodged, else fall movement
    Spring retreat   -> fall movement
    Fall movement    -> fall retreat if hasDislodged, else build if any power has a build obligation, else spring movement of the next year
    Fall retreat     -> build if any power has a build obligation, else spring movement of the next year
    Build            -> spring movement of the next year
```

### Functions.7 buildObligations

```
FUNCTION buildObligations(state: GameState) -> BuildObligation[]
  BEHAVIOR: for each power, delta = supply center count - unit count. Omit powers where delta = 0.
```

### Functions.8 detectWinner

```
FUNCTION detectWinner(state: GameState) -> Power | null
  BEHAVIOR: return the power that controls 18 or more supply centers, or null.
```

### Functions.9 saveGame and loadGame

```
FUNCTION saveGame(store: GameStore, state: GameState) -> void
FUNCTION loadGame(store: GameStore, id: string) -> GameState
  THROWS: GameNotFoundError, CorruptGameFileError
  NOTES: saveGame writes to a temporary file, then renames it, so a crash never leaves a half-written file.
```

### Functions.10 buildOrderText

```
FUNCTION buildOrderText(draft: OrderDraft) -> Order | null
  BEHAVIOR:
    Return null while the draft is incomplete. Otherwise return the Order whose text uses the adjudicator's order grammar:
    hold                       -> "hold"
    move to X                  -> "move X"                      (X carries a coast suffix when draft.coast is set, e.g. "spa_sc")
    support the unit in A to hold          -> "support {type} A"
    support the unit in A to move to B     -> "support {type} A move B"
    convoy the army in A to B  -> "convoy army A move B"
    retreat to X               -> "retreat X"
    disband                    -> "disband"
    build {type} at X          -> "build {type} X"           (Order.unitType = {type}, Order.province = X)
    waive                      -> "waive"
  NOTES:
    - {type} is the lowercase unit type of the unit named in the order, as in the adjudicator example "support army lon move yor".
    - The grammar above matches the adjudicator's `OrderParser` (hold, move, support, convoy, retreat, disband, build, waive). That parser turns any text it cannot read into a hold, without an error. So this function MUST produce only text in the grammar, and MUST return null instead of text it is unsure of. Scenario 36 pins the grammar.
    - For a build order the adjudicator ignores the text after "build" and builds the unit given in the order's unitType and province fields. The client MUST set both fields correctly.
```

### Functions.11 draftStep

```
FUNCTION draftStep(draft: OrderDraft | null, click: Selection, state: GameState) -> OrderDraft | null
  BEHAVIOR:
    1. With no draft and a click on a unit of the active power, start a draft for that unit with verb = hold.
    2. With a draft, a click on a province adds it to targets, in the order the verb needs: move needs 1, support needs 1 or 2, convoy needs 2, retreat needs 1.
    3. A click on a province outside the number the verb needs replaces the last target.
    4. Return the new draft. Never mutate the input.
  NOTES: This function MUST NOT check adjacency, supply, or convoy routes. Those are adjudication.
```

### Functions.12 powerSummary

```
FUNCTION powerSummary(state: GameState) -> PowerSummary[]
  BEHAVIOR: for each power, return supply center count, unit count, build obligation delta, and whether orders were entered for every unit in the current phase.
  USED BY: the phase bar and the power selector.
```

### Functions.13 isReady and autoReady

```
FUNCTION actionablePowers(state: GameState) -> Power[]
  BEHAVIOR:
    Movement: every power that has at least one unit.
    Retreat:  every power that has at least one dislodged unit.
    Build:    every power whose build obligation delta is not 0.
FUNCTION canResolve(game: ServerGame) -> boolean
  BEHAVIOR: true when every power in actionablePowers(state) is in game.ready. Powers that are not actionable need no mark.
```

### Functions.14 phaseId

```
FUNCTION phaseId(phase: GamePhase) -> PhaseId
  BEHAVIOR: lowercase "{year}-{season}-{type}". Two phases have the same id only if they are the same phase.
```

### Functions.15 redactFor

```
FUNCTION redactFor(game: ServerGame, controls: Power[], isMaster: boolean) -> GameView
  BEHAVIOR:
    1. Copy state, ready, revision and lastResult into the view.
    2. hasOrders lists the powers with at least one stored order.
    3. myOrders holds the stored orders of the powers in controls only.
    4. The game master's token does NOT grant orders. isMaster only sets isGameMaster.
  NOTES: This is the only function that builds a view for a browser. Tests MUST check it against every power pair.
```

---

## API

### API.1 AdjudicatorPort

```
INTERFACE AdjudicatorPort
  adjudicateMovement(req: MovementRequest) -> Promise<MovementResult>
  adjudicateRetreat(req: RetreatRequest)   -> Promise<RetreatResult>
  adjudicateBuild(req: BuildRequest)       -> Promise<BuildResult>
```

All three calls reject with `AdjudicatorUnavailableError` or `AdjudicatorRejectedError`. They never return a partial result.

### API.2 DiplomacyAdjudicator wire contract

`HttpAdjudicator` targets the DiplomacyAdjudicator REST service. These facts come from its source (`AdjudicationController.cs`) and MUST be re-checked against the running service, because its README uses different field names.

```
ENDPOINT POST {baseUrl}/adjudicate/movement
  REQUEST Body:
    { ruleset?: string,
      units:  [{ power, type, province }],
      orders: [{ power, unitType, province, orderText }],
      supplyCenters: { [power]: string[] } }
  RESPONSE 200:
    { orderResults: [{ province, outcome, reason }],
      dislodgedUnits: [{ unit: { power, type, province }, attackedFrom, retreatOptions }],
      nextPhase: string }
  RESPONSE 400: { error: string, supportedRulesets?: string[] }

ENDPOINT POST {baseUrl}/adjudicate/retreat
  REQUEST Body:
    { ruleset?, dislodgedUnits: [{ unit, attackedFrom, retreatOptions }], retreatOrders: [OrderRequest] }
  RESPONSE 200: { orderResults, survivedUnits: [UnitResponse] }

ENDPOINT POST {baseUrl}/adjudicate/build
  REQUEST Body:
    { ruleset?, units, supplyCenters, buildOrders: [OrderRequest] }
  RESPONSE 200: { orderResults, resultingUnits: [UnitResponse] }
```

Outcome strings are the `Outcome` enum names in [SEC:DataModel.2]. `HttpAdjudicator` MUST map an unknown outcome string to `AdjudicatorRejectedError`.

### API.3 Command line

A command-line front end is deferred. Version 0.1.0 does not include it. The core library runs on Node.js so that one can be added without changing the core.

---

## Hub

### Hub.1 GameHub

```
INTERFACE GameHub
  view()                                          -> Promise<GameView>
  submitOrders(power: Power, orders: Order[], phase: PhaseId) -> Promise<GameView>
  clearOrders(power: Power, phase: PhaseId)       -> Promise<GameView>
  setReady(power: Power, ready: boolean, phase: PhaseId) -> Promise<GameView>
  resolve(phase: PhaseId)                         -> Promise<GameView>
  subscribe(listener: (view: GameView) => void)   -> Unsubscribe
```

Every call that changes a phase carries the `PhaseId` the browser last saw. If the game has moved on, the call fails with `WrongPhaseError` and changes nothing. `submitOrders` replaces the earlier orders of that power for the phase, and clears the power's ready mark.

### Hub.2 LocalHub (hot-seat)

- Wraps `GameService` and a `GameStore`. `controls` is all seven powers. `isGameMaster` is true.
- `ready` is not used. The Resolve button is always available.
- `view()` returns every order, because one person sees every screen. The UI has a "Hide other powers' orders" switch, on by default, that only changes what the board draws, so players sharing a screen can look away.
- `subscribe` fires after the hub's own calls and when another tab changes the stored game.

### Hub.3 RemoteHub (online)

- Talks to the game server [SEC:Server.1]. Holds the seats the browser owns, as a map of power to token, in local storage under `{storageKeyPrefix}{gameId}:seats`.
- `controls` is the powers whose tokens this browser holds. One browser can hold several seats (one person playing more than one power).
- `subscribe` opens a Server-Sent Events stream. On a dropped stream it reconnects with a growing delay (1 s, 2 s, 4 s, up to 30 s) and then fetches the current view, because pushes may have been missed.
- A view with a lower `revision` than the one already shown is ignored.

### Hub.4 Choosing a mode

- The New Game dialog asks for the mode. Hot-seat is the default.
- A game's mode never changes. To change it the user starts a new game.
- Opening a link of the form `#/join/{gameId}?seat={token}` stores the seat and opens the game in online mode. The token is removed from the address bar after it is stored.

---

## Server

The game server is a small Node.js program in `server/`. It serves the built web app and a JSON API from one origin, so the browser needs no CORS setup to reach it. It uses only Node's built-in `http` module.

### Server.1 HTTP API

```
ENDPOINT POST /api/games
  REQUEST Body: { ruleset?: string, autoResolve?: boolean }
  RESPONSE 201: { gameId, masterToken, seats: [{ power, token }] }
  NOTES: the only time raw tokens are returned. The server stores their hashes.

ENDPOINT GET /api/games/{id}
  HEADERS: Authorization: Bearer {token}  (a seat token or the master token)
  RESPONSE 200: GameView redacted for that token  (see redactFor)
  RESPONSE 401: no token or unknown token
  RESPONSE 404: unknown game

ENDPOINT PUT /api/games/{id}/orders/{power}
  HEADERS: Authorization: Bearer {seat token for that power}
  REQUEST Body: { phase: PhaseId, orders: Order[] }
  RESPONSE 200: GameView
  RESPONSE 403: the token is for another power, or is the master token
  RESPONSE 409: phase is not the current phase
  RESPONSE 422: an order is not well formed

ENDPOINT DELETE /api/games/{id}/orders/{power}?phase={PhaseId}
  Clears the power's orders for the phase. Same errors as PUT.

ENDPOINT PUT /api/games/{id}/ready/{power}
  REQUEST Body: { phase: PhaseId, ready: boolean }
  Same authorization and errors as PUT orders. When autoResolve is true and canResolve becomes true, the server resolves the phase before it answers.

ENDPOINT POST /api/games/{id}/resolve
  HEADERS: Authorization: Bearer {master token}
  REQUEST Body: { phase: PhaseId }
  RESPONSE 200: GameView
  RESPONSE 403: not the master token
  RESPONSE 409: wrong phase, or a resolution is already running
  RESPONSE 502: the adjudicator could not be reached or refused the request. The game is unchanged.

ENDPOINT GET /api/games/{id}/events
  HEADERS: Authorization: Bearer {token}
  Server-Sent Events. Each event is a GameView redacted for that token. A comment line is sent every 25 seconds to keep the connection open.
```

### Server.2 Rules

- Orders are secret. Until a phase resolves, no response or event to any token carries another power's orders. After it resolves, all orders of the phase are public in `lastResult` and the history.
- Tokens are random, at least 128 bits, and are compared by hash in constant time. Tokens are bearer secrets: the server SHOULD be served over HTTPS and MUST NOT write raw tokens to logs.
- The master token can resolve at any time and can see the same redacted view as a seat with no powers. It cannot read or write any power's orders. A person who wants to play and master a game holds the master token and seat tokens together.
- When a power has no action in the phase (`actionablePowers`), its orders are not needed and it is not waited for.
- The server saves a game to disk before it answers any request that changed it, and loads all games when it starts.
- A failed resolution leaves the stored game exactly as it was before.
- Out of scope in version 0.1.0: accounts, passwords, expiry of old games, deadlines, spectator links, chat, rate limiting. Do not expose the server to the open internet without adding them.

### Server.3 Configuration

```
CONFIG server:
  port:           { type: integer, default: 8080, env: DIPLOMACY_SERVER_PORT }
  dataDir:        { type: string, default: "./server-data", env: DIPLOMACY_DATA_DIR }
  adjudicatorUrl: { type: string, default: "http://localhost:5000", env: DIPLOMACY_ADJUDICATOR_URL }
  staticDir:      { type: string, default: "./dist", env: DIPLOMACY_STATIC_DIR }
```

---

## UI

The UI is plain TypeScript that writes SVG and HTML. It uses no UI framework. State lives in one `UiState` value [SEC:DataModel.5]. Each view is a function from `UiState` to DOM. The UI MUST work in current Chrome, Edge, Firefox and Safari, at widths from 1024 px up. Phones are out of scope for version 0.1.0.

### UI.1 Board

The board is one SVG with a viewBox of `gridWidth * 24` by `gridHeight * 24`. Each province is a `<g>` holding a rectangle and its label. The user can zoom with the wheel and pan by dragging. A "Fit" button restores the view.

- Land provinces, coastal provinces and seas MUST use three clearly different fills. Colour MUST NOT be the only cue: seas also use a dashed boundary.
- Switzerland is drawn with a hatched fill and cannot be selected or targeted. Its label is still shown.
- A supply center province shows a filled circle marker.
- A supply center owned by a power takes the border colour of that power. A home center that is currently unowned by its home power keeps its home power's colour, dashed.
- A unit is drawn as a rounded badge with `A` or `F` and a fill in the colour of its power. A fleet on a split coast adds the coast code (`nc`, `sc`, `ec`).
- A dislodged unit is drawn with a red outline and is shown only in Retreat phases.
- Orders already entered are drawn as arrows: move as a solid arrow, support as a dashed arrow to the supported order, convoy as a wavy arrow. Hold is a ring on the unit.
- The board MUST have an accessible name, and every province group MUST have an `aria-label` of the form `{name} ({CODE})`.

### UI.2 Province labels

Every province boundary MUST contain its name and code. The label has two lines: the code in capitals and bold, then the full name. A long name wraps at spaces onto more lines. The label is centred in the boundary and sits clear of the unit badge and the supply center marker.

- A label MUST fit inside its rectangle. The layout test estimates text width as `0.6 * fontSize * characters` and requires every line to fit the width, and all lines to fit the height.
- The font size is at least 9 board units. The layout file is changed to make a rectangle larger. The font is never shrunk below that minimum.
- Coast variants (`spa_nc`, `spa_sc`, `stp_nc`, `stp_sc`, `bul_ec`, `bul_sc`) do not get their own boundary. They appear as two small tags inside the parent boundary, each showing the full coast code.

### UI.3 Order entry

1. The user picks a power in the power selector. The selector lists only the powers in `view.controls`: all seven in hot-seat, and only the viewer's own seats online. Only that power's units can start an order.
2. The user clicks one of the power's units. A popup lists the verbs allowed in the current phase.
3. The user picks a verb, then clicks the province or provinces it needs. The popup shows the order text as it forms. If a fleet enters a split-coast province, the popup asks for the coast.
4. The user confirms. The UI calls `submitOrders`. The order panel lists the order and the board shows its arrow.
5. A click on an order in the panel lets the user change or delete it.

The UI MUST allow any province except Switzerland as a target. It MUST NOT hide or grey out provinces on the grounds that a move is illegal. Illegal orders are sent and come back as `Void` [SEC:Functions.3]. A tooltip MAY say that adjacency is not checked.

In a Retreat phase only dislodged units can be selected. The verbs are retreat and disband, and the options list from the adjudicator is highlighted as a hint. In a Build phase the user clicks an empty home center to build, or one of their units to disband. A power with a positive delta can also waive.

### UI.4 Phase bar and resolution

- The phase bar shows year, season, phase type, and for each power the supply centers, units, delta, and a tick when orders are entered for every unit. In online mode it also shows, for every power, whether it is marked ready. It never shows what the other powers ordered.
- In online mode each seat has a "Mark ready" switch. Changing the orders of a ready power clears its mark. A power with nothing to do in the phase is shown as "no action needed".
- The Resolve button is shown to the game master (always in hot-seat). In online mode it shows how many powers are not ready, and still works. Otherwise the phase resolves by itself when all powers are ready, if auto-resolve is on.
- The UI warns when some units have no order, because they will be treated as holding (`NoOrder`). The user can still resolve or mark ready.
- While `busy` is true, the Resolve button and all order entry are disabled and a spinner is shown.
- After resolution, the results panel lists each order with its outcome and reason. Outcomes use a text label and a symbol, not colour alone. The panel stays open until the next phase starts or the user closes it.
- When `detectWinner` returns a power, a banner names the winner and order entry stops.

### UI.5 Errors and settings

- Every `DiplomacyClientError` is shown in a banner at the top with its message. A `UserError` clears when the user acts again. An `AdjudicatorError` shows a Retry button.
- A `WrongPhaseError` from the hub means the browser was out of date. The UI reloads the view, keeps the draft if it still applies, and says that the phase changed.
- In hot-seat mode, if the first request fails because the browser blocked it (a CORS error shows as a network failure), the banner explains that the adjudicator must allow this page's origin, or that the dev proxy must be used [SEC:Config].
- A seat bar names the power or powers the viewer controls, the game id, the mode, and a connection light (live, reconnecting, offline). In online mode the game master also gets a "Share" panel, shown once, with one join link per power and a copy button for each.
- The settings dialog edits the adjudicator URL, timeout and retries (hot-seat only) and the game server address, and saves them in local storage. It also offers: New game, Export game (download JSON), Import game (upload JSON), and Delete saved game. Export, import and delete apply to hot-seat games only. An online game lives on the server.
- Import MUST validate the file with the same schema as `loadGame`. A bad file is refused and the current game is untouched.

### UI.6 Keyboard and accessibility

- All controls are reachable by keyboard. Province groups take focus with Tab, in reading order by row. Enter selects the focused province.
- Escape cancels the current draft.
- Text contrast meets WCAG AA. Focus is always visible.
- A hidden live region announces order results and phase changes.

---

## Errors

```
DiplomacyClientError
  +-- UserError
  |     +-- InvalidOrderError
  |     +-- WrongPhaseError
  |     +-- UnitNotFoundError
  |     +-- UnknownRulesetError
  |     +-- GameNotFoundError
  |     +-- UnauthorizedError                -- missing or unknown token (HTTP 401)
  |     +-- ForbiddenError                   -- valid token, wrong power or role (HTTP 403)
  +-- AdjudicatorError
  |     +-- AdjudicatorUnavailableError     -- network failure (includes a CORS block), timeout, HTTP 5xx
  |     +-- AdjudicatorRejectedError        -- HTTP 4xx, missing results, unknown outcome
  +-- StateError
  |     +-- PhaseBusyError
  |     +-- HubUnavailableError              -- the game server cannot be reached (online mode)
  |     +-- CorruptGameFileError
  +-- InternalError                         -- a bug. Log and fail loudly.
```

Every error has a `message` and a machine-readable `code` string equal to the class name without the `Error` suffix, in snake case (for example `invalid_order`). Errors keep the original cause.

---

## Config

A browser has no environment variables. Settings come from, in order: the settings dialog (saved in local storage), then build-time variables with the same names prefixed `VITE_`, then the defaults. Node.js hosts read the plain names. The game server's own settings are in [SEC:Server.3].

```
CONFIG hub:
  serverUrl:
    type: string
    default: "" (same origin as the page)
    env: DIPLOMACY_SERVER_URL
    description: base URL of the game server, for online mode. Empty means the page's own origin.
```

```
CONFIG adjudicator:
  baseUrl:
    type: string
    default: "http://localhost:5000"
    env: DIPLOMACY_ADJUDICATOR_URL
    validation: MUST be an http or https URL
    notes: the adjudicator MUST send CORS headers that allow the page origin. In development, Vite proxies `/adjudicator` to this URL, so no CORS setup is needed. A relative URL such as "/adjudicator" is allowed.
  timeoutMs:
    type: integer
    default: 10000
    env: DIPLOMACY_ADJUDICATOR_TIMEOUT_MS
    validation: 100 to 120000
  retries:
    type: integer
    default: 2
    env: DIPLOMACY_ADJUDICATOR_RETRIES
    description: retries on network failure or HTTP 5xx only, never on HTTP 4xx
    validation: 0 to 5

CONFIG storage:
  storageKeyPrefix:
    type: string
    default: "diplomacy-client:"
    description: browser local storage key prefix. One key per game.
  dataDir:
    type: string
    default: "./games"
    env: DIPLOMACY_DATA_DIR
    description: Node.js FileStore only
```

---

## Scenarios

Scenarios are the holdout set. They are in `specs/scenarios.md`. An implementation MUST pass all of them and MUST NOT edit them. Scenarios are append-only. Each scenario carries a SEC tag naming the section it checks and a tier (`[SMOKE]`, `[AFFECTED]` or `[FULL]`).

---

## TestGeneration

- Every FUNCTION MUST have a happy path test.
- Every error in a THROWS list MUST have a test that triggers it.
- Every CONSTRAINT and INVARIANT MUST have a test, with boundary values where a range applies.
- Every Outcome value MUST appear in at least one `applyResult` test.
- Test names follow `test_{function}_{behavior}`.
- Unit tests use `FakeAdjudicator`. No unit test may use the network.
- Layout tests check `BoardLayout`: all 76 provinces present once, no overlaps, all rectangles in the grid, every label fits [SEC:UI.2].
- View tests render to a DOM (happy-dom) and check labels, markers, badges and `aria-label` values. They do not compare pixels.
- End-to-end tests drive a real browser (Playwright) against the built app, with the adjudicator mocked at the network layer. A live run is opt-in.
- Hub contract tests run the same test list against `LocalHub` and against `RemoteHub` talking to a real in-process game server with a `FakeAdjudicator`. The two MUST behave the same for every call in [SEC:Hub.1], except for the differences listed in [SEC:Hub.2] and [SEC:Hub.3].
- Server tests call the HTTP API directly, and check that no response or event carries another power's orders (`redactFor` is tested against every pair of powers).
- Multi-browser end-to-end tests open several isolated browser contexts (Playwright) against one server.
- Contract tests for `HttpAdjudicator` run against a local mock HTTP server. A separate, opt-in suite (`npm run test:live`) runs against a real DiplomacyAdjudicator when `DIPLOMACY_ADJUDICATOR_URL` is set.

---

## Dependencies

```
DEPENDENCY typescript
  category : dev
  install  : npm install -D typescript
  verify   : npx tsc --version
DEPENDENCY vitest
  category : dev
  install  : npm install -D vitest
  verify   : npx vitest --version
DEPENDENCY eslint
  category : dev
  install  : npm install -D eslint typescript-eslint
  verify   : npx eslint --version
DEPENDENCY zod
  category : runtime
  install  : npm install zod
  verify   : node -e "require('zod')"
  NOTES    : validates adjudicator responses and saved game files at the boundary
DEPENDENCY vite
  category : dev
  install  : npm install -D vite
  verify   : npx vite --version
  NOTES    : dev server, dev proxy and production bundle
DEPENDENCY tsx
  category : dev
  install  : npm install -D tsx
  verify   : npx tsx --version
  NOTES    : runs and watches the game server in development
DEPENDENCY happy-dom
  category : dev
  install  : npm install -D happy-dom
  verify   : node -e "require('happy-dom')"
DEPENDENCY @playwright/test
  category : dev
  install  : npm install -D @playwright/test && npx playwright install chromium
  verify   : npx playwright --version
```

Runtime code MUST use the built-in `fetch`. It MUST NOT add an HTTP client library or a UI framework. The game server MUST use Node's built-in `http`, `crypto` and `fs` modules and MUST NOT add a web framework.

---

## FileStructure

```
index.html
src/
  adjudicator/   port.ts, http.ts, schemas.ts
  game/          service.ts, opening.ts, phase.ts, apply.ts
  orders/        book.ts, validator.ts, text.ts, draft.ts
  board/         layout.ts, layout.json           -- BoardLayout data and loader
  hub/           port.ts, local-hub.ts, remote-hub.ts, view.ts (redactFor, phaseId, canResolve)
  store/         store.ts, local-storage-store.ts, file-store.ts
  ui/            main.ts, state.ts, board-view.ts, order-panel.ts, phase-bar.ts,
                 results-panel.ts, seat-bar.ts, new-game-dialog.ts, settings-dialog.ts, styles.css
server/          main.ts, routes.ts, auth.ts, games.ts, events.ts
  errors.ts
  types.ts
  index.ts       public exports of the core (no ui)
test/
  support/       fake-adjudicator.ts, mock-server.ts
  unit/
  layout/
  view/
  hub/
  server/
  contract/
  e2e/
specs/           spec.md, opspec.md, scenarios.md
verify.sh
vite.config.ts
```

---

## BuildAndRun

```
ARTIFACT web-app
  type        : DIRECTORY
  path        : dist/
  produced_by : npm run build
  checkable   : dist/index.html exists AND dist/assets/ holds at least one .js file

ARTIFACT game-server
  type        : DIRECTORY
  path        : dist-server/
  produced_by : npm run build:server
  checkable   : dist-server/main.js exists AND `node dist-server/main.js --check` exits 0 (loads config and exits)

ARTIFACT core-library
  type        : DIRECTORY
  path        : dist-lib/
  produced_by : npm run build:lib
  checkable   : dist-lib/index.js exists AND dist-lib/index.d.ts exists
```

Commands: `npm install`, `npm run dev` (Vite dev server with the `/adjudicator` proxy), `npm run build`, `npm run build:lib`, `npm run build:server`, `npm run serve` (builds, then starts the game server, which also serves `dist/`), `npm test`, `npm run test:e2e`, `npm run lint`, `npm run typecheck`, `./verify.sh`.

---

## Boundaries

- The client MUST NOT contain adjudication logic. It MUST NOT predict whether an order will succeed.
- The client MUST NOT drop, reorder or rewrite orders it sends to the adjudicator.
- The client MUST NOT keep secrets in saved game files.
- The server MUST NOT reveal one power's current-phase orders to any other token before the phase resolves.
- The UI MUST NOT contain adjudication logic. It MUST NOT hide, grey out or block an order because it looks illegal. Only the adjudicator says that an order is `Void`.
- The board is a diagram. It MUST NOT claim to show real geography.
- Out of scope for version 0.1.0: realistic map art, messaging and chat between players, accounts and passwords, a public lobby, timers and deadlines, spectator links, variant maps, phones, a command-line front end, undo of a resolved phase, running the server on the open internet without further hardening [SEC:Server.2].
- Assumption to confirm: online games are shared by link and bearer token. There are no accounts. Anyone with a seat link can play that power.
