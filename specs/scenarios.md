# DiplomacyClient — Scenarios

> Companion to `specs/spec.md` (NLSpec, SYSTEM). These are the holdout scenarios.
> The implementation MUST pass all of them. The implementation MUST NOT edit this file.
> Scenarios are append-only. Every bug fix adds a scenario, or names an existing one that would have caught it.
>
> Tiers: **SMOKE** runs on every change (under 30 seconds). **AFFECTED** runs when the tagged section changes. **FULL** runs nightly and on version bumps.
> Unit and AFFECTED scenarios use `FakeAdjudicator`. Scenarios marked LIVE run only with `DIPLOMACY_ADJUDICATOR_URL` set.

---

## Scenarios.1 Happy Path

SCENARIO 1: New game starts in Spring 1901  [SEC:Functions.1] [SMOKE]
  GIVEN:
    - no game exists
  WHEN:
    - the host calls createGame with no options
  THEN:
    - phase is spring 1901 movement
    - ruleset is standard_2000
    - there are 22 units and 22 supply centers
    - history is empty
  NOTES:
    - Russia has 4 units. Every other power has 3.

SCENARIO 2: Orders are stored per unit  [SEC:Functions.2] [SMOKE]
  GIVEN:
    - a new game
  WHEN:
    - England submits "move yor" for the army in lvp
    - England then submits "hold" for the same army
  THEN:
    - the OrderBook holds one order for lvp
    - the order text is "hold"

SCENARIO 3: A simple move resolves and the unit moves  [SEC:Functions.4] [SMOKE]
  GIVEN:
    - a new game
    - a FakeAdjudicator scripted to return Success for the army in lvp, with no dislodged units
  WHEN:
    - England submits "move yor" for the army in lvp
    - the host calls resolvePhase
  THEN:
    - the new state has an English army in yor and none in lvp
    - the new phase is fall 1901 movement
    - history has one PhaseRecord holding the order and its result

SCENARIO 4: Every submitted order has a result  [SEC:Functions.4] [SMOKE]
  GIVEN:
    - orders submitted for 3 units
    - a FakeAdjudicator that returns results for only 2 of them
  WHEN:
    - the host calls resolvePhase
  THEN:
    - the call throws AdjudicatorRejectedError
    - the game state is unchanged
  NOTES:
    - Orders MUST NOT be dropped silently.

SCENARIO 5: Full year with no retreats or builds  [SEC:Functions.6] [SMOKE]
  GIVEN:
    - a new game and a FakeAdjudicator that returns Success for every order, with no dislodged units
    - no power gains or loses a supply center
  WHEN:
    - the host resolves Spring 1901 movement, then Fall 1901 movement
  THEN:
    - the phase after Spring is fall 1901 movement
    - the phase after Fall is spring 1902 movement
    - no retreat phase and no build phase appear in history

---

## Scenarios.2 Retreat and Build

SCENARIO 6: A dislodged unit forces a retreat phase  [SEC:Functions.6] [AFFECTED]
  GIVEN:
    - a Spring movement result with one dislodged unit and a non-empty retreatOptions list
  WHEN:
    - the host calls resolvePhase
  THEN:
    - the new phase is spring 1901 retreat
    - state.dislodged holds the unit, attackedFrom and retreatOptions from the adjudicator
    - the dislodged unit is not in state.units

SCENARIO 7: A retreat is applied  [SEC:Functions.5] [AFFECTED]
  GIVEN:
    - a retreat phase with one dislodged unit
    - a FakeAdjudicator that returns Success for a retreat order to a province in retreatOptions
  WHEN:
    - the power submits that retreat order and the host calls resolvePhase
  THEN:
    - the unit appears in the retreat province
    - state.dislodged is empty
    - the next phase is fall movement

SCENARIO 8: A retreat to an invalid province is refused locally  [SEC:Functions.2] [AFFECTED]
  GIVEN:
    - a retreat phase
    - a retreat order for a unit that is not in state.dislodged
  WHEN:
    - the host calls submitOrders
  THEN:
    - the call throws UnitNotFoundError
    - no order is stored

SCENARIO 9: Build obligations after Fall  [SEC:Functions.7] [AFFECTED]
  GIVEN:
    - a state where England owns 4 supply centers and has 3 units, and Turkey owns 3 centers and has 4 units
  WHEN:
    - the host calls buildObligations
  THEN:
    - England has delta +1
    - Turkey has delta -1
    - powers with delta 0 are absent

