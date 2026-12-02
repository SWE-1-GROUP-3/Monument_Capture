import { backendMode } from "./config";
import { getSupabase } from "./supabaseClient";
import { getDemoState } from "../demo/store";
import { getHoldIntervals } from "../demo/selectors";

export const REPORT_TIME_ZONE = "America/New_York";

export type ApprovedVisitReportRow = {
  monumentId: string;
  monumentName: string;
  active: boolean;
  approvedCount: number;
};

export type ApprovedVisitReport = {
  startDate: string;
  endDate: string;
  timeZone: typeof REPORT_TIME_ZONE;
  generatedAt: string;
  rows: ApprovedVisitReportRow[];
};

export type HoldTimeLeaderboardEntry = {
  rank: number;
  playerId: string;
  displayName: string;
  totalHoldSeconds: number;
};

export type HoldTimeLeaderboard = {
  asOf: string;
  entries: HoldTimeLeaderboardEntry[];
};

export type ReportResult<T> = { ok: true; data: T } | { ok: false; message: string };

type ApprovedVisitWire = {
  ok: true;
  timezone: string;
  start_date: string;
  end_date: string;
  generated_at: string;
  rows: Array<{
    monument_id: string;
    monument_name: string;
    active: boolean;
    approved_count: number;
  }>;
};

type LeaderboardWire = {
  ok: true;
  as_of: string;
  entries: Array<{
    rank: number;
    player_id: string;
    display_name: string;
    total_hold_seconds: number;
  }>;
};

type RefusalWire = { ok: false; code?: string };

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function validDate(value: unknown): value is string {
  if (typeof value !== "string" || !DATE_RE.test(value)) return false;
  const [year, month, day] = value.split("-").map(Number);
  const parsed = new Date(Date.UTC(year!, month! - 1, day!));
  return parsed.getUTCFullYear() === year && parsed.getUTCMonth() === month! - 1 && parsed.getUTCDate() === day;
}

function validIso(value: unknown): value is string {
  return typeof value === "string" && Number.isFinite(Date.parse(value));
}

function nonNegativeInteger(value: unknown): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= 0;
}

export function parseApprovedVisitReport(value: unknown): ApprovedVisitReport {
  const v = value as Partial<ApprovedVisitWire> | null;
  if (!v || v.ok !== true || v.timezone !== REPORT_TIME_ZONE || !validDate(v.start_date) ||
      !validDate(v.end_date) || !validIso(v.generated_at) || !Array.isArray(v.rows)) {
    throw new Error("The server returned an invalid approved-visit report.");
  }
  const rows = v.rows.map((row) => {
    if (!row || typeof row.monument_id !== "string" || typeof row.monument_name !== "string" ||
        typeof row.active !== "boolean" || !nonNegativeInteger(row.approved_count)) {
      throw new Error("The server returned an invalid approved-visit report.");
    }
    return {
      monumentId: row.monument_id,
      monumentName: row.monument_name,
      active: row.active,
      approvedCount: row.approved_count,
    };
  });
  return {
    startDate: v.start_date,
    endDate: v.end_date,
    timeZone: REPORT_TIME_ZONE,
    generatedAt: v.generated_at,
    rows,
  };
}

export function parseHoldTimeLeaderboard(value: unknown): HoldTimeLeaderboard {
  const v = value as Partial<LeaderboardWire> | null;
  if (!v || v.ok !== true || !validIso(v.as_of) || !Array.isArray(v.entries)) {
    throw new Error("The server returned an invalid hold-time leaderboard.");
  }
  const entries = v.entries.map((entry, index) => {
    if (!entry || entry.rank !== index + 1 || typeof entry.player_id !== "string" ||
        typeof entry.display_name !== "string" || !nonNegativeInteger(entry.total_hold_seconds)) {
      throw new Error("The server returned an invalid hold-time leaderboard.");
    }
    return {
      rank: entry.rank,
      playerId: entry.player_id,
      displayName: entry.display_name,
      totalHoldSeconds: entry.total_hold_seconds,
    };
  });
  return { asOf: v.as_of, entries };
}

function refusalMessage(value: unknown, fallback: string): string {
  const code = (value as RefusalWire | null)?.code;
  if (code === "not_a_moderator") return "Only moderators can view the approved-visit report.";
  if (code === "bad_date_range") return "Choose a start date on or before the end date.";
  if (code === "date_range_too_large") return "Choose a date range of one year or less.";
  if (code === "monument_not_found") return "That monument no longer exists.";
  return fallback;
}

function networkMessage(error: unknown, fallback: string): string {
  const message = error instanceof Error ? error.message : String(error);
  if (/failed to fetch|network|load failed/i.test(message)) return "Can't reach the server. Check your connection and try again.";
  if (/function .* does not exist|could not find the function|schema cache/i.test(message)) {
    return "This report is not available on the server yet. Apply the latest database migrations and try again.";
  }
  return message || fallback;
}

