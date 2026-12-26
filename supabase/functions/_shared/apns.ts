// APNs payload builder, bounded retry backoff, and invalid-token classification.
// Discreet by default: never includes private chat body, private notes, or GPS coordinates.

export interface OutboxNotification {
  id: string;
  event_type: string;
  deep_link: string;
  discreet_title: string;
  discreet_body: string;
  attempt_count: number;
}

export interface APNsBuildResult {
  aps: {
    alert: { title: string; body: string };
    sound?: string;
    "mutable-content": number;
    "thread-id": string;
  };
  deep_link: string;
  event_type: string;
}

export function buildDiscreetApnsPayload(
  item: OutboxNotification,
  options: { muted?: boolean } = {}
): APNsBuildResult {
  const safeBody = item.discreet_body.length <= 120 ? item.discreet_body : "Bạn có cập nhật mới";
  return {
    aps: {
      alert: {
        title: item.discreet_title || "UsTwo",
        body: safeBody,
      },
      ...(options.muted ? {} : { sound: "default" }),
      "mutable-content": 1,
      "thread-id": `ustwo-${item.event_type}`,
    },
    deep_link: item.deep_link,
    event_type: item.event_type,
  };
}

export function shouldDeactivateApnsToken(httpStatus: number, apnsReason?: string): boolean {
  if (httpStatus === 410) return true;
  if (httpStatus === 400 && (apnsReason === "BadDeviceToken" || apnsReason === "Unregistered" || apnsReason === "DeviceTokenNotForTopic")) {
    return true;
  }
  return false;
}

export function computeBackoffSeconds(attemptCount: number): number {
  const clamped = Math.max(1, Math.min(attemptCount, 5));
  return Math.min(300, 10 * Math.pow(2, clamped - 1));
}
