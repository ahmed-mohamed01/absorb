/// Pass preloaded IDs only if they cover the series and can be ordered locally.
List<String> forkSeriesTileItemIds(
  List<String> ids,
  int numBooks,
  bool needsServerOrder,
) => !needsServerOrder && ids.length >= numBooks ? ids : const [];