/** Calendar date for an instant in New York, independent of the viewer's time zone. */
export function newYorkDate(timestampMs: number): string {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: REPORT_TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date(timestampMs));
  const part = (type: Intl.DateTimeFormatPartTypes) => parts.find((p) => p.type === type)?.value ?? "";
  return `${part("year")}-${part("month")}-${part("day")}`;
}

/** Last 30 New York calendar days, including today. */
export function defaultApprovedVisitRange(now = Date.now()): { startDate: string; endDate: string } {
  const endDate = newYorkDate(now);
  const noonUtc = Date.UTC(Number(endDate.slice(0, 4)), Number(endDate.slice(5, 7)) - 1, Number(endDate.slice(8, 10)), 12);
  return { startDate: newYorkDate(noonUtc - 29 * 86_400_000), endDate };
}

function localApprovedVisitReport(monumentId: string | null, startDate: string, endDate: string): ReportResult<ApprovedVisitReport> {
  const state = getDemoState();
  const user = state.users.find((u) => u.id === state.sessionUserId);
  if (user?.role !== "moderator") return { ok: false, message: "Only moderators can view the approved-visit report." };
  if (!validDate(startDate) || !validDate(endDate) || startDate > endDate) {
    return { ok: false, message: "Choose a start date on or before the end date." };
  }
  const monuments = state.monuments.filter((m) => monumentId === null || m.id === monumentId);
  if (monumentId !== null && monuments.length === 0) return { ok: false, message: "That monument no longer exists." };
  const rows = monuments
    .map((monument) => ({
      monumentId: monument.id,
      monumentName: monument.name,
      active: monument.active,
      approvedCount: state.captures.filter((capture) =>
        capture.monumentId === monument.id && capture.status === "approved" && capture.submittedAt !== null &&
        newYorkDate(capture.submittedAt) >= startDate && newYorkDate(capture.submittedAt) <= endDate).length,
    }))
    .sort((a, b) => a.monumentName.localeCompare(b.monumentName));
  return {
    ok: true,
    data: { startDate, endDate, timeZone: REPORT_TIME_ZONE, generatedAt: new Date().toISOString(), rows },
  };
}

function localHoldTimeLeaderboard(): ReportResult<HoldTimeLeaderboard> {
  const state = getDemoState();
  if (!state.sessionUserId) return { ok: false, message: "Sign in to view the leaderboard." };
  const now = Date.now();
  const entries = state.users
    .filter((user) => user.role === "player")
    .map((user) => ({
      playerId: user.id,
      displayName: user.name,
      totalHoldSeconds: Math.floor(getHoldIntervals(state, user.id, now).reduce((sum, hold) => sum + Math.max(0, hold.end - hold.start), 0) / 1000),
    }))
    .filter((entry) => entry.totalHoldSeconds > 0)
    .sort((a, b) => b.totalHoldSeconds - a.totalHoldSeconds || a.displayName.localeCompare(b.displayName) || a.playerId.localeCompare(b.playerId))
    .slice(0, 10)
    .map((entry, index) => ({ rank: index + 1, ...entry }));
  return { ok: true, data: { asOf: new Date(now).toISOString(), entries } };
}

export async function fetchApprovedVisitReport(input: {
  monumentId: string | null;
  startDate: string;
  endDate: string;
}): Promise<ReportResult<ApprovedVisitReport>> {
  if (!validDate(input.startDate) || !validDate(input.endDate) || input.startDate > input.endDate) {
    return { ok: false, message: "Choose a start date on or before the end date." };
  }
  if (backendMode === "local") return localApprovedVisitReport(input.monumentId, input.startDate, input.endDate);
  try {
    const { data, error } = await getSupabase().rpc("get_approved_visit_report", {
      p_monument_id: input.monumentId,
      p_start_date: input.startDate,
      p_end_date: input.endDate,
    });
    if (error) throw new Error(error.message);
    if ((data as RefusalWire | null)?.ok === false) return { ok: false, message: refusalMessage(data, "The report could not be loaded.") };
    return { ok: true, data: parseApprovedVisitReport(data) };
  } catch (error) {
    return { ok: false, message: networkMessage(error, "The report could not be loaded.") };
  }
}

export async function fetchHoldTimeLeaderboard(): Promise<ReportResult<HoldTimeLeaderboard>> {
  if (backendMode === "local") return localHoldTimeLeaderboard();
  try {
    const { data, error } = await getSupabase().rpc("get_hold_time_leaderboard");
    if (error) throw new Error(error.message);
    if ((data as RefusalWire | null)?.ok === false) return { ok: false, message: "Sign in to view the leaderboard." };
    return { ok: true, data: parseHoldTimeLeaderboard(data) };
  } catch (error) {
    return { ok: false, message: networkMessage(error, "The leaderboard could not be loaded.") };
  }
}
