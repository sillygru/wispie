/// Orders notification-cover prefetch from the next queue item, wrapping at
/// the end. An invalid current index preserves the existing order.
List<T> orderForWarming<T>(List<T> items, int currentIndex) {
  if (currentIndex < 0 || currentIndex >= items.length) {
    return List<T>.of(items);
  }
  return [
    ...items.skip(currentIndex + 1),
    ...items.take(currentIndex + 1),
  ];
}