SCENARIO 10: Fall with no obligations skips the build phase  [SEC:Functions.6] [AFFECTED]
  GIVEN:
    - a Fall movement result with no dislodged units and every power at delta 0
  WHEN:
    - the host calls resolvePhase
  THEN:
    - the new phase is spring movement of the next year

SCENARIO 11: Supply centers change hands after Fall  [SEC:Functions.5] [AFFECTED]
  GIVEN:
    - a Fall movement where a unit moves onto an unowned supply center
  WHEN:
    - the host calls resolvePhase
  THEN:
    - the center is listed under that unit's power in supplyCenters
    - the center was not reassigned during Spring

SCENARIO 12: Build adds a unit  [SEC:Functions.5] [AFFECTED]
  GIVEN:
    - a build phase where England has delta +1
    - a FakeAdjudicator that returns Success for a build order at lon
  WHEN:
    - England submits "build army" for lon and the host calls resolvePhase
  THEN:
    - state.units contains an English army in lon
    - the next phase is spring movement of the next year

---

## Scenarios.3 Error Handling

SCENARIO 13: Orders for the wrong power are refused  [SEC:Functions.2] [SMOKE]
  GIVEN:
    - a new game
  WHEN:
    - England submits an order whose power field is france
  THEN:
    - the call throws InvalidOrderError
    - no order is stored

SCENARIO 14: One bad order voids the whole call  [SEC:Functions.2] [SMOKE]
  GIVEN:
    - a new game
  WHEN:
    - England submits two orders, the first valid and the second with an empty text
  THEN:
    - the call throws InvalidOrderError
    - the OrderBook is unchanged (the first order is not stored)

SCENARIO 15: Adjudicator down leaves state unchanged  [SEC:Functions.4] [SMOKE]
  GIVEN:
    - a game with submitted orders
    - an adjudicator that fails with a network error on every attempt
  WHEN:
    - the host calls resolvePhase
  THEN:
    - the call throws AdjudicatorUnavailableError
    - the game state equals the state before the call
    - the saved game file is unchanged

SCENARIO 16: HTTP 400 is not retried  [SEC:API.2] [AFFECTED]
  GIVEN:
    - a mock server that answers HTTP 400 with { "error": "Unknown province code(s): xyz" }
    - retries = 2
  WHEN:
    - HttpAdjudicator sends a movement request
  THEN:
    - the mock server received exactly 1 request
    - the call throws AdjudicatorRejectedError carrying the server's error text

SCENARIO 17: HTTP 503 is retried  [SEC:API.2] [AFFECTED]
  GIVEN:
    - a mock server that answers 503 twice, then 200
    - retries = 2
  WHEN:
    - HttpAdjudicator sends a movement request
  THEN:
    - the mock server received exactly 3 requests
    - the call returns the 200 result

SCENARIO 18: Unknown outcome string is rejected  [SEC:API.2] [AFFECTED]
  GIVEN:
    - a mock server returning an orderResults entry with outcome "Maybe"
  WHEN:
    - HttpAdjudicator parses the response
  THEN:
    - the call throws AdjudicatorRejectedError

SCENARIO 19: Concurrent resolve is refused  [SEC:Functions.4] [AFFECTED]
  GIVEN:
    - a FakeAdjudicator that waits before answering
  WHEN:
    - the host calls resolvePhase twice at the same time on the same game
  THEN:
    - exactly one call succeeds
    - the other throws PhaseBusyError

SCENARIO 20: Orders for the wrong phase are refused  [SEC:Functions.2] [AFFECTED]
  GIVEN:
    - a game in a movement phase
  WHEN:
    - a power submits a build order
  THEN:
    - the call throws WrongPhaseError

---

## Scenarios.4 Persistence

SCENARIO 21: Save and load round trip  [SEC:Functions.9] [SMOKE]
  GIVEN:
    - a game that has resolved one phase
  WHEN:
    - the host saves it and loads it by id
  THEN:
    - the loaded state is deeply equal to the saved state

SCENARIO 22: Unknown game id  [SEC:Functions.9] [AFFECTED]
  GIVEN:
    - an empty data directory
  WHEN:
    - the host calls loadGame with id "nope"
  THEN:
    - the call throws GameNotFoundError

