import type { PhotoItem, TelegramConfig } from "./types";
import {
  SAMPLE_PHOTOS,
  deleteTelegramPhotos,
  fetchChannelPhotos,
  fetchChannelPhotosPage,
  fetchFullResolutionPhoto,
  getStoredConfig,
  logoutTelegram,
  requestTelegramCode,
  resetTelegramClient,
  saveStoredConfig,
  sendInstagramLinkToChannel,
  triggerChannelScan,
  verifyTelegramCode,
} from "./services/telegramClient";
import {
  clearPhotoCache,
  getAllRawRecordsFromDB,
  getCacheStats,
  getRawRecordFromDB,
  removePhotosFromCache,
  type StoredPhotoRecord,
} from "./services/photoStorage";

interface PhotoDTO {
  id: string;
  messageId: number;
  remoteUrl?: string;
  remoteThumbnailUrl?: string;
  author?: string;
  caption?: string;
  originalUrl?: string;
  groupedId?: string;
  timestamp: number;
  isCarousel: boolean;
  mediaType: "photo" | "video";
  duration?: number;
  platform: "instagram" | "twitter";
}

interface BridgeInvokePayload {
  requestId: string;
  method: string;
  params?: Record<string, any>;
}

const SINGLE_MESSAGE_MAX_BYTES = 1_500_000;
const CHUNK_SIZE_BYTES = 1_200_000;
const BASE64_CHAR_CHUNK = 32_768;

function getNativeHandler(): { postMessage: (body: any) => void } | null {
  if (typeof window === "undefined") return null;
  const webkit = (window as any).webkit;
  return webkit?.messageHandlers?.nativeBridge || null;
}

function postToNative(payload: Record<string, any>) {
  const handler = getNativeHandler();
  if (handler) {
    handler.postMessage(payload);
  }
}

function uint8ArrayToBase64(bytes: Uint8Array): string {
  const chunks: string[] = [];
  for (let i = 0; i < bytes.length; i += BASE64_CHAR_CHUNK) {
    const slice = bytes.subarray(i, Math.min(i + BASE64_CHAR_CHUNK, bytes.length));
    chunks.push(String.fromCharCode.apply(null, Array.from(slice)));
  }
  return btoa(chunks.join(""));
}

function sendBufferToNative(
  kind: "thumb" | "hd",
  messageId: number,
  ext: "jpg" | "mp4",
  data: ArrayBuffer | Uint8Array
) {
  const bytes = data instanceof Uint8Array ? data : new Uint8Array(data);
  if (bytes.byteLength === 0) return;

  if (bytes.byteLength <= SINGLE_MESSAGE_MAX_BYTES) {
    postToNative({
      type: "saveMedia",
      kind,
      messageId,
      ext,
      base64: uint8ArrayToBase64(bytes),
    });
    return;
  }

  postToNative({
    type: "saveMediaStart",
    kind,
    messageId,
    ext,
  });

  for (let offset = 0; offset < bytes.byteLength; offset += CHUNK_SIZE_BYTES) {
    const end = Math.min(offset + CHUNK_SIZE_BYTES, bytes.byteLength);
    const slice = bytes.subarray(offset, end);
    postToNative({
      type: "saveMediaChunk",
      kind,
      messageId,
      ext,
      base64: uint8ArrayToBase64(slice),
    });
  }

  postToNative({
    type: "saveMediaEnd",
    kind,
    messageId,
    ext,
  });
}

function rawRecordToDTO(rec: StoredPhotoRecord): PhotoDTO {
  const isTwitter =
    rec.platform === "twitter" ||
    Boolean(rec.originalUrl?.includes("twitter.com") || rec.originalUrl?.includes("x.com"));
  return {
    id: String(rec.id),
    messageId: rec.messageId,
    author: rec.author,
    caption: rec.caption,
    originalUrl: rec.originalUrl,
    groupedId: rec.groupedId,
    timestamp: rec.timestamp,
    isCarousel: Boolean(rec.isCarousel),
    mediaType: rec.mediaType === "video" ? "video" : "photo",
    duration: rec.duration,
    platform: isTwitter ? "twitter" : "instagram",
  };
}

