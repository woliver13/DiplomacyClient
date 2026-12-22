import type { GamePhase, PhaseId } from "../types.js";

/** Functions.14: two phases have the same id only if they are the same phase. */
export function phaseId(phase: GamePhase): PhaseId {
  return `${phase.year}-${phase.season}-${phase.type}`;
}
