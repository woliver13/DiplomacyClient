// Core domain types. See specs/spec.md, DataModel.

export const POWERS = ["austria", "england", "france", "germany", "italy", "russia", "turkey"] as const;
export type Power = (typeof POWERS)[number];

export type UnitType = "army" | "fleet";
export type Season = "spring" | "fall";
export type PhaseType = "movement" | "retreat" | "build";

export interface GamePhase {
  year: number;
  season: Season;
  type: PhaseType;
}

/** "{year}-{season}-{type}", e.g. "1901-spring-movement". */
export type PhaseId = string;
