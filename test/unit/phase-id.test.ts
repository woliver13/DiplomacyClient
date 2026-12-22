import { describe, expect, it } from "vitest";
import { phaseId } from "../../src/hub/view.js";

describe("phaseId", () => {
  it("test_phaseId_formats_year_season_type", () => {
    expect(phaseId({ year: 1901, season: "spring", type: "movement" })).toBe("1901-spring-movement");
  });

  it("test_phaseId_differs_for_different_phases", () => {
    const a = phaseId({ year: 1901, season: "fall", type: "movement" });
    const b = phaseId({ year: 1901, season: "fall", type: "retreat" });
    expect(a).not.toBe(b);
  });
});