function photoItemToDTO(item: PhotoItem): PhotoDTO {
  const isTwitter =
    item.platform === "twitter" ||
    Boolean(item.originalUrl?.includes("twitter.com") || item.originalUrl?.includes("x.com"));
  const remoteUrl =
    item.url && (item.url.startsWith("http://") || item.url.startsWith("https://"))
      ? item.url
      : undefined;
  const remoteThumbnailUrl =
    item.thumbnailUrl &&
    (item.thumbnailUrl.startsWith("http://") || item.thumbnailUrl.startsWith("https://"))
      ? item.thumbnailUrl
      : undefined;

  return {
    id: String(item.id),
    messageId: item.messageId,
    remoteUrl,
    remoteThumbnailUrl,
    author: item.author,
    caption: item.caption,
    originalUrl: item.originalUrl,
    groupedId: item.groupedId,
    timestamp: item.date instanceof Date ? item.date.getTime() : Number(item.date) || Date.now(),
    isCarousel: Boolean(item.isCarousel),
    mediaType: item.mediaType === "video" ? "video" : "photo",
    duration: item.duration,
    platform: isTwitter ? "twitter" : "instagram",
  };
}

function readFavorites(): string[] {
  try {
    const raw = localStorage.getItem("insta_favorites");
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.map((v) => String(v)) : [];
  } catch {
    return [];
  }
}

async function resolveConfig(params: Record<string, any> = {}): Promise<TelegramConfig> {
  const stored = getStoredConfig();
  const incoming = params.config as TelegramConfig | undefined;
  if (incoming && (incoming.apiId || incoming.apiHash)) {
    const changed =
      stored.apiId !== incoming.apiId ||
      stored.apiHash !== incoming.apiHash ||
      stored.sessionString !== incoming.sessionString;
    saveStoredConfig(incoming);
    localStorage.setItem("tg_api_id", incoming.apiId || "");
    localStorage.setItem("tg_api_hash", incoming.apiHash || "");
    localStorage.setItem("tg_phone", incoming.phoneNumber || "");
    if (changed) {
      await resetTelegramClient();
    }
    return incoming;
  }
  return stored;
}

