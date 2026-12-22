# DiplomacyClient — Operational Specification

> Version: 0.1.0
> Author: woliver13
> Date: 2026-12-21
> Status: Draft

```
SECTIONS:
  Abstract, ExecutorRequirements, Workflow, Bindings, Approvals, Learning,
  Observability, Rollback, Scenarios, Boundaries
```

Format notes. This document follows the OpSpec template (sddiv/OpSpec-Specification). It says **how** DiplomacyClient is built, checked and released. `specs/spec.md` (NLSpec) says **what** is built. Stages are numbered. Gates sit between stages. Every rework loop has a `max_cycles` value.

The OpSpec template has more primitives than this file uses (for example INTERACTION, FEEDBACK_RULE, CONDUIT and RUNBOOK). This file uses only STAGE, GATE, BINDING, APPROVAL and LEARNING RULE, because the project is small. Add others when they are needed.

---

## Abstract

DiplomacyClient Delivery is the operational specification for taking `specs/spec.md` and `specs/scenarios.md` from draft to a released TypeScript package. Input: the spec files and the repository. Output: a built browser app in `dist/`, a built core library in `dist-lib/`, a built game server in `dist-server/`, a passing `verify.sh` run, and a tagged release. The human interaction points are: the SPEC REVIEW gate, the RELEASE gate and any change to a scenario.

---

## ExecutorRequirements

```
executor_type: SHELL_RUNNER
hardware:
  network: required for `npm install`, the Playwright browser download, and the opt-in live scenarios only
  persistent_state: the git working tree
integrations:
  - git
  - node >= 20 and npm
  - Chromium, installed with `npx playwright install chromium`, for the end-to-end scenarios
  - gh (GitHub CLI), release stage only
COMPATIBILITY CHECK:
  command    : node --version && npm --version && git --version
  fail_action: ABORT
```

The executor is a coding agent or a person running the commands by hand. Every stage MUST work from a clean clone.

---

## Workflow

```
STAGE 1: Spec validation
  ENTRY:
    - specs/spec.md, specs/scenarios.md and specs/opspec.md exist
  OPERATIONS:
    - run `./verify.sh --specs`
  EXIT:
    - exit code 0 (all sections present, every [SEC:...] tag resolves, every scenario is numbered once)
  ON_FAILURE:
    - classify as SPEC_GAP, fix the spec text, repeat the stage
  PRODUCES:
    - a validated spec set
  DURATION:
    expected: 2 seconds
    timeout : 30 seconds

GATE 1: Spec review
  EVALUATES: the spec set against the open questions in `spec.md` Boundaries
  DECISION:
    PASS:   no open question blocks implementation -> go to STAGE 2
    REWORK: an open question blocks implementation -> go to STAGE 1
      max_cycles: 3
    FAIL:   the spec and the goal disagree -> escalate to the owner
  TIMEOUT: none (human gate)
  AUDIT: record the decision in the commit message of the spec change

STAGE 2: Implement
  ENTRY:
    - GATE 1 PASS
    - a clean working tree on a feature branch
  OPERATIONS:
    - build the core and its tests first (no browser), then the game server and the hubs, then the UI on top of them
    - write one failing test per scenario tier SMOKE first, then make it pass
    - add the remaining scenarios by tier, in the order SMOKE, AFFECTED, FULL
    - keep each change small and run `./verify.sh --fast` after each one
  EXIT:
    - `./verify.sh` exits 0
  ON_FAILURE:
    - go to STAGE 3 (Fix)
  PRODUCES:
    - src/, test/, a built dist/
  DURATION:
    expected: hours
    timeout : none

STAGE 3: Fix
  ENTRY:
    - `./verify.sh` failed
  OPERATIONS:
    - classify each failure: SPEC_GAP, IMPL_BUG, ENV_ISSUE or AMBIGUITY
    - IMPL_BUG: fix the code
    - ENV_ISSUE: fix the environment or the script
    - SPEC_GAP or AMBIGUITY: STOP, do not change code to match a guess, go to GATE 1
  EXIT:
    - `./verify.sh` exits 0
  ON_FAILURE:
    - after 3 attempts on one scenario, or 10 attempts in total, escalate to the owner
  PRODUCES:
    - a fix commit that names the scenario it repairs

STAGE 4: Validate
  ENTRY:
    - STAGE 2 or STAGE 3 exit met
  OPERATIONS:
    - run `./verify.sh --full` (build, lint, typecheck, all scenario tiers, the end-to-end browser runs including the multi-browser online run, the server tests, artifact checks)
    - when DIPLOMACY_ADJUDICATOR_URL is set, run the LIVE scenarios as well
    - start the game server on a free port for the multi-browser scenarios, and stop it afterwards (only the process this stage started)
  EXIT:
    - exit code 0
  ON_FAILURE:
    - go to STAGE 3
  PRODUCES:
    - a verify report in `.verify/report.json`
  DURATION:
    expected: 1 minute
    timeout : 10 minutes

GATE 2: Release
  EVALUATES: the verify report and the diff since the last tag
  DECISION:
    PASS:   report clean, no scenario edited or removed -> go to STAGE 5 after APPROVAL release-approval
    REWORK: report has failures -> go to STAGE 3
      max_cycles: 3
    FAIL:   a scenario was edited or deleted without approval -> block and escalate
  TIMEOUT: none
  AUDIT: keep the report with the release

STAGE 5: Release
  ENTRY:
    - GATE 2 PASS and release-approval granted
  OPERATIONS:
    - update the version in package.json and the spec headers
    - tag `v{version}` and push the tag
    - create a GitHub release with notes
  EXIT:
    - the tag exists on the remote
  ON_FAILURE:
    - run ROLLBACK release
  PRODUCES:
    - a tagged release
```

