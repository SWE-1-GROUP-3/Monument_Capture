import { afterEach, expect, it, vi } from "vitest";
import { createSeedState } from "./seed";
vi.mock("../backend/config", () => ({ backendMode: "supabase", devToolsEnabled: false }));
vi.mock("./storage", () => import("./storage.web"));
afterEach(() => { window.localStorage.clear(); vi.resetModules(); });
it("retains a selected photo through refresh and only restores it to its owner", async () => {
  let store = await import("./store");
  store.__setDemoStateForTests({ ...createSeedState(Date.now()), sessionUserId: "a", captures: [] });
  store.demo.saveCapturePhoto("server-draft", "data:image/jpeg;base64,photo");
  vi.resetModules();
  store = await import("./store");
  expect(store.getDemoState().sessionUserId).toBeNull();
  store.demo.signInAs({ id: "b", name: "B", email: "b@test.dev", role: "player" });
  store.demo.saveCapturePhoto("late-picker", "private-photo", false, "a");
  expect(store.getDemoState().capturePhotos?.find((p) => p.playerId === store.getDemoState().sessionUserId)).toBeUndefined();
  store.demo.logout();
  store.demo.signInAs({ id: "a", name: "A", email: "a@test.dev", role: "player" });
  expect(store.getDemoState().capturePhotos?.find((p) => p.playerId === store.getDemoState().sessionUserId)?.uri).toBe("data:image/jpeg;base64,photo");
});