SCENARIO 23: Corrupt file is reported, not repaired  [SEC:Functions.9] [AFFECTED]
  GIVEN:
    - a game file containing invalid JSON
  WHEN:
    - the host calls loadGame
  THEN:
    - the call throws CorruptGameFileError
    - the file is not modified

SCENARIO 24: A failed save leaves the old file  [SEC:Functions.9] [FULL]
  GIVEN:
    - a saved game
    - a file system that fails when the temporary file is renamed
  WHEN:
    - the host saves a changed state
  THEN:
    - the original file still loads and equals the earlier state

---

## Scenarios.5 Edge Cases

SCENARIO 25: Void and NoOrder results are kept  [SEC:Functions.5] [AFFECTED]
  GIVEN:
    - a result with Void for one unit and NoOrder for another
  WHEN:
    - the host calls resolvePhase
  THEN:
    - both results appear in the PhaseRecord
    - neither unit moves

SCENARIO 26: Bounce leaves both units in place  [SEC:Functions.5] [AFFECTED]
  GIVEN:
    - two units whose move orders both return Bounced
  WHEN:
    - the host calls resolvePhase
  THEN:
    - both units are still in their original provinces

SCENARIO 27: Winner at 18 centers  [SEC:Functions.8] [AFFECTED]
  GIVEN:
    - a state where one power controls 18 supply centers
  WHEN:
    - the host calls detectWinner
  THEN:
    - the call returns that power
  NOTES:
    - At 17 centers the call returns null.

SCENARIO 28: Coast provinces survive the round trip  [SEC:API.2] [AFFECTED]
  GIVEN:
    - a fleet in "spa_sc" and an order "move mao"
  WHEN:
    - HttpAdjudicator builds the request and the host applies the result
  THEN:
    - the request carries province "spa_sc" unchanged
    - the new state keeps the fleet's coast when it does not move

SCENARIO 29: No input is mutated  [SEC:Architecture.3] [FULL]
  GIVEN:
    - a deep-frozen GameState and OrderBook
  WHEN:
    - the host calls resolvePhase with a FakeAdjudicator
  THEN:
    - no exception from writing to a frozen object occurs
    - the returned state is a new object

---

## Scenarios.6 Live Adjudicator (opt-in)

SCENARIO 30: Contract with a real DiplomacyAdjudicator  [SEC:API.2] [FULL] LIVE
  GIVEN:
    - DIPLOMACY_ADJUDICATOR_URL points to a running DiplomacyAdjudicator
  WHEN:
    - the host resolves Spring 1901 with England: "move yor" for the army in lvp, "support army lvp move yor" for the fleet in edi
  THEN:
    - the response has one result per submitted order
    - the army in lvp has outcome Success
    - the game moves to the next phase without error

SCENARIO 31: Unknown ruleset reaches the user as an error  [SEC:API.2] [FULL] LIVE
  GIVEN:
    - a live adjudicator
  WHEN:
    - the client requests ruleset "standard_1999"
  THEN:
    - the call throws AdjudicatorRejectedError
    - the error text lists the supported rulesets

---

## Scenarios.7 Board Layout and Labels

Added for the browser front end. Layout and view scenarios run in a DOM test environment, not a real browser.

SCENARIO 32: Layout covers the whole map  [SEC:DataModel.4] [SMOKE]
  GIVEN:
    - the bundled BoardLayout
    - the province list of the adjudicator's standard map (76 provinces, coast variants excluded)
  WHEN:
    - the layout test compares the two sets of codes
  THEN:
    - every code appears exactly once in the layout
    - the layout has no extra codes
    - the six coast variants (spa_nc, spa_sc, stp_nc, stp_sc, bul_ec, bul_sc) have no shape of their own

SCENARIO 33: Boundaries do not overlap  [SEC:DataModel.4] [SMOKE]
  GIVEN:
    - the bundled BoardLayout
  WHEN:
    - the layout test checks every pair of rectangles
  THEN:
    - no two rectangles overlap
    - every rectangle lies inside gridWidth by gridHeight
    - every rectangle has w >= 2 and h >= 2

