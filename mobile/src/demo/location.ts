// Where the capture flow gets the player's position from.
// In "real" mode it asks the device (browser geolocation on web). In
// "simulated" mode it returns the position chosen in Demo tools, which is how
// the demo is run indoors. This is the demo stand-in for the design's
// injectable proximity service.

import { backendMode } from "../backend/config";
import * as Location from "expo-location";

import type { PlayerPosition } from "../features/capture/types";
import { getDemoState } from "./store";

export type PositionResult =
  | { ok: true; position: PlayerPosition; simulated: boolean }
  | { ok: false; code: "permission-denied" | "unavailable"; message: string };

const TIMEOUT_MS = 15_000;

export async function getCapturePosition(): Promise<PositionResult> {
  const setting = backendMode === "local" ? getDemoState().settings.location : { mode: "real" as const };
  const requestedAt = Date.now();
  if (setting.mode === "denied") {
    return { ok: false, code: "permission-denied", message: "Location permission is required before you can start a capture. Allow location for this site in your browser settings, then retry." };
  }
  if (setting.mode === "unavailable") {
    return { ok: false, code: "unavailable", message: "Your location is currently unavailable. Check location services and retry." };
  }
  if (setting.mode === "simulated") {
    return {
      ok: true,
      simulated: true,
      position: { latitude: setting.latitude, longitude: setting.longitude, accuracyMeters: setting.accuracyMeters, timestampMs: Date.now() },
    };
  }

  try {
    const permission = await Location.requestForegroundPermissionsAsync();
    if (permission.status !== "granted") {
      return { ok: false, code: "permission-denied", message: "Location permission is required before you can start a capture." };
    }
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      const location = await Promise.race([
        typeof navigator !== "undefined" && navigator.geolocation
          ? new Promise<Location.LocationObject>((resolve, reject) => navigator.geolocation.getCurrentPosition(
            (p) => resolve({ coords: p.coords, timestamp: p.timestamp }), reject,
            { enableHighAccuracy: true, maximumAge: 0, timeout: TIMEOUT_MS },
          ))
          : Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.High }),
        new Promise<never>((_resolve, reject) => {
          timer = setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS);
        }),
      ]);
      if (!Number.isFinite(location.timestamp) || location.timestamp < requestedAt - 2 * 60_000 || Math.floor(location.timestamp) > Date.now()) {
        return { ok: false, code: "unavailable", message: "That GPS reading is stale. Retry for a fresh location." };
      }
      return {
        ok: true,
        simulated: false,
        position: {
          latitude: location.coords.latitude,
          longitude: location.coords.longitude,
          accuracyMeters: location.coords.accuracy,
          timestampMs: Math.floor(location.timestamp),
        },
      };
    } finally {
      clearTimeout(timer);
    }
  } catch {
    return { ok: false, code: "unavailable", message: "Your location is currently unavailable. Check location services and retry." };
  }
}
