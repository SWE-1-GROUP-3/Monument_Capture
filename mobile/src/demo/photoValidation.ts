export const MAX_PHOTO_BYTES = 5 * 1024 * 1024;

export function checkPickedFile(asset: { mimeType?: string | null; fileSize?: number | null; uri: string }) {
  const type = asset.mimeType ?? (asset.uri.startsWith("data:") ? asset.uri.slice(5, asset.uri.indexOf(";")) : "");
  if (type !== "image/jpeg") throw new Error("Choose a JPEG (.jpg) photo of the monument.");
  if (asset.fileSize != null && asset.fileSize > MAX_PHOTO_BYTES) {
    throw new Error("That photo is too large. The maximum is 5 MB.");
  }
}
