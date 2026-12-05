import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:amicus/features/rooms/rooms_repository.dart';
import 'package:amicus/shared/signed_url_cache.dart';

class _Realtime implements RealtimeChannel {
  void Function(RealtimeSubscribeStatus, Object?)? statusChanged;
  void Function(Object?)? systemEvent;
  bool connected = false;
  bool unsubscribed = false;
  ChannelResponse nextAck = ChannelResponse.ok;
  final List<Object> presenceWrites = [];
  final changes = <PostgresChangeEvent, void Function(PostgresChangePayload)>{};
  String? table;
  PostgresChangeFilter? filter;

  @override
  bool get canPush => connected;

  @override
  RealtimeChannel onPresenceSync(
    void Function(RealtimePresenceSyncPayload) callback,
  ) => this;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload) callback,
  }) {
    this.table = table;
    this.filter = filter;
    changes[event] = callback;
    return this;
  }

  @override
  RealtimeChannel onSystemEvents(void Function(Object?) callback) {
    systemEvent = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    statusChanged = callback;
    return this;
  }

  @override
  Future<ChannelResponse> track(
    Map<String, dynamic> payload, [
    Map<String, dynamic> opts = const {},
  ]) async {
    presenceWrites.add(payload['typing'] as bool);
    final response = nextAck;
    nextAck = ChannelResponse.ok;
    return response;
  }

  @override
  Future<ChannelResponse> untrack([
    Map<String, dynamic> opts = const {},
  ]) async {
    presenceWrites.add('untrack');
    return ChannelResponse.ok;
  }

  @override
  Future<String> unsubscribe([Duration? timeout]) async {
    unsubscribed = true;
    return 'ok';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RealtimeSupabase implements SupabaseClient {
  _RealtimeSupabase(this.testChannel, {this.visibility});

  final RealtimeChannel testChannel;
  final RealtimeChannel? visibility;

  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) => name.startsWith('room_message_visibility:')
      ? visibility ?? testChannel
      : testChannel;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Room _room({
  String? name,
  bool isDirect = false,
  List<RoomMember> members = const [],
}) => Room(
  id: 'room-1',
  name: name,
  isDirect: isDirect,
  ownerId: 'me',
  createdAt: DateTime.utc(2026, 8, 26),
  members: members,
);

const _me = RoomMember(userId: 'me', name: 'Тимофей');
const _anya = RoomMember(userId: 'anya', name: 'Аня');
const _boris = RoomMember(userId: 'boris', name: 'Борис');

void main() {
  testWidgets(
    'presence sends current state after joining and retries a lost ack',
    (tester) async {
      final realtime = _Realtime();
      final repo = RoomsRepository(
        _RealtimeSupabase(realtime),
        SignedUrlCache(),
      );
      var typing = true;
      final handle = repo.subscribeToPresence(
        roomId: 'room',
        userId: 'me',
        active: true,
        onChange: (_, _) {},
        onSubscribed: () => typing,
      );
      handle.setTyping(true);
      expect(realtime.presenceWrites, isEmpty);
      realtime.connected = true;
      realtime.statusChanged!(RealtimeSubscribeStatus.subscribed, null);
      expect(realtime.presenceWrites, [true]);
      realtime.nextAck = ChannelResponse.timedOut;
      typing = false;
      handle.setTyping(false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(realtime.presenceWrites, [true, false, false]);
      handle.setActive(false);
      handle.setActive(true);
      expect(realtime.presenceWrites, [true, false, false, 'untrack', false]);
      handle.unsubscribe();
    },
  );

  test('channel readiness follows database replication, not Phoenix join', () {
    final realtime = _Realtime();
    final visibility = _Realtime();
    final repo = RoomsRepository(
      _RealtimeSupabase(realtime, visibility: visibility),
      SignedUrlCache(),
    );
    var snapshots = 0;
    final unsubscribe = repo.subscribeToMessages(
      roomId: 'room',
      onInsert: (_) {},
      onUpdate: (_) {},
      onReady: () => snapshots++,
    );
    realtime.statusChanged?.call(RealtimeSubscribeStatus.subscribed, null);
    realtime.systemEvent!({'extension': 'system', 'status': 'ok'});
    realtime.systemEvent!({'extension': 'postgres_changes', 'status': 'error'});
    expect(snapshots, 0);
    for (var i = 0; i < 2; i++) {
      realtime.systemEvent!({'extension': 'postgres_changes', 'status': 'ok'});
    }
    expect(snapshots, 2);
    unsubscribe();
  });

  test('room visibility changes refresh without a message update', () {
    final messages = _Realtime();
    final visibility = _Realtime();
    final repo = RoomsRepository(
      _RealtimeSupabase(messages, visibility: visibility),
      SignedUrlCache(),
    );
    var snapshots = 0;
    final unsubscribe = repo.subscribeToMessages(
      roomId: 'room',
      onInsert: (_) => fail('A visibility change is not a new message'),
      onUpdate: (_) => fail('A visibility change does not include the message'),
      onReady: () => snapshots++,
    );

    expect(visibility.table, 'room_message_visibility_changes');
    expect(visibility.filter?.column, 'room_id');
    expect(visibility.filter?.value, 'room');
    for (final event in [
      PostgresChangeEvent.insert,
      PostgresChangeEvent.update,
    ]) {
      visibility.changes[event]!(
        PostgresChangePayload(
          schema: 'public',
          table: visibility.table!,
          commitTimestamp: DateTime.utc(2026, 12, 5),
          eventType: event,
          newRecord: const {'room_id': 'room'},
          oldRecord: const {},
          errors: null,
        ),
      );
    }
    expect(snapshots, 2);
    unsubscribe();
    expect(messages.unsubscribed, isTrue);
    expect(visibility.unsubscribed, isTrue);
  });

  group('roomDisplayName', () {
    test('a two-person room is named after the other person', () {
      final room = _room(isDirect: true, members: const [_me, _anya]);

      expect(roomDisplayName(room, 'me', fallback: 'Room'), 'Аня');
    });

    test('and the same room reads as my name to the other side', () {
      final room = _room(isDirect: true, members: const [_me, _anya]);

      expect(roomDisplayName(room, 'anya', fallback: 'Room'), 'Тимофей');
    });

    test('an unnamed group lists everyone but the viewer', () {
      final room = _room(members: const [_me, _anya, _boris]);

      expect(roomDisplayName(room, 'me', fallback: 'Room'), 'Аня, Борис');
    });

    test('a named room keeps its name for everyone', () {
      final room = _room(name: 'Дача', members: const [_me, _anya, _boris]);

      expect(roomDisplayName(room, 'me', fallback: 'Room'), 'Дача');
      expect(roomDisplayName(room, 'anya', fallback: 'Room'), 'Дача');
    });

    test('falls back when the viewer is the only one left', () {
      // A group can sit at one member between someone leaving and the list
      // being refetched; an empty title would be worse than a generic one.
      final room = _room(members: const [_me]);

      expect(roomDisplayName(room, 'me', fallback: 'Комната'), 'Комната');
    });

    test('an empty stored name is treated as no name at all', () {
      final room = _room(name: '', members: const [_me, _anya]);

      expect(roomDisplayName(room, 'me', fallback: 'Room'), 'Аня');
    });
  });

  group('editing (IMM-208)', () {
    RoomMessage message({
      String authorId = 'me',
      DateTime? createdAt,
      DateTime? deletedAt,
      DateTime? editedAt,
    }) => RoomMessage(
      id: 'msg-1',
      roomId: 'room-1',
      authorId: authorId,
      text: 'привет',
      createdAt: createdAt ?? DateTime.utc(2026, 10, 19, 12),
      deletedAt: deletedAt,
      editedAt: editedAt,
    );

    test('reads edited_at off the row', () {
      final row = {
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': 'исправлено',
        'created_at': '2026-10-19T12:00:00+00:00',
        'edited_at': '2026-10-19T12:05:00+00:00',
      };
      final edited = RoomMessage.fromRow(row);
      expect(edited.editedAt, DateTime.utc(2026, 10, 19, 12, 5).toLocal());
      expect(edited.isEdited, isTrue);

      expect(
        RoomMessage.fromRow({...row, 'edited_at': null}).isEdited,
        isFalse,
      );
    });

    test('a tombstone is never "edited"', () {
      final tombstone = message(
        editedAt: DateTime.utc(2026, 10, 19, 12, 5),
        deletedAt: DateTime.utc(2026, 10, 19, 12, 6),
      );
      expect(tombstone.isEdited, isFalse);
    });

    test('only the author, only live, only inside 48 hours', () {
      final sent = DateTime.utc(2026, 10, 19, 12);
      final m = message(createdAt: sent);
      final justBefore = sent.add(const Duration(hours: 47, minutes: 59));
      final atTheEdge = sent.add(messageEditWindow);

      expect(m.canBeEditedBy('me', justBefore), isTrue);
      expect(m.canBeEditedBy('me', atTheEdge), isFalse);
      expect(m.canBeEditedBy('anya', justBefore), isFalse);
      expect(m.canBeEditedBy(null, justBefore), isFalse);
      expect(
        message(
          createdAt: sent,
          deletedAt: sent.add(const Duration(minutes: 1)),
        ).canBeEditedBy('me', justBefore),
        isFalse,
      );
    });

    test('a bare realtime row keeps the joins the screen already had', () {
      const preview = RoomMessageReplyPreview(
        id: 'orig',
        text: 'оригинал',
        hasMedia: false,
        authorName: 'Аня',
        isDeleted: false,
      );
      final onScreen = RoomMessage(
        id: 'msg-1',
        roomId: 'room-1',
        authorId: 'anya',
        text: 'до',
        createdAt: DateTime.utc(2026, 10, 19, 12),
        authorName: 'Аня',
        replyToId: 'orig',
        replyToPreview: preview,
      );
      final bare = RoomMessage(
        id: 'msg-1',
        roomId: 'room-1',
        authorId: 'anya',
        text: 'после',
        createdAt: DateTime.utc(2026, 10, 19, 12),
        editedAt: DateTime.utc(2026, 10, 19, 12, 5),
        replyToId: 'orig',
      );

      final merged = bare.withEmbedsFrom(onScreen);
      expect(merged.text, 'после');
      expect(merged.isEdited, isTrue);
      expect(merged.authorName, 'Аня');
      expect(merged.replyToPreview, same(preview));
    });

    test('AME01 is the closed window, anything else is not', () {
      expect(
        isEditWindowPassed(
          const PostgrestException(message: 'x', code: 'AME01'),
        ),
        isTrue,
      );
      expect(
        isEditWindowPassed(
          const PostgrestException(message: 'x', code: 'PT404'),
        ),
        isFalse,
      );
      expect(isEditWindowPassed(Exception('offline')), isFalse);
    });
  });

  group('RoomMessage.fromRow', () {
    test('reads a message with its embedded author', () {
      final message = RoomMessage.fromRow({
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': 'привет',
        'created_at': '2026-08-26T18:05:00+00:00',
        'deleted_at': null,
        'author': {'name': 'Аня'},
      });

      expect(message.text, 'привет');
      expect(message.authorName, 'Аня');
      expect(message.isDeleted, isFalse);
      expect(message.createdAt, DateTime.utc(2026, 8, 26, 18, 5).toLocal());
    });

    test('a tombstone keeps its place and loses its text', () {
      final message = RoomMessage.fromRow({
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': '',
        'created_at': '2026-08-26T18:05:00+00:00',
        'deleted_at': '2026-08-26T18:06:00+00:00',
        'author': {'name': 'Аня'},
      });

      expect(message.isDeleted, isTrue);
      expect(message.text, isEmpty);
    });

    test('reads attachments off the row, image and video alike', () {
      final message = RoomMessage.fromRow({
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': '',
        'created_at': '2026-08-28T12:00:00+00:00',
        'deleted_at': null,
        'media': [
          {
            'media_type': 'image',
            'storage_path': 'messages/room-1/anya/t/a.jpg',
          },
          {
            'media_type': 'video',
            'storage_path': 'messages/room-1/anya/t/b.mp4',
            'poster_path': 'messages/room-1/anya/t/b_poster.jpg',
          },
        ],
      });

      expect(message.media, hasLength(2));
      expect(message.media.first.isVideo, isFalse);
      expect(message.media.first.posterPath, isNull);
      expect(message.media.last.isVideo, isTrue);
      expect(
        message.media.last.posterPath,
        'messages/room-1/anya/t/b_poster.jpg',
      );
      // A photo with no caption is a message, not an empty one.
      expect(message.text, isEmpty);
    });

    test('a message with no attachments has an empty media list', () {
      // Old rows and realtime payloads alike: the column defaults to `[]`,
      // and a missing key must not read as null.
      final message = RoomMessage.fromRow({
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': 'привет',
        'created_at': '2026-08-28T12:00:00+00:00',
        'deleted_at': null,
      });

      expect(message.media, isEmpty);
    });

    test('a row straight off realtime has no embedded author', () {
      // Realtime hands over the raw row — no join, so no name. The screen
      // resolves it from the room's members instead.
      final message = RoomMessage.fromRow({
        'id': 'msg-1',
        'room_id': 'room-1',
        'author_id': 'anya',
        'text': 'привет',
        'created_at': '2026-08-26T18:05:00+00:00',
        'deleted_at': null,
      });

      expect(message.authorName, isNull);
      expect(message.authorId, 'anya');
    });
  });

  group('Room.fromRow', () {
    test('reads a row of my_rooms(), members and all', () {
      final room = Room.fromRow({
        'id': 'room-1',
        'name': null,
        'is_direct': false,
        'owner_id': 'me',
        'created_at': '2026-08-26T10:00:00+00:00',
        'members': [
          {'id': 'me', 'name': 'Тимофей', 'avatar_path': null},
          {'id': 'anya', 'name': 'Аня', 'avatar_path': 'avatars/anya/1.jpg'},
        ],
      });

      expect(room.id, 'room-1');
      expect(room.name, isNull);
      expect(room.isDirect, isFalse);
      expect(room.isOwnedBy('me'), isTrue);
      expect(room.isOwnedBy('anya'), isFalse);
      expect(room.members.map((m) => m.name), ['Тимофей', 'Аня']);
      expect(room.members.last.avatarPath, 'avatars/anya/1.jpg');
      expect(room.othersThan('me').single.userId, 'anya');
    });

    test('reads the chat half: last message, its author, unread count', () {
      final room = Room.fromRow({
        'id': 'room-1',
        'name': 'Дача',
        'is_direct': false,
        'owner_id': 'me',
        'created_at': '2026-08-26T10:00:00+00:00',
        'last_message_at': '2026-08-26T18:05:00+00:00',
        'last_message_text': 'приду позже',
        'last_message_author_id': 'anya',
        'unread_count': 3,
        'members': [
          {'id': 'me', 'name': 'Тимофей', 'avatar_path': null},
          {'id': 'anya', 'name': 'Аня', 'avatar_path': null},
        ],
      });

      expect(room.lastMessageAt, DateTime.utc(2026, 8, 26, 18, 5).toLocal());
      expect(room.lastMessageText, 'приду позже');
      expect(room.memberById(room.lastMessageAuthorId)?.name, 'Аня');
      expect(room.unreadCount, 3);
    });

    test('a room nobody has written in yet has no chat fields', () {
      final room = Room.fromRow({
        'id': 'room-1',
        'name': null,
        'is_direct': true,
        'owner_id': 'me',
        'created_at': '2026-08-26T10:00:00+00:00',
        'last_message_at': null,
        'last_message_text': null,
        'last_message_author_id': null,
        'unread_count': 0,
        'members': [
          {'id': 'me', 'name': 'Тимофей', 'avatar_path': null},
        ],
      });

      expect(room.lastMessageAt, isNull);
      expect(room.lastMessageText, isNull);
      expect(room.unreadCount, 0);
      // The author of a message from someone who has since left the room is
      // not in `members` — every caller has to survive that.
      expect(room.memberById('gone'), isNull);
      expect(room.memberById(null), isNull);
    });
  });
}
