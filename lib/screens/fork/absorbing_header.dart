import 'package:flutter/material.dart';

import '../../widgets/absorbing_card.dart';

const kForkHeaderPill = true;

/// Read, download and queue actions for the card currently in view.
Widget forkAbsorbingHeaderPill(
  PageController pageController,
  List<Map<String, dynamic>> books,
  Map<String, GlobalKey<AbsorbingCardState>> cardKeys,
  String Function(Map<String, dynamic>) keyOf,
  VoidCallback onManageQueue,
) => AnimatedBuilder(
  animation: Listenable.merge([pageController, AbsorbingCardState.headerTick]),
  builder: (context, _) {
    final page = pageController.hasClients && pageController.positions.length == 1
        ? (pageController.page ?? pageController.initialPage.toDouble()).round()
        : pageController.initialPage;
    final book = books[page.clamp(0, books.length - 1)];
    final card = cardKeys[keyOf(book)]?.currentState;
    return card?.buildHeaderPill(context,
        onManageQueue: onManageQueue) ?? const SizedBox.shrink();
  },
);
