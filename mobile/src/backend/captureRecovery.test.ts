import type { SupabaseClient } from "@supabase/supabase-js";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { game, photoToJpegBlob } from "./game";
import { __setSupabaseForTests } from "./supabaseClient";
import { __setDemoStateForTests, demo, getDemoState } from "../demo/store";
import { createSeedState } from "../demo/seed";
import { getCapturePosition } from "../demo/location";
import { checkPickedFile, MAX_PHOTO_BYTES } from "../demo/photoValidation";

vi.mock("./config", () => ({ backendMode: "supabase", devToolsEnabled: false }));
vi.mock("../demo/location", () => ({ getCapturePosition: vi.fn() }));
const JPEG = "data:image/jpeg;base64,/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=";
const fix = () => ({ ok: true as const, simulated: false, position: { latitude: 40.7744, longitude: -73.9703, accuracyMeters: 8, timestampMs: Date.now() } });

function client() {
  let status = "in_progress";
  let stored = false;
  const query = { select: () => query, eq: () => query, maybeSingle: vi.fn(async () => ({ data: { status }, error: null })) };
  const upload = vi.fn(async () => { stored = true; return { error: null }; });
  const list = vi.fn(async () => ({ data: stored ? [{ name: "c1.jpg" }] : [], error: null }));
  const rpc = vi.fn(async (name: string) => {
    if (name === "submit_capture") { status = "pending"; return { data: { ok: true }, error: null }; }
    return { data: { server_now: new Date().toISOString(), monuments: [], my_captures: [] }, error: null };
  });
  __setSupabaseForTests({ from: () => query, storage: { from: () => ({ upload, list }) }, rpc } as unknown as SupabaseClient);
  return { upload, list, rpc, query, setStored: () => { stored = true; } };
}

beforeEach(() => {
  vi.clearAllMocks();
  vi.mocked(getCapturePosition).mockResolvedValue(fix());
  __setDemoStateForTests({ ...createSeedState(Date.now()), sessionUserId: "player", captures: [], monuments: [] });
  demo.saveCapturePhoto("c1", JPEG);
});
afterEach(() => __setSupabaseForTests(null));

describe("recoverable submissions", () => {
  it("shares concurrent attempts, obtains fresh GPS after upload, and sends its timestamp", async () => {
    const c = client();
    const first = game.submitCapture("c1", JPEG);
    const second = game.submitCapture("c1", JPEG);
    expect(first).toBe(second);
    expect(await first).toEqual({ ok: true });
    expect(c.upload).toHaveBeenCalledTimes(1);
    expect(getCapturePosition).toHaveBeenCalledTimes(1);
    expect(c.upload.mock.invocationCallOrder[0]).toBeLessThan(vi.mocked(getCapturePosition).mock.invocationCallOrder[0]!);
    expect(c.rpc).toHaveBeenCalledWith("submit_capture", expect.objectContaining({ p_position_at: expect.any(String) }));
  });

  it("keeps the photo on upload failure and retries without creating a capture", async () => {
    const c = client();
    c.upload.mockRejectedValueOnce(new TypeError("Failed to fetch"));
    expect((await game.submitCapture("c1", JPEG)).ok).toBe(false);
    expect(getDemoState().capturePhotos?.[0]?.uri).toBe(JPEG);
    expect(await game.submitCapture("c1", JPEG)).toEqual({ ok: true });
    expect(c.rpc.mock.calls.filter(([name]) => name === "submit_capture")).toHaveLength(1);
    expect(c.rpc.mock.calls.some(([name]) => name === "start_capture")).toBe(false);
  });

  it("reconciles a lost submit response and does not upload or submit twice", async () => {
    const c = client();
    c.rpc.mockImplementationOnce(async () => { throw new TypeError("Failed to fetch"); });
    expect((await game.submitCapture("c1", JPEG)).ok).toBe(false);
    expect(getDemoState().capturePhotos?.[0]).toMatchObject({ uri: JPEG, uploaded: true });
    c.query.maybeSingle.mockResolvedValue({ data: { status: "pending" }, error: null });
    expect(await game.submitCapture("c1", JPEG)).toEqual({ ok: true });
    expect(c.upload).toHaveBeenCalledTimes(1);
    expect(c.rpc.mock.calls.filter(([name]) => name === "submit_capture")).toHaveLength(1);
  });

  it("does not re-upload an existing immutable photo after refreshing the page", async () => {
    const c = client(); c.setStored();
    expect(await game.submitCapture("c1", JPEG)).toEqual({ ok: true });
    expect(c.upload).not.toHaveBeenCalled();
  });

  it.each(["permission-denied", "unavailable"] as const)("keeps the photo after %s, then retries GPS without another upload", async (code) => {
    const c = client();
    vi.mocked(getCapturePosition).mockResolvedValueOnce({ ok: false, code, message: "Retry location" });
    expect((await game.submitCapture("c1", JPEG)).ok).toBe(false);
    expect(getDemoState().capturePhotos?.[0]?.uri).toBe(JPEG);
    expect(await game.submitCapture("c1", JPEG)).toEqual({ ok: true });
    expect(c.upload).toHaveBeenCalledTimes(1);
  });

  it("does not submit under a different account after awaiting GPS", async () => {
    const c = client();
    vi.mocked(getCapturePosition).mockImplementationOnce(async () => {
      demo.signInAs({ id: "other", name: "Other", email: "o@test.dev", role: "player" });
      return fix();
    });
    expect((await game.submitCapture("c1", JPEG)).ok).toBe(false);
    expect(c.rpc).not.toHaveBeenCalled();
    expect(getDemoState().capturePhotos?.find((p) => p.captureId === "c1")?.playerId).toBe("player");
  });

  it("does not claim success for a malformed RPC response", async () => {
    const c = client(); c.rpc.mockResolvedValueOnce({ data: null, error: null } as never);
    expect((await game.submitCapture("c1", JPEG)).ok).toBe(false);
    expect(getDemoState().capturePhotos?.[0]?.uri).toBe(JPEG);
  });
});

describe("JPEG / 5 MB", () => {
  it("accepts a valid JPEG below the limit", async () => {
    expect((await photoToJpegBlob(JPEG)).type).toBe("image/jpeg");
    expect(() => checkPickedFile({ uri: "photo.jpg", mimeType: "image/jpeg", fileSize: MAX_PHOTO_BYTES })).not.toThrow();
  });
  it.each(["image/png", "image/heic", "text/plain"])("rejects %s", (mimeType) => {
    expect(() => checkPickedFile({ uri: "photo", mimeType, fileSize: 100 })).toThrow(/JPEG/);
  });
  it("rejects files over 5 MB before conversion", () => {
    expect(() => checkPickedFile({ uri: "photo.jpg", mimeType: "image/jpeg", fileSize: MAX_PHOTO_BYTES + 1 })).toThrow(/5 MB/);
  });
  it("also enforces size and JPEG bytes on the actual upload blob", async () => {
    await expect(photoToJpegBlob("data:image/jpeg;base64,aGVsbG8=")).rejects.toThrow(/JPEG/);
    const originalFetch = globalThis.fetch;
    globalThis.fetch = vi.fn(async () => ({ ok: true, blob: async () => ({ type: "image/jpeg", size: MAX_PHOTO_BYTES + 1 }) }) as Response);
    try { await expect(photoToJpegBlob("blob:test")).rejects.toThrow(/5 MB/); }
    finally { globalThis.fetch = originalFetch; }
  });
});
