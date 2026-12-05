part of 'room_chat_screen.dart';

extension _RoomChatVoice on _RoomChatScreenState {
  bool get _canCaptureVoice =>
      mounted &&
      _routeVisible &&
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.detached ||
        AppLifecycleState.hidden ||
        AppLifecycleState.paused => false,
        _ => true,
      };

  Future<void> _restoreVoiceDraft() async {
    final user = ref.read(currentUserIdProvider);
    if (user == null) return;
    _voiceUser = user;
    _voiceStore = ref.read(voiceDraftStoreProvider);
    _voiceRestoring = true;
    try {
      final draft = await _voiceStore!.load(user, widget.roomId);
      if (!mounted || draft == null) return;
      final alreadySent =
          draft.sendToken != null &&
          _messages.any(
            (message) =>
                message.authorId == user &&
                message.clientToken == draft.sendToken,
          );
      if (alreadySent) {
        await _voiceStore!.clear(
          user: user,
          room: widget.roomId,
          recordingToken: draft.recordingToken,
          sentToken: draft.sendToken,
        );
        return;
      }
      if (_isSending ||
          _editTarget != null ||
          _attachments.isNotEmpty ||
          _textController.text.isNotEmpty) {
        return;
      }
      _textController.text = draft.caption;
      _changeVoice(() {
        _voiceDraft = draft;
        _pendingSendToken = draft.sendToken;
      });
    } catch (_) {
      // An unavailable local store must not prevent opening a conversation.
    } finally {
      if (mounted) _changeVoice(() => _voiceRestoring = false);
    }
  }

  Future<void> _startVoiceCapture() async {
    final user = _voiceUser;
    if (user == null ||
        _voiceBusy ||
        _voiceRestoring ||
        _isSending ||
        _isPicking ||
        _editTarget != null ||
        _attachments.isNotEmpty ||
        _voiceDraft != null ||
        _recordingClock != null) {
      return;
    }
    _changeVoice(() => _voiceBusy = true);
    final recorder = _voiceRecorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        if (mounted) _voiceError((l10n) => l10n.voiceMicrophoneDenied);
        return;
      }
      if (!_canCaptureVoice) return;
      await _voicePlayback?.stopFor(this);
      if (!_canCaptureVoice) return;
      final temporary = await getTemporaryDirectory();
      if (!_canCaptureVoice) return;
      final token = const Uuid().v4();
      final path = '${temporary.path}/amicus-voice-$token.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 24000,
          bitRate: 48000,
          numChannels: 1,
        ),
        path: path,
      );
      if (!_canCaptureVoice) {
        if (mounted) await recorder.cancel();
        return;
      }
      _voicePeaks.clear();
      _voiceAmplitude = recorder
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen((amplitude) {
            final level = ((amplitude.current + 55) * 15 / 55).clamp(0, 15);
            _voicePeaks.add(level.round());
          }, onError: (Object _) {});
      _voiceLimit = Timer(maxVoiceDuration, () => _finishVoiceCapture());
      _voiceElapsed.value = Duration.zero;
      _voiceTick = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _voiceElapsed.value = _recordingClock!.elapsed,
      );
      _changeVoice(() {
        _recordingClock = Stopwatch()..start();
        _recordingToken = token;
      });
      _stopTyping();
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voiceRecordError);
    } finally {
      if (mounted) _changeVoice(() => _voiceBusy = false);
    }
  }

  Future<void> _finishVoiceCapture({bool discard = false}) async {
    final clock = _recordingClock;
    final token = _recordingToken;
    if (clock == null || token == null || _voiceBusy) return;
    final recorder = _voiceRecorder!;
    final store = _voiceStore!;
    final user = _voiceUser!;
    final room = widget.roomId;
    final caption = _textController.text;
    final replyTo = _replyTarget?.id;
    clock.stop();
    _voiceTick?.cancel();
    _voiceLimit?.cancel();
    final amplitude = _voiceAmplitude;
    _voiceAmplitude = null;
    _changeVoice(() => _voiceBusy = true);
    File? recording;
    try {
      await amplitude?.cancel();
      if (discard) {
        await recorder.cancel();
        return;
      }
      final path = await recorder.stop();
      if (path == null) throw StateError('Recorder returned no file');
      recording = File(path);
      final probe = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      Duration duration;
      try {
        duration = await probe.setFilePath(path) ?? clock.elapsed;
      } finally {
        await probe.dispose();
      }
      if (duration < minVoiceDuration) {
        if (mounted) _voiceError((l10n) => l10n.voiceTooShort);
        return;
      }
      final draft = await store.create(
        user: user,
        room: room,
        recording: recording,
        token: token,
        duration: duration,
        peaks: List.of(_voicePeaks),
        caption: caption,
        replyToId: replyTo,
      );
      if (!mounted) return;
      _changeVoice(() {
        _voiceDraft = draft;
        _pendingSendToken = null;
      });
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voiceRecordError);
    } finally {
      if (recording != null) await _deleteVoiceTempFile(recording);
      if (mounted) {
        _changeVoice(() {
          _recordingClock = null;
          _recordingToken = null;
          _voiceBusy = false;
        });
      }
    }
  }

  Future<void> _toggleVoicePreview() async {
    final draft = _voiceDraft;
    if (draft == null || _voiceBusy || _isSending) return;
    final player = _voicePreview ??= AudioPlayer();
    try {
      if (player.playing) {
        await player.pause();
        return;
      }
      _changeVoice(() => _voiceBusy = true);
      await _voicePlayback?.stopFor(this);
      if (!mounted || !_routeVisible || !_foreground) return;
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (!mounted || !_routeVisible || !_foreground) return;
      final selection = (draft.source.path, draft.start, draft.end);
      if (_voicePreviewSelection != selection) {
        await player.setAudioSource(
          ClippingAudioSource(
            child: AudioSource.file(draft.source.path),
            start: draft.start,
            end: draft.end,
          ),
        );
        _voicePreviewSelection = selection;
      }
      if (!mounted || !_routeVisible || !_foreground) return;
      _changeVoice(() => _voiceBusy = false);
      await player.play();
      if (player.processingState == ProcessingState.completed) {
        await player.pause();
        await player.seek(Duration.zero);
      }
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voicePlaybackError);
    } finally {
      if (mounted && identical(_voicePreview, player) && !player.playing) {
        _changeVoice(() => _voiceBusy = false);
      }
    }
  }

  void _trimVoice(RangeValues range) {
    final draft = _voiceDraft;
    if (draft == null) return;
    unawaited(_voicePreview?.stop());
    final start = Duration(milliseconds: range.start.round());
    final end = Duration(milliseconds: range.end.round());
    final length = end - start;
    if (length < minVoiceDuration || length > maxVoiceDuration) return;
    _changeVoice(() {
      _pendingSendToken = null;
      _voiceDraft = draft.withEdits(
        start: start,
        end: end,
        caption: _textController.text,
        replyToId: _replyTarget?.id ?? draft.replyToId,
      );
    });
  }

  void _saveVoiceEdits({bool cancelReply = false}) {
    final draft = _voiceDraft;
    if (draft == null) return;
    final edited = _voiceDraft = draft.withEdits(
      start: draft.start,
      end: draft.end,
      caption: _textController.text,
      replyToId: cancelReply ? null : _replyTarget?.id ?? draft.replyToId,
      sendToken: _pendingSendToken,
    );
    unawaited(_writeVoiceDraft(edited));
  }

  Future<void> _writeVoiceDraft(VoiceDraft draft) async {
    try {
      await _voiceStore!.save(_voiceUser!, widget.roomId, draft);
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voiceDraftError);
    }
  }

  Future<void> _discardVoiceDraft() async {
    final draft = _voiceDraft;
    if (draft == null || _voiceBusy || _isSending) return;
    _changeVoice(() => _voiceBusy = true);
    try {
      await _voicePreview?.stop();
      await _voiceStore!.clear(
        user: _voiceUser!,
        room: widget.roomId,
        recordingToken: draft.recordingToken,
      );
      if (!mounted) return;
      _changeVoice(() {
        _voiceDraft = null;
        _pendingSendToken = null;
      });
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voiceDraftError);
    } finally {
      if (mounted) _changeVoice(() => _voiceBusy = false);
    }
  }

  Future<RoomMessage> _sendVoiceDraft({
    required VoiceDraft draft,
    required String text,
    required String clientToken,
    required String? replyToId,
  }) async {
    final repository = ref.read(roomsRepositoryProvider);
    final user = _voiceUser!;
    final room = widget.roomId;
    final store = _voiceStore!;
    final submitted = _voiceDraft = draft.withEdits(
      start: draft.start,
      end: draft.end,
      caption: _textController.text,
      replyToId: replyToId,
      sendToken: clientToken,
    );
    await _voicePreview?.stop();
    File? trimmed;
    try {
      await store.save(user, room, submitted);
      if (draft.needsTrim) {
        final directory = await getTemporaryDirectory();
        final exportToken = const Uuid().v4();
        trimmed = File('${directory.path}/amicus-voice-trim-$exportToken.m4a');
        await NativeAudioTrimmer.trimAudio(
          inputPath: draft.source.path,
          outputPath: trimmed.path,
          startTimeInSeconds: draft.start.inMilliseconds / 1000,
          endTimeInSeconds: draft.end.inMilliseconds / 1000,
        );
      }
      final message = await repository.sendVoiceMessage(
        roomId: room,
        authorId: user,
        text: text,
        clientToken: clientToken,
        recordingToken: draft.recordingToken,
        file: trimmed ?? draft.source,
        duration: draft.end - draft.start,
        waveform: draft.waveform,
        replyToId: replyToId,
      );
      unawaited(
        _clearSentVoiceDraft(store, user, room, submitted, clientToken),
      );
      return message;
    } finally {
      if (trimmed != null) await _deleteVoiceTempFile(trimmed);
    }
  }

  Future<void> _clearSentVoiceDraft(
    VoiceDraftStore store,
    String user,
    String room,
    VoiceDraft draft,
    String clientToken,
  ) async {
    try {
      await store.clear(
        user: user,
        room: room,
        recordingToken: draft.recordingToken,
        sentToken: clientToken,
      );
    } catch (_) {
      if (mounted) _voiceError((l10n) => l10n.voiceDraftError);
    }
  }

  Future<void> _playVoice(RoomMessage message, {Duration? position}) async {
    if (_recordingClock != null || _voiceBusy) return;
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index < 0) return;
    final repository = ref.read(roomsRepositoryProvider);
    final playback = _roomVoicePlayback;
    final title = AppLocalizations.of(context)!.voiceMessageLabel;
    await _voicePreview?.stop();
    if (!mounted || !_routeVisible) return;
    await playback.toggle(
      owner: this,
      message: message,
      next: _messages
          .take(index)
          .where((item) => item.voice != null)
          .toList()
          .reversed
          .toList(),
      repository: repository,
      title: title,
      position: position,
      onError: () => _voiceError((l10n) => l10n.voicePlaybackError),
    );
  }

  void _voiceError(String Function(AppLocalizations) message) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message(l10n))));
  }
}

Future<void> _deleteVoiceTempFile(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // Cleanup must not change the result of a send or recording.
  }
}