SCENARIO 34: Every label fits its boundary  [SEC:UI.2] [SMOKE]
  GIVEN:
    - the bundled BoardLayout and the province names from the standard map
  WHEN:
    - the layout test wraps each label at spaces and estimates width as 0.6 * fontSize * characters, with a font size of at least 9 board units
  THEN:
    - every line fits the rectangle width
    - all lines together fit the rectangle height
  NOTES:
    - The longest names to check are "Mid-Atlantic Ocean", "North Atlantic Ocean", "Eastern Mediterranean", "Ionian Sea", "Heligoland Bight" and "Constantinople".

SCENARIO 35: Each boundary shows its code and name  [SEC:UI.2] [SMOKE]
  GIVEN:
    - a new game rendered by BoardView into a DOM
  WHEN:
    - the test reads the board SVG
  THEN:
    - each of the 76 province groups contains its code in capitals ("LON") and its full name ("London") as text
    - the code and name are inside that province's rectangle
    - each province group has aria-label "London (LON)"

SCENARIO 36: Order text uses the adjudicator grammar  [SEC:Functions.10] [SMOKE]
  GIVEN:
    - complete drafts for every verb
  WHEN:
    - buildOrderText runs on each
  THEN:
    - hold gives "hold"
    - move to yor gives "move yor"
    - a fleet moving to spa on the south coast gives "move spa_sc"
    - support the army in lon to move to yor gives "support army lon move yor"
    - support the army in lon to hold gives "support army lon"
    - convoy the army in lon to yor gives "convoy army lon move yor"
    - retreat to bur gives "retreat bur"
    - disband gives "disband"
    - build a fleet at lon gives "build fleet lon" with unitType fleet and province lon
    - waive gives "waive"
  NOTES:
    - An incomplete draft gives null, never partial text. The adjudicator turns unreadable text into a hold without an error.

SCENARIO 37: Split coasts show as tags  [SEC:UI.2] [AFFECTED]
  GIVEN:
    - a rendered board
  WHEN:
    - the test reads the Spain, St Petersburg and Bulgaria groups
  THEN:
    - each holds two coast tags ("nc", "sc"; "nc", "sc"; "ec", "sc")
    - no group exists for spa_nc, spa_sc, stp_nc, stp_sc, bul_ec or bul_sc

SCENARIO 38: Switzerland cannot be used  [SEC:UI.1] [AFFECTED]
  GIVEN:
    - a rendered board and a draft for a move
  WHEN:
    - the user clicks Switzerland
  THEN:
    - the draft is unchanged
    - Switzerland is drawn with a hatched fill and still shows its label

---

## Scenarios.8 Board Display

SCENARIO 39: Units are drawn from the state  [SEC:UI.1] [SMOKE]
  GIVEN:
    - a new game
  WHEN:
    - BoardView renders
  THEN:
    - there are 22 unit badges
    - the badge in lon is an "F" in the England colour, and the badge in lvp is an "A"
    - Russia has 4 badges
  NOTES:
    - Fleet and army letters are F and A.

SCENARIO 40: Supply center ownership is shown  [SEC:UI.1] [AFFECTED]
  GIVEN:
    - a state where France owns bel
  WHEN:
    - BoardView renders
  THEN:
    - bel has a supply center marker and a France-coloured border
    - a home center owned by its own power has a solid border
    - a home center held by another power has a dashed border in its home power's colour

SCENARIO 41: A move is entered by clicking  [SEC:UI.3] [SMOKE]
  GIVEN:
    - a new game and England selected as the active power
  WHEN:
    - the user clicks the army in lvp, picks "Move", then clicks yor, then confirms
  THEN:
    - the order panel lists "A lvp move yor"
    - OrderBook holds { power england, unitType army, province lvp, text "move yor" }
    - the board shows a solid arrow from lvp to yor

SCENARIO 42: A support is entered in two clicks  [SEC:Functions.11] [AFFECTED]
  GIVEN:
    - England is active, with a fleet in nth and an army in lon
  WHEN:
    - the user clicks the fleet in nth, picks "Support", clicks lon, then clicks yor
  THEN:
    - the draft text is "support army lon move yor"
    - after confirmation the board shows a dashed arrow

SCENARIO 43: A fleet entering a split coast must choose  [SEC:UI.3] [AFFECTED]
  GIVEN:
    - France is active, with a fleet in mao
  WHEN:
    - the user picks "Move" and clicks spa
  THEN:
    - the popup asks for a coast (nc or sc)
    - confirmation is disabled until one is chosen
    - the order text is "move spa_nc" after nc is chosen
  NOTES:
    - An army moving to spa does not see this question.