---

## Bindings

```
BINDING verify-script
  type      : CONFIG
  stage     : 1, 2, 3, 4
  generates : the single check entry point
  template  : |
    ./verify.sh [--specs | --fast | --full]
  variables : none

BINDING scenario-immutability
  type      : RULE
  stage     : 2, 3, 4
  generates : a check that scenarios.md was not edited except by appending
  template  : |
    IF git diff {base}..HEAD -- specs/scenarios.md contains a removed or changed line
    THEN GATE 2 = FAIL
  variables : base = the last release tag, or the first commit

BINDING failure-classes
  type      : PROMPT
  stage     : 3
  generates : the classification of a failing check
  template  : |
    Classify the failure as one of SPEC_GAP, IMPL_BUG, ENV_ISSUE, AMBIGUITY.
    Name the scenario number. Do not edit specs/scenarios.md.
  variables : none
```

---

## Approvals

```
APPROVAL release-approval
  required_for: STAGE 5 Release
  approvers   : repository owner
  channel      : the chat session or a pull request review
  min_approvals: 1
  sla         : none
  escalation  : none (single owner)
  bypass      : none
  audit       : true

APPROVAL scenario-change
  required_for: any edit or removal of an existing scenario
  approvers   : repository owner
  channel      : pull request review
  min_approvals: 1
  bypass      : none
  audit       : true
```

Appending a new scenario does not need approval.

---

## Learning

```
LEARNING RULE flaky-scenario-note
  observes : repeated failures of the same scenario that pass on retry
  window   : last 10 verify runs
  learns   : which scenarios are flaky
  proposes : a note in the pull request. It never retries or skips the scenario on its own.
  boundary : HARD
  approval : HUMAN_REQUIRED
  rollback : delete the note

BOUNDARIES:
  IMMUTABLE:
    - specs/scenarios.md existing entries
    - the rule that the client contains no adjudication logic
    - the failure-class rule that SPEC_GAP and AMBIGUITY stop the work
  MUTABLE_WITH_APPROVAL:
    - specs/spec.md
    - specs/opspec.md
    - the retry limits in Workflow
  AUTO_TUNABLE:
    - the timeout values in `verify.sh` (not the scenario set)
```

---

## Observability

- `verify.sh` prints one line per check: `PASS`, `FAIL` or `SKIP`, with a reason for `SKIP`.
- `verify.sh --full` writes `.verify/report.json` with the check names, results and durations.
- A `SKIP` is never a pass. The final line says how many checks were skipped.

---

## Rollback

```
ROLLBACK release
  applies_to: STAGE 5 Release
  steps:
    1. delete the remote tag `v{version}` (needs a fresh owner confirmation)
    2. mark the GitHub release as a draft or delete it
    3. revert the version commit
  verify: `git ls-remote --tags origin v{version}` returns nothing
```

---

## Scenarios

These scenarios check the **workflow**. The application scenarios are in `specs/scenarios.md`.

SCENARIO 1: Clean clone passes spec validation  [SMOKE]
  GIVEN: a fresh clone of the repository
  WHEN:  `./verify.sh --specs` runs
  THEN:  exit code is 0
  VALIDATES: STAGE 1

SCENARIO 2: A dangling reference fails validation  [AFFECTED]
  GIVEN: a scenario tagged `[SEC:Nope.1]` where no such section exists
  WHEN:  `./verify.sh --specs` runs
  THEN:  exit code is not 0 and the output names the tag
  VALIDATES: STAGE 1

SCENARIO 3: Spec gap stops implementation  [AFFECTED]
  GIVEN: a failing scenario that the verifier classes as SPEC_GAP
  WHEN:  STAGE 3 runs
  THEN:  no code changes are made and the flow returns to GATE 1
  VALIDATES: STAGE 3

SCENARIO 4: Rework loop is bounded  [AFFECTED]
  GIVEN: GATE 2 returns REWORK three times
  WHEN:  the fourth REWORK would occur
  THEN:  the gate escalates to the owner
  VALIDATES: GATE 2

SCENARIO 5: Editing a scenario blocks release  [AFFECTED]
  GIVEN: a diff that changes an existing line of specs/scenarios.md
  WHEN:  GATE 2 evaluates
  THEN:  the result is FAIL
  VALIDATES: BINDING scenario-immutability

SCENARIO 6: Release needs approval  [SMOKE]
  GIVEN: GATE 2 is PASS and release-approval is not granted
  WHEN:  STAGE 5 is requested
  THEN:  the stage does not start
  VALIDATES: APPROVAL release-approval

SCENARIO 7: Skipped checks are visible  [SMOKE]
  GIVEN: no package.json exists yet
  WHEN:  `./verify.sh` runs
  THEN:  code checks print SKIP with a reason, and the last line counts them
  VALIDATES: STAGE 4

SCENARIO 8: Failed release is undone  [FULL]
  GIVEN: the tag was pushed but the GitHub release step failed
  WHEN:  ROLLBACK release runs
  THEN:  the remote tag no longer exists
  VALIDATES: ROLLBACK release

---

## Boundaries

- This OpSpec MUST NOT be used to loosen `specs/spec.md` or `specs/scenarios.md`.
- The executor MUST NOT deploy the game server to a public host. Version 0.1.0 has no accounts or rate limits (spec.md, Server.2).
- The executor MUST NOT push tags, create releases or delete remote tags without an approval above.
- Out of scope: hosting the game server, CI configuration and package publishing to npm. Add a stage for each when needed.