async function handleMethod(method: string, params: Record<string, any> = {}): Promise<any> {
  switch (method) {
    case "bootstrap": {
      const existingThumbIds = new Set<number>(
        Array.isArray(params.existingThumbIds) ? params.existingThumbIds : []
      );
      const config = getStoredConfig();
      const favorites = readFavorites();
      const cacheStats = await getCacheStats();
      const rawRecords = await getAllRawRecordsFromDB();

      for (const rec of rawRecords) {
        if (!existingThumbIds.has(rec.messageId) && rec.thumbnailData) {
          sendBufferToNative("thumb", rec.messageId, "jpg", rec.thumbnailData);
        }
      }

      const photos: PhotoDTO[] =
        rawRecords.length === 0 && (!config.apiId || !config.apiHash)
          ? SAMPLE_PHOTOS.map(photoItemToDTO)
          : rawRecords.map(rawRecordToDTO);

      return { config, favorites, photos, cacheStats };
    }

    case "fetchChannelPhotos": {
      const limit = typeof params.limit === "number" ? params.limit : 80;
      const existingThumbIds = new Set<number>(
        Array.isArray(params.existingThumbIds) ? params.existingThumbIds : []
      );
      const config = await resolveConfig(params);
      const fetched = await fetchChannelPhotos(config, limit);

      if (!config.apiId || !config.apiHash) {
        return {
          photos: fetched.map(photoItemToDTO),
          cacheStats: await getCacheStats(),
        };
      }

      const rawRecords = await getAllRawRecordsFromDB();
      for (const rec of rawRecords) {
        if (!existingThumbIds.has(rec.messageId) && rec.thumbnailData) {
          sendBufferToNative("thumb", rec.messageId, "jpg", rec.thumbnailData);
        }
      }

      return {
        photos: rawRecords.map(rawRecordToDTO),
        cacheStats: await getCacheStats(),
      };
    }

    case "fetchChannelPhotosPage": {
      const limit = typeof params.limit === "number" ? params.limit : 100;
      const offsetId =
        typeof params.offsetId === "number" && params.offsetId > 0
          ? params.offsetId
          : undefined;
      const existingThumbIds = new Set<number>(
        Array.isArray(params.existingThumbIds) ? params.existingThumbIds : []
      );
      const config = await resolveConfig(params);
      const page = await fetchChannelPhotosPage(config, { limit, offsetId });

      if (!config.apiId || !config.apiHash) {
        return {
          photos: page.photos.map(photoItemToDTO),
          oldestMessageId: page.oldestMessageId,
          hasMore: page.hasMore,
          cacheStats: await getCacheStats(),
        };
      }

      const rawRecords = await getAllRawRecordsFromDB();
      for (const rec of rawRecords) {
        if (!existingThumbIds.has(rec.messageId) && rec.thumbnailData) {
          sendBufferToNative("thumb", rec.messageId, "jpg", rec.thumbnailData);
        }
      }

      return {
        photos: rawRecords.map(rawRecordToDTO),
        oldestMessageId: page.oldestMessageId,
        hasMore: page.hasMore,
        cacheStats: await getCacheStats(),
      };
    }

    case "fetchFullResolution": {
      const messageId = Number(params.messageId);
      const config = await resolveConfig(params);
      const url = await fetchFullResolutionPhoto(config, messageId);
      const rec = await getRawRecordFromDB(messageId);
      const ext: "jpg" | "mp4" = rec?.mediaType === "video" ? "mp4" : "jpg";

      if (rec?.hdData) {
        sendBufferToNative("hd", messageId, ext, rec.hdData);
        return { ok: true, ext };
      }

      if (url && (url.startsWith("http://") || url.startsWith("https://"))) {
        return { ok: true, remoteUrl: url, ext };
      }

      return { ok: false };
    }

    case "saveConfig": {
      const prev = getStoredConfig();
      const config = params.config as TelegramConfig;
      saveStoredConfig(config);
      localStorage.setItem("tg_api_id", config.apiId || "");
      localStorage.setItem("tg_api_hash", config.apiHash || "");
      localStorage.setItem("tg_phone", config.phoneNumber || "");
      if (
        prev.apiId !== config.apiId ||
        prev.apiHash !== config.apiHash ||
        prev.sessionString !== config.sessionString
      ) {
        await resetTelegramClient();
      }
      return { ok: true };
    }

    case "saveFavorites": {
      const favorites = Array.isArray(params.favorites) ? params.favorites : [];
      localStorage.setItem("insta_favorites", JSON.stringify(favorites.map(String)));
      return { ok: true };
    }

    case "requestTelegramCode": {
      const { apiId, apiHash, phoneNumber } = params;
      return await requestTelegramCode(String(apiId), String(apiHash), String(phoneNumber));
    }

    case "verifyTelegramCode": {
      const { phoneNumber, phoneCodeHash, code, password } = params;
      const sessionString = await verifyTelegramCode(
        String(phoneNumber),
        String(phoneCodeHash),
        String(code),
        password ? String(password) : undefined
      );
      return { sessionString };
    }

    case "logoutTelegram": {
      await logoutTelegram();
      return { ok: true };
    }

    case "sendMediaLink": {
      const config = await resolveConfig(params);
      await sendInstagramLinkToChannel(config, String(params.url || ""));
      return { ok: true };
    }

    case "triggerScan": {
      const limit = typeof params.limit === "number" ? params.limit : 20;
      const config = await resolveConfig(params);
      const ok = await triggerChannelScan(config, limit);
      return { ok };
    }

    case "deletePhotos": {
      const messageIds: number[] = Array.isArray(params.messageIds)
        ? params.messageIds.map(Number)
        : [];
      const config = await resolveConfig(params);
      await removePhotosFromCache(messageIds);
      await deleteTelegramPhotos(config, messageIds);
      return { ok: true, cacheStats: await getCacheStats() };
    }

    case "clearCache": {
      await clearPhotoCache();
      return { ok: true, cacheStats: { count: 0, sizeMB: "0" } };
    }

    case "getCacheStats": {
      return await getCacheStats();
    }

    default:
      throw new Error(`Unknown bridge method: ${method}`);
  }
}

export function initNativeBridge() {
  (window as any).__INSTA_BRIDGE__ = {
    invoke: async (payload: BridgeInvokePayload) => {
      const { requestId, method, params } = payload;
      try {
        const data = await handleMethod(method, params || {});
        postToNative({
          type: "response",
          requestId,
          ok: true,
          data,
        });
      } catch (err: any) {
        postToNative({
          type: "response",
          requestId,
          ok: false,
          error: err?.message || String(err),
        });
      }
    },
  };

  postToNative({ type: "ready" });
}