SCENARIO 44: Illegal targets are not blocked  [SEC:UI.3] [SMOKE]
  GIVEN:
    - England is active, with an army in lon
  WHEN:
    - the user picks "Move" and clicks mos (not adjacent)
  THEN:
    - the draft accepts the target
    - no province is greyed out or disabled (except Switzerland)
    - after resolution with a FakeAdjudicator that returns Void, the results panel shows "Void" for that order
  NOTES:
    - The client does not adjudicate. See Boundaries.

SCENARIO 45: Retreat phase limits selection  [SEC:UI.3] [AFFECTED]
  GIVEN:
    - a Retreat phase with one dislodged English army and one other English unit that was not dislodged
  WHEN:
    - the user tries to click each unit
  THEN:
    - only the dislodged unit starts a draft
    - its verbs are "Retreat" and "Disband"
    - the provinces in retreatOptions are highlighted as a hint
    - the user can still click a province outside retreatOptions as a target

SCENARIO 46: Build phase uses home centers  [SEC:UI.3] [AFFECTED]
  GIVEN:
    - a Build phase where England has delta +1 and lon is empty
  WHEN:
    - the user clicks lon, picks "Build fleet" and confirms
  THEN:
    - the order is { unitType fleet, province lon, text "build fleet lon" }
    - England also has a "Waive" action
    - a power with delta -1 can click one of its units to disband it, and has no Waive action

---

## Scenarios.9 Phase Flow in the Browser

SCENARIO 47: Resolve is locked while busy  [SEC:UI.4] [SMOKE]
  GIVEN:
    - a FakeAdjudicator that waits before answering
  WHEN:
    - the user presses Resolve
  THEN:
    - while waiting, Resolve and all order entry are disabled and a spinner is shown
    - after the answer, they are enabled again for the next phase

SCENARIO 48: Missing orders warn but do not block  [SEC:UI.4] [AFFECTED]
  GIVEN:
    - a movement phase where England has orders for 2 of its 3 units
  WHEN:
    - the user presses Resolve
  THEN:
    - a warning names the unit with no order and says it will hold
    - the user can confirm and the phase resolves
    - that unit's result in the results panel is "NoOrder"

SCENARIO 49: Results panel uses text, not colour alone  [SEC:UI.4] [AFFECTED]
  GIVEN:
    - a result containing one of each outcome: Success, Failure, Bounced, Cut, Void, Dislodged, NoOrder
  WHEN:
    - the results panel renders
  THEN:
    - each row shows the unit, the order, the outcome as a word and a symbol, and the reason if present
    - the panel stays open until the next phase starts or the user closes it

SCENARIO 50: Adjudicator errors can be retried  [SEC:UI.5] [SMOKE]
  GIVEN:
    - an adjudicator that fails once with a network error and then works
  WHEN:
    - the user presses Resolve, sees the banner, and presses Retry
  THEN:
    - the banner showed the error message and a Retry button
    - after Retry the phase resolves and the banner is gone
    - the game state did not change between the two attempts

SCENARIO 51: A CORS block is explained  [SEC:UI.5] [AFFECTED]
  GIVEN:
    - a fetch that fails the way a browser CORS block does (TypeError, no status)
  WHEN:
    - the user presses Resolve
  THEN:
    - the banner says the adjudicator must allow this page's origin, or that the dev proxy must be used
    - the error is an AdjudicatorUnavailableError

SCENARIO 52: Winner ends the game  [SEC:UI.4] [AFFECTED]
  GIVEN:
    - a state where one power controls 18 supply centers
  WHEN:
    - the board renders
  THEN:
    - a banner names that power
    - order entry and Resolve are disabled

SCENARIO 53: Power summary  [SEC:Functions.12] [AFFECTED]
  GIVEN:
    - a movement phase where England has entered orders for all 3 units and Russia for 2 of 4
  WHEN:
    - powerSummary runs
  THEN:
    - England shows a tick and Russia does not
    - each power shows its supply center count, unit count and delta

---

## Scenarios.10 Saving, Export and Accessibility

