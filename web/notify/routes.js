"use strict";
const NotifyRoutes = (() => {
  const id = "[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}";
  const patterns = [
    /^ustwo:\/\/(?:home|map|daily-question|fun)$/,
    /^ustwo:\/\/chat$/,
    new RegExp("^ustwo://chat\\?messageId=" + id + "$", "i"),
    new RegExp("^ustwo://moment/" + id + "(?:\\?source=notification)?$", "i"),
    new RegExp("^ustwo://letter/" + id + "$", "i"),
    new RegExp("^ustwo://calendar/" + id + "$", "i"),
  ];
  const titles = Object.freeze({
    message: "Bạn có tin nhắn mới", moment: "Có khoảnh khắc mới", letter_due: "Có một lá thư đã đến giờ mở",
    place_event: "Có cập nhật địa điểm quen thuộc", anniversary: "Bạn có lịch hẹn sắp tới",
    duo_invite: "Bạn có lời mời mới", game_turn: "Bạn có lời mời mới", test: "UsTwo Notify đã nhận thông báo thử",
  });
  function destination(value) {
    if (typeof value !== "string" || !patterns.some((pattern) => pattern.test(value))) return "ustwo://home";
    return value.startsWith("ustwo://moment/") && !value.includes("?") ? value + "?source=notification" : value;
  }
  function title(kind) { return Object.hasOwn(titles, kind) ? titles[kind] : "Bạn có cập nhật mới"; }
  return { destination, title };
})();
