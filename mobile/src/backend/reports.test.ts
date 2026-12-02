import type { SupabaseClient } from "@supabase/supabase-js";
import { afterEach, describe, expect, it, vi } from "vitest";

import {
  defaultApprovedVisitRange,
  fetchApprovedVisitReport,
  fetchHoldTimeLeaderboard,
  newYorkDate,
  parseApprovedVisitReport,
  parseHoldTimeLeaderboard,
} from "./reports";
import { __setSupabaseForTests } from "./supabaseClient";

vi.mock("./config", () => ({
  backendMode: "supabase",
  devToolsEnabled: false,
  supabaseUrl: "https://example.supabase.co",
  supabasePublishableKey: "sb_publishable_test",
}));

afterEach(() => __setSupabaseForTests(null));

function fakeRpc(replies: Record<string, unknown>) {
  const rpc = vi.fn(async (name: string) => ({ data: replies[name], error: null }));
  __setSupabaseForTests({ rpc } as unknown as SupabaseClient);
  return rpc;
}

it("uses New York calendar dates across the DST boundary", () => {
  expect(newYorkDate(Date.parse("2026-03-08T04:30:00Z"))).toBe("2026-03-07");
  expect(newYorkDate(Date.parse("2026-03-08T07:30:00Z"))).toBe("2026-03-08");
  expect(defaultApprovedVisitRange(Date.parse("2026-12-01T23:00:00Z"))).toEqual({
    startDate: "2026-11-02",
    endDate: "2026-12-01",
  });
});

it("loads and validates the approved-visit report", async () => {
  const reply = {
    ok: true,
    timezone: "America/New_York",
    start_date: "2026-11-01",
    end_date: "2026-11-30",
    generated_at: "2026-12-01T22:00:00Z",
    rows: [{ monument_id: "m1", monument_name: "Arch", active: true, approved_count: 2 }],
  };
  const rpc = fakeRpc({ get_approved_visit_report: reply });
  await expect(fetchApprovedVisitReport({ monumentId: "m1", startDate: "2026-11-01", endDate: "2026-11-30" }))
    .resolves.toEqual({ ok: true, data: parseApprovedVisitReport(reply) });
  expect(rpc).toHaveBeenCalledWith("get_approved_visit_report", {
    p_monument_id: "m1",
    p_start_date: "2026-11-01",
    p_end_date: "2026-11-30",
  });
});

it("rejects malformed report data instead of rendering it", async () => {
  fakeRpc({ get_approved_visit_report: { ok: true, timezone: "UTC", rows: [] } });
  const result = await fetchApprovedVisitReport({ monumentId: null, startDate: "2026-11-01", endDate: "2026-11-30" });
  expect(result).toMatchObject({ ok: false, message: expect.stringContaining("invalid") });
});

it("loads a ranked top-ten leaderboard", async () => {
  const reply = {
    ok: true,
    as_of: "2026-12-01T22:00:00Z",
    entries: [
      { rank: 1, player_id: "p1", display_name: "Alex", total_hold_seconds: 7200 },
      { rank: 2, player_id: "p2", display_name: "Sam", total_hold_seconds: 1800 },
    ],
  };
  const rpc = fakeRpc({ get_hold_time_leaderboard: reply });
  await expect(fetchHoldTimeLeaderboard()).resolves.toEqual({ ok: true, data: parseHoldTimeLeaderboard(reply) });
  expect(rpc).toHaveBeenCalledWith("get_hold_time_leaderboard");
});

it("rejects a leaderboard with forged or duplicate ranks", () => {
  expect(() => parseHoldTimeLeaderboard({
    ok: true,
    as_of: "2026-12-01T22:00:00Z",
    entries: [{ rank: 2, player_id: "p1", display_name: "Alex", total_hold_seconds: 1 }],
  })).toThrow(/invalid/);
});