SCENARIO 54: A game survives a page reload  [SEC:Functions.9] [SMOKE]
  GIVEN:
    - a game that resolved one phase, saved by LocalStorageStore
  WHEN:
    - the page reloads
  THEN:
    - the same game opens at the same phase
    - the pending orders for the new phase are empty

SCENARIO 55: Export and import round trip  [SEC:UI.5] [AFFECTED]
  GIVEN:
    - a game that resolved two phases
  WHEN:
    - the user exports it, deletes the saved game, and imports the file
  THEN:
    - the imported state deeply equals the exported state

SCENARIO 56: A bad import is refused  [SEC:UI.5] [AFFECTED]
  GIVEN:
    - a running game and a file with valid JSON that is not a GameState
  WHEN:
    - the user imports the file
  THEN:
    - a banner explains the file is not a game
    - the running game is unchanged

SCENARIO 57: Settings are kept  [SEC:UI.5] [AFFECTED]
  GIVEN:
    - the user sets the adjudicator URL to "http://example.test:5001" in the settings dialog
  WHEN:
    - the page reloads and the user resolves a phase
  THEN:
    - the request goes to "http://example.test:5001/adjudicate/movement"

SCENARIO 58: The board works from the keyboard  [SEC:UI.6] [AFFECTED]
  GIVEN:
    - a rendered board
  WHEN:
    - the user presses Tab until the province "London (LON)" has focus, presses Enter, then Escape
  THEN:
    - focus is visibly shown
    - Enter selects the province
    - Escape cancels any draft and leaves the order book unchanged

SCENARIO 59: Order results are announced  [SEC:UI.6] [AFFECTED]
  GIVEN:
    - a screen-reader live region on the page
  WHEN:
    - a phase resolves
  THEN:
    - the live region text names the new phase and the number of successful and failed orders

---

## Scenarios.11 End-to-End (real browser)

SCENARIO 60: One full spring turn  [SEC:UI.4] [FULL]
  GIVEN:
    - the built app opened in headless Chromium
    - the adjudicator mocked at the network layer to return Success for every order
  WHEN:
    - the user starts a game, enters one move for England (the army in lvp to yor), presses Resolve and confirms the missing-orders warning
  THEN:
    - the phase bar reads "Fall 1901 Movement"
    - the English army is drawn in yor
    - the results panel lists the orders with outcomes
    - no error appears in the browser console

SCENARIO 61: The mock sees the right request  [SEC:API.2] [FULL]
  GIVEN:
    - the same set-up as scenario 60
  WHEN:
    - the user resolves Spring 1901
  THEN:
    - the mocked adjudicator received one POST to /adjudicate/movement
    - the body holds 22 units, the supply centers of all powers, and one order per unit with the field orderText

---

## Scenarios.12 Play Modes

Added for hot-seat and online play. "Server" means the game server with a `FakeAdjudicator`. "Browser A", "Browser B" and so on are separate browser contexts with their own local storage.

SCENARIO 62: The mode is chosen when the game is created  [SEC:Hub.4] [SMOKE]
  GIVEN:
    - the New Game dialog
  WHEN:
    - the user opens it
  THEN:
    - the mode choices are "Hot-seat" and "Online"
    - Hot-seat is selected by default
    - after the game starts, the mode is shown in the seat bar and cannot be changed

SCENARIO 63: Hot-seat controls all seven powers  [SEC:Hub.2] [SMOKE]
  GIVEN:
    - a new hot-seat game
  WHEN:
    - the view is read
  THEN:
    - controls holds all seven powers
    - isGameMaster is true
    - the power selector lists all seven powers
    - Resolve is always available

SCENARIO 64: Hot-seat can hide other powers' orders  [SEC:Hub.2] [AFFECTED]
  GIVEN:
    - a hot-seat game with orders entered for England and France, and England selected
  WHEN:
    - "Hide other powers' orders" is on (the default)
  THEN:
    - the board draws England's arrows only
    - turning the switch off draws France's arrows too
    - the stored orders are the same in both cases

SCENARIO 65: LocalHub and RemoteHub behave the same  [SEC:Hub.1] [FULL]
  GIVEN:
    - the hub contract test list, run once against LocalHub and once against RemoteHub with a real in-process server
  WHEN:
    - the list runs: submit orders, replace orders, clear orders, resolve, resolve with a stale phase id, resolve when the adjudicator fails
  THEN:
    - both hubs give the same phase, positions and results after each step
    - both reject a stale phase id with WrongPhaseError and change nothing
    - a failed resolution leaves the game unchanged in both
  NOTES:
    - The differences allowed are the ones in Hub.2 and Hub.3 (controls, readiness, push events).

