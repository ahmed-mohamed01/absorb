import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../api_service.dart';
import '../bookorbit_notification_socket.dart';

enum StoryGuideEvent { changed, queueChanged }

Stream<StoryGuideEvent> watchStoryGuide(BookOrbitApiService api, int bookId) {
  final target = BookOrbitNotificationSocket.target(api.baseUrl);
  final options = io.OptionBuilder()
      .setTransports(['websocket'])
      .setPath(target.path)
      .enableForceNew()
      .disableAutoConnect()
      .setReconnectionAttempts(5)
      .setAuthFn((send) {
        api.freshAccessToken().then(
          (token) => send({'token': token}),
          onError: (_) => send({'token': ''}),
        );
      });
  if (api.customHeaders.isNotEmpty) options.setExtraHeaders(api.customHeaders);
  final socket = io.io('${target.origin}/story-guides', options.build());
  final stream = StreamController<StoryGuideEvent>(
    onListen: () {
      socket.connect();
    },
    onCancel: () {
      socket.dispose();
    },
  );
  void emit(StoryGuideEvent event) {
    if (stream.hasListener) stream.add(event);
  }

  socket.onConnect((_) {
    socket.emitWithAck(
      'story-guide:watch',
      bookId,
      ack: (data) {
        if (data == true) emit(StoryGuideEvent.changed);
      },
    );
  });
  socket.on('story-guide:changed', (data) {
    if (data is Map && data['bookId'] == bookId) emit(StoryGuideEvent.changed);
  });
  socket.on(
    'story-guide:queue-changed',
    (_) => emit(StoryGuideEvent.queueChanged),
  );
  return stream.stream;
}
