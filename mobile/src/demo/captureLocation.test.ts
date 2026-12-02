import * as Location from "expo-location";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { getCapturePosition } from "./location";
import { __setDemoStateForTests, demo } from "./store";
import { createSeedState } from "./seed";
vi.mock("../backend/config", () => ({ backendMode: "supabase", devToolsEnabled: false }));
vi.mock("expo-location", () => ({ requestForegroundPermissionsAsync: vi.fn(), getCurrentPositionAsync: vi.fn(), Accuracy: { High: 6 } }));
beforeEach(() => {
  vi.resetAllMocks();
  __setDemoStateForTests(createSeedState(Date.now()));
  Object.defineProperty(navigator, "geolocation", { configurable: true, value: undefined });
  vi.mocked(Location.requestForegroundPermissionsAsync).mockResolvedValue({ status: "granted" } as never);
});
afterEach(() => { vi.useRealTimers(); });

describe("fresh GPS acquisition", () => {
  it("explicitly disallows browser cached fixes and keeps the fix timestamp", async () => {
    const geo = vi.fn((ok: PositionCallback) => ok({ coords: { latitude: 40.7, longitude: -73.9, accuracy: 8 }, timestamp: Date.now() } as GeolocationPosition));
    Object.defineProperty(navigator, "geolocation", { configurable: true, value: { getCurrentPosition: geo } });
    expect(await getCapturePosition()).toMatchObject({ ok: true, simulated: false, position: { timestampMs: expect.any(Number) } });
    expect(geo).toHaveBeenCalledWith(expect.any(Function), expect.any(Function), { enableHighAccuracy: true, maximumAge: 0, timeout: 15000 });
  });
  it("rejects a native GPS fix more than 2 minutes old", async () => {
    vi.mocked(Location.getCurrentPositionAsync).mockResolvedValue({ coords: { latitude: 40.7, longitude: -73.9, accuracy: 8 }, timestamp: Date.now() - 3 * 60_000 } as never);
    expect(await getCapturePosition()).toMatchObject({ ok: false, message: expect.stringContaining("stale") });
  });
  it("accepts a fix stamped shortly before the request (e.g. a Chrome Sensors override)", async () => {
    vi.mocked(Location.getCurrentPositionAsync).mockResolvedValue({ coords: { latitude: 40.7, longitude: -73.9, accuracy: 8 }, timestamp: Date.now() - 60_000 } as never);
    expect(await getCapturePosition()).toMatchObject({ ok: true, simulated: false });
  });
  it("handles permission denial without requesting a position", async () => {
    vi.mocked(Location.requestForegroundPermissionsAsync).mockResolvedValue({ status: "denied" } as never);
    expect(await getCapturePosition()).toMatchObject({ ok: false, code: "permission-denied" });
    expect(Location.getCurrentPositionAsync).not.toHaveBeenCalled();
  });
  it("times out and allows a later retry without a late response overriding it", async () => {
    vi.useFakeTimers();
    let finish!: (p: never) => void;
    vi.mocked(Location.getCurrentPositionAsync).mockImplementationOnce(() => new Promise((resolve) => { finish = resolve; }));
    const pending = getCapturePosition();
    await vi.advanceTimersByTimeAsync(15000);
    expect(await pending).toMatchObject({ ok: false, code: "unavailable" });
    vi.mocked(Location.getCurrentPositionAsync).mockImplementationOnce(async () => ({ timestamp: Date.now(), coords: { latitude: 40.7, longitude: -73.9, accuracy: 8 } }) as never);
    expect(await getCapturePosition()).toMatchObject({ ok: true });
    finish({ timestamp: Date.now(), coords: { latitude: 0, longitude: 0, accuracy: 8 } } as never);
  });
  it("does not accept demo location overrides in Supabase mode", async () => {
    demo.setLocation({ mode: "simulated", latitude: 0, longitude: 0, accuracyMeters: 8, label: "bypass" });
    vi.mocked(Location.getCurrentPositionAsync).mockImplementationOnce(async () => ({ timestamp: Date.now(), coords: { latitude: 40.7, longitude: -73.9, accuracy: 8 } }) as never);
    expect(await getCapturePosition()).toMatchObject({ ok: true, simulated: false, position: { latitude: 40.7 } });
  });
});