---

## Scenarios.13 Online Games and Seats

SCENARIO 66: Creating an online game returns seats  [SEC:Server.1] [SMOKE]
  GIVEN:
    - a running server
  WHEN:
    - a client posts to /api/games
  THEN:
    - the response status is 201
    - it holds a gameId, a masterToken and 7 seats, one per power, each with a different token
    - each token is at least 128 bits
    - the server's stored file holds hashes of the tokens, not the tokens

SCENARIO 67: A join link opens the right seat  [SEC:Hub.4] [SMOKE]
  GIVEN:
    - an online game and the England join link
  WHEN:
    - Browser A opens the link
  THEN:
    - Browser A shows "You are playing England" in the seat bar
    - the power selector lists England only
    - the token is stored in local storage and removed from the address bar

SCENARIO 68: The seat survives a reload  [SEC:Hub.3] [AFFECTED]
  GIVEN:
    - Browser A joined as England
  WHEN:
    - the page reloads
  THEN:
    - Browser A is still England, with no link needed
    - England's orders for the phase are still shown

SCENARIO 69: One browser may hold several seats  [SEC:Hub.3] [AFFECTED]
  GIVEN:
    - one browser that opens the England link and then the France link
  WHEN:
    - the view is read
  THEN:
    - controls holds england and france
    - the power selector lists both
    - Germany's units cannot start a draft

SCENARIO 70: A token cannot act for another power  [SEC:Server.2] [SMOKE]
  GIVEN:
    - an online game
  WHEN:
    - the England token is used to PUT orders for France
  THEN:
    - the response status is 403
    - France's orders are unchanged

SCENARIO 71: The master cannot read or write orders  [SEC:Server.2] [SMOKE]
  GIVEN:
    - England has orders stored
  WHEN:
    - the master token reads the game and tries to PUT orders for England
  THEN:
    - the view's myOrders is empty and hasOrders lists england
    - the PUT returns 403

SCENARIO 72: Missing or unknown tokens are refused  [SEC:Server.1] [SMOKE]
  GIVEN:
    - an online game
  WHEN:
    - a request is sent with no token, and another with a made-up token
  THEN:
    - both get 401
    - nothing in the game changes

---

## Scenarios.14 Secrecy, Readiness and Resolution

SCENARIO 73: Orders stay secret until resolution  [SEC:Functions.15] [SMOKE]
  GIVEN:
    - an online game where England has submitted orders
  WHEN:
    - France reads the game, the master reads the game, and France's event stream receives an update
  THEN:
    - none of those carries England's orders; France sees "hasOrders" listing england
    - after the phase resolves, all orders of the phase appear in lastResult for every token

SCENARIO 74: redactFor holds for every power pair  [SEC:Functions.15] [AFFECTED]
  GIVEN:
    - a server game with orders stored for all seven powers
  WHEN:
    - redactFor runs for each power as the viewer
  THEN:
    - myOrders holds only that power's orders
    - the other six powers' orders are found nowhere in the view, including nested fields

SCENARIO 75: Other browsers see readiness, not orders  [SEC:UI.4] [AFFECTED]
  GIVEN:
    - Browser A is England and Browser B is France
  WHEN:
    - England enters orders and marks ready
  THEN:
    - Browser B's phase bar shows England as ready within 2 seconds, with no page reload
    - Browser B's board shows no England arrows

SCENARIO 76: Changing orders clears ready  [SEC:Hub.1] [AFFECTED]
  GIVEN:
    - England is ready
  WHEN:
    - England submits changed orders
  THEN:
    - England is no longer ready
    - the other browsers see that change

SCENARIO 77: The phase resolves when everyone is ready  [SEC:Functions.13] [SMOKE]
  GIVEN:
    - an online game with auto-resolve on, a FakeAdjudicator that succeeds, and 6 of 7 powers ready
  WHEN:
    - the seventh power marks ready
  THEN:
    - the server resolves the phase exactly once
    - every connected browser receives the new phase
    - ready is empty in the new phase

SCENARIO 78: Powers with nothing to do are not waited for  [SEC:Functions.13] [AFFECTED]
  GIVEN:
    - a Retreat phase where only Austria has a dislodged unit
  WHEN:
    - Austria marks ready
  THEN:
    - the phase resolves
    - the other six powers are shown as "no action needed"

SCENARIO 79: The game master can resolve early  [SEC:Server.1] [AFFECTED]
  GIVEN:
    - 3 of 7 powers ready
  WHEN:
    - the master presses Resolve
  THEN:
    - the Resolve button showed "4 not ready"
    - the phase resolves
    - powers without orders are reported with outcome NoOrder

SCENARIO 80: A seat cannot resolve early  [SEC:Server.1] [AFFECTED]
  GIVEN:
    - 3 of 7 powers ready
  WHEN:
    - a seat token posts to /resolve
  THEN:
    - the response is 403 and the phase does not change
    - a seat browser has no Resolve button

SCENARIO 81: Two resolve requests resolve once  [SEC:Server.1] [AFFECTED]
  GIVEN:
    - a FakeAdjudicator that waits before answering
  WHEN:
    - the master posts /resolve twice at the same time
  THEN:
    - the adjudicator was called once
    - one request returns 200 and the other returns 409

SCENARIO 82: A late submission is refused  [SEC:Hub.1] [SMOKE]
  GIVEN:
    - Browser A still shows Spring 1901 after the server moved to Fall 1901
  WHEN:
    - England submits orders with the old phase id
  THEN:
    - the server answers 409 and stores nothing
    - Browser A reloads its view, shows the new phase, and tells the user the phase changed

---

## Scenarios.15 Failure and Recovery

SCENARIO 83: A failing adjudicator leaves the game intact  [SEC:Server.2] [SMOKE]
  GIVEN:
    - all powers ready and an adjudicator that returns an error
  WHEN:
    - the server tries to resolve
  THEN:
    - the response is 502 and the stored game, orders and ready marks are exactly as before
    - the game master's browser shows a banner with Retry
    - a Retry after the adjudicator recovers resolves the phase

SCENARIO 84: The server restarts without losing games  [SEC:Server.2] [AFFECTED]
  GIVEN:
    - an online game in Fall 1901 with orders stored
  WHEN:
    - the server stops and starts again
  THEN:
    - the game is at the same phase with the same orders and ready marks
    - the old tokens still work

SCENARIO 85: A dropped stream reconnects  [SEC:Hub.3] [AFFECTED]
  GIVEN:
    - Browser B connected to the event stream
  WHEN:
    - the connection drops for 5 seconds while the game changes, and then returns
  THEN:
    - the seat bar shows "reconnecting", then "live"
    - after reconnecting the browser fetches the current view and shows the change it missed
    - an event with a lower revision than the one shown is ignored

SCENARIO 86: The server being down is reported  [SEC:UI.5] [AFFECTED]
  GIVEN:
    - an online game open in a browser
  WHEN:
    - the server stops and the user presses "Mark ready"
  THEN:
    - the banner shows a HubUnavailableError message with a Retry button
    - the local view is not changed as if the call had worked

SCENARIO 87: Bad order data is refused  [SEC:Server.1] [AFFECTED]
  GIVEN:
    - an online game
  WHEN:
    - England's seat sends an order with empty text
  THEN:
    - the response is 422
    - none of England's orders in that request are stored

---

## Scenarios.16 Multi-Browser End-to-End (real browsers)

SCENARIO 88: A full online spring turn with three browsers  [SEC:Hub.3] [FULL]
  GIVEN:
    - the built app and a server with a FakeAdjudicator that succeeds, in headless Chromium
    - the master creates a game, and browsers for England, France and Germany open their links
  WHEN:
    - England, France and Germany each enter a move and mark ready, and the master presses Resolve
  THEN:
    - all three browsers show "Fall 1901 Movement" within 3 seconds
    - each browser draws the moved units, and the results panel shows all orders of the phase
    - before Resolve, none of the browsers drew another power's arrows
    - no error appears in any browser console

SCENARIO 89: Hot-seat still works with no server  [SEC:Hub.2] [FULL]
  GIVEN:
    - the built app opened from static files and the adjudicator mocked at the network layer
  WHEN:
    - the user starts a hot-seat game and resolves Spring 1901
  THEN:
    - no request goes to /api
    - the only request that leaves the browser is the one to the adjudicator
