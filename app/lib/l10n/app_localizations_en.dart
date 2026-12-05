// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get unexpectedError => 'Unexpected error. Please try again.';

  @override
  String get cancelButton => 'Cancel';

  @override
  String get deleteButton => 'Delete';

  @override
  String get saveButton => 'Save';

  @override
  String get nameLabel => 'Name';

  @override
  String get passwordLabel => 'Password';

  @override
  String get nameRequiredError => 'Enter your name';

  @override
  String get emailRequiredError => 'Enter your email';

  @override
  String get invalidEmailError =>
      'Check the email address — it doesn\'t look right.';

  @override
  String get undeliverableEmailError =>
      'This domain can\'t receive mail. Enter a real email address.';

  @override
  String get invalidCredentialsError => 'Incorrect email or password.';

  @override
  String get emailNotConfirmedError =>
      'Please confirm your email before signing in.';

  @override
  String get weakPasswordError =>
      'This password is too weak. Try a longer one.';

  @override
  String get authRateLimitedError =>
      'Too many attempts. Please wait a bit and try again.';

  @override
  String get accountDisabledError => 'This account has been disabled.';

  @override
  String get signUpTitle => 'Sign up';

  @override
  String get signUpButton => 'Sign up';

  @override
  String get goToSignInButton => 'Go to sign in';

  @override
  String get alreadyHaveAccountButton => 'Already have an account? Sign in';

  @override
  String get emailAlreadyRegisteredError =>
      'This email is already registered. Try signing in.';

  @override
  String confirmationEmailSentMessage(String email) {
    return 'A confirmation link has been sent to $email. Follow the link in the email, then come back and sign in with this email and password.';
  }

  @override
  String get signInTitle => 'Sign in';

  @override
  String get signInButton => 'Sign in';

  @override
  String get noAccountSignUpButton => 'No account? Sign up';

  @override
  String get forgotPasswordButton => 'Forgot password?';

  @override
  String get resetPasswordTitle => 'Reset password';

  @override
  String get resetPasswordInstructions =>
      'Enter the email linked to your account — we\'ll send you a reset link.';

  @override
  String resetPasswordSuccessMessage(String email) {
    return 'If an account with the email $email exists, we\'ve sent a link to reset the password.';
  }

  @override
  String get sendLinkButton => 'Send link';

  @override
  String get backToSignInButton => 'Back to sign in';

  @override
  String get feedTabLabel => 'Feed';

  @override
  String get connectionsTitle => 'Connections';

  @override
  String get newPostTitle => 'New post';

  @override
  String get profileTitle => 'Profile';

  @override
  String get inviteSectionTitle => 'Invite';

  @override
  String get qrConnectionsTooltip => 'Connect by QR code';

  @override
  String get qrShowTitle => 'Show QR code';

  @override
  String get qrScanTitle => 'Scan QR code';

  @override
  String get qrShowInstructions =>
      'Ask the other person to scan this code in Amicus to connect with you.';

  @override
  String get qrScanInstructions =>
      'Point your camera at the other person’s Amicus QR code to connect.';

  @override
  String get qrValidityMessage =>
      'Valid for up to 5 minutes. The code can be used once.';

  @override
  String get qrConnectionAddedMessage =>
      'Your new connection is in your Connections list.';

  @override
  String get qrExpiredMessage => 'This QR code has expired.';

  @override
  String get qrNewCodeButton => 'Get a new QR code';

  @override
  String get qrCreateError => 'Couldn\'t create a QR code.';

  @override
  String get qrRedeemError =>
      'Couldn\'t connect. Check your internet connection and try again.';

  @override
  String get qrInvalidError =>
      'Scan the QR code shown under Connections in Amicus.';

  @override
  String get qrUnavailableError =>
      'This QR code is unavailable. Try scanning a new code.';

  @override
  String get qrUsedError =>
      'This QR code has already been used. Ask for a new code.';

  @override
  String get qrOwnError =>
      'That’s your QR code. Scan the other person’s code to connect.';

  @override
  String get qrCameraPermissionError =>
      'Allow Amicus to use the camera in your device settings to scan a QR code.';

  @override
  String get qrCameraUnavailableError =>
      'Couldn\'t open the camera. Try again.';

  @override
  String get qrTryAgainButton => 'Try again';

  @override
  String get qrScanAgainButton => 'Scan again';

  @override
  String get qrDoneButton => 'Done';

  @override
  String get copyTooltip => 'Copy';

  @override
  String get codeCopiedMessage => 'Code copied';

  @override
  String get createInviteCodeButton => 'Create invite code';

  @override
  String get createNewCodeButton => 'Create new code';

  @override
  String get rotateInviteCodeTitle => 'Create a new code?';

  @override
  String get rotateInviteCodeContent =>
      'The current code stops working immediately. Anyone you have already sent it to will not be able to use it.';

  @override
  String get haveCodeSectionTitle => 'I have a code';

  @override
  String get inviteCodeLabel => 'Invite code';

  @override
  String get inviteCodeRequiredError => 'Enter an invite code';

  @override
  String get inviteCodeNotFoundError =>
      'Invite code not found. Check it and try again.';

  @override
  String get inviteCodeAlreadyUsedError =>
      'This invite code has already been used.';

  @override
  String get ownInviteCodeError =>
      'That\'s your own invite code — share it with someone else.';

  @override
  String get activateButton => 'Activate';

  @override
  String get myConnectionsTitle => 'My connections';

  @override
  String get failedToLoadConnectionsError =>
      'Failed to load list. Please try again.';

  @override
  String get noConnectionsYetMessage =>
      'No connections yet — activate a code or create one above';

  @override
  String nowConnectedWithMessage(String name) {
    return 'You\'re now connected with $name';
  }

  @override
  String get favoriteFriendTooltip => 'Add to favorites';

  @override
  String get unfavoriteFriendTooltip => 'Remove from favorites';

  @override
  String get muteFriendTooltip => 'Mute';

  @override
  String get unmuteFriendTooltip => 'Unmute';

  @override
  String muteFriendTitle(String name) {
    return 'Mute $name?';
  }

  @override
  String get muteFriendContent =>
      'You won\'t see their posts in your feed. You\'ll still be connected.';

  @override
  String get muteButton => 'Mute';

  @override
  String get blockFriendTooltip => 'Block';

  @override
  String blockFriendTitle(String name) {
    return 'Block $name?';
  }

  @override
  String get blockFriendContent =>
      'Neither of you will see each other\'s posts. You\'ll still be connected.';

  @override
  String get blockButton => 'Block';

  @override
  String get unblockButton => 'Unblock';

  @override
  String get connectionRequestsTitle => 'Connection requests';

  @override
  String get connectionRequestSubtitle => 'Wants to add you as a connection';

  @override
  String get connectionRequestUnknownName =>
      'Someone you no longer share a room with';

  @override
  String get acceptRequestTooltip => 'Accept';

  @override
  String get declineRequestTooltip => 'Decline';

  @override
  String get failedToAnswerRequestError =>
      'Failed to answer the request. Please try again.';

  @override
  String get askToConnectTooltip => 'Ask to connect';

  @override
  String get connectionRequestPendingLabel => 'Request sent';

  @override
  String connectionRequestSentMessage(String name) {
    return 'Request sent to $name';
  }

  @override
  String connectionRequestMutualMessage(String name) {
    return '$name had asked you too — you are connections now';
  }

  @override
  String get failedToRequestConnectionError =>
      'Failed to send the request. Please try again.';

  @override
  String get blockedUsersTooltip => 'Blocked users';

  @override
  String get blockedUsersTitle => 'Blocked';

  @override
  String get noBlockedUsersMessage => 'You haven\'t blocked anyone';

  @override
  String get publishButton => 'Publish';

  @override
  String get editPostTitle => 'Edit post';

  @override
  String get editButton => 'Edit';

  @override
  String get whatsNewHint => 'What\'s new?';

  @override
  String get postVisibilityLabel => 'Who can see this post';

  @override
  String get visibilityConnectionsLabel => 'All connections';

  @override
  String get visibilityFavoritesLabel => 'Favourites only';

  @override
  String get visibilityConnectionsDescription =>
      'Everyone you are connected with will see this post.';

  @override
  String get visibilityFavoritesDescription =>
      'Only the people you have added to favourites will see it. They are not told.';

  @override
  String get visibilityFavoritesBadge => 'Favourites only';

  @override
  String get addMediaButton => 'Add photo or video';

  @override
  String get removeMediaTooltip => 'Remove';

  @override
  String get playVideoTooltip => 'Play video';

  @override
  String get mediaLimitMessage => 'You can add up to 20 photos or videos';

  @override
  String get videoTooLongError => 'Video must be under 60 seconds';

  @override
  String get videoTooLargeError => 'Video must be under 100 MB';

  @override
  String get failedToAddMediaError => 'Some files couldn\'t be added';

  @override
  String get unsupportedImageFormatError =>
      'Unsupported image format. Use JPEG, PNG, WebP or HEIC.';

  @override
  String get unsupportedVideoFormatError =>
      'Unsupported video format. Use MP4, MOV, M4V, 3GP, WebM or MKV.';

  @override
  String get addTextOrPhotoError => 'Add text, a photo, or a video';

  @override
  String get failedToPublishError => 'Failed to publish. Please try again.';

  @override
  String get failedToSaveChangesError =>
      'Failed to save changes. Please try again.';

  @override
  String get deletePostTitle => 'Delete post?';

  @override
  String get deletePostContent =>
      'The post, its media, and comments will be deleted.';

  @override
  String get failedToLoadFeedError => 'Failed to load feed. Please try again.';

  @override
  String get failedToDeletePostError =>
      'Failed to delete post. Please try again.';

  @override
  String get noPostsYetMessage =>
      'No posts from connections yet. Add connections or write the first one.';

  @override
  String get addConnectionsButton => 'Add connections';

  @override
  String get postsTitle => 'Posts';

  @override
  String get noProfilePostsYetMessage => 'No posts yet';

  @override
  String get likeTooltip => 'Like';

  @override
  String get neutralTooltip => 'Neutral';

  @override
  String get dislikeTooltip => 'Dislike';

  @override
  String get failedToLoadProfileError =>
      'Failed to load profile. Please try again.';

  @override
  String get editNameTitle => 'Edit name';

  @override
  String get failedToSaveNameError => 'Failed to save name. Please try again.';

  @override
  String get addPhotoButton => 'Add photo';

  @override
  String get reorderPhotosButton => 'Reorder';

  @override
  String get deletePhotoButton => 'Delete photo';

  @override
  String get reorderPhotosTitle => 'Photo order';

  @override
  String get deletePhotosTitle => 'Delete photos';

  @override
  String get photoLimitMessage => 'You can add up to 80 photos';

  @override
  String get failedToLoadPhotosError =>
      'Failed to load photos. Please try again.';

  @override
  String get failedToAddPhotosError =>
      'Failed to add photos. Please try again.';

  @override
  String get failedToReorderPhotosError =>
      'Failed to reorder photos. Please try again.';

  @override
  String get failedToDeletePhotosError =>
      'Failed to delete photos. Please try again.';

  @override
  String get deletePhotosConfirmTitle => 'Delete selected photos?';

  @override
  String get deletePhotosConfirmContent =>
      'The selected photos will be permanently deleted.';

  @override
  String get commentsTitle => 'Comments';

  @override
  String get deleteCommentTitle => 'Delete comment?';

  @override
  String get noCommentsYetMessage => 'No comments yet';

  @override
  String get writeCommentHint => 'Write a comment...';

  @override
  String get writeReplyHint => 'Write a reply...';

  @override
  String get replyButton => 'Reply';

  @override
  String get cancelReplyTooltip => 'Cancel reply';

  @override
  String replyingToLabel(String name) {
    return 'Replying to: $name';
  }

  @override
  String inReplyToLabel(String name) {
    return 'In reply to: $name';
  }

  @override
  String get deletedCommentPlaceholder => 'Comment deleted';

  @override
  String get failedToLoadCommentsError =>
      'Failed to load comments. Please try again.';

  @override
  String get failedToDeleteCommentError =>
      'Failed to delete comment. Please try again.';

  @override
  String get failedToSendCommentError => 'Failed to send. Please try again.';

  @override
  String commentsTruncatedNotice(int count) {
    return 'Showing the first $count comments. Newer ones are not shown.';
  }

  @override
  String get connectionKnownLessThanDay => 'Known for less than a day';

  @override
  String connectionKnownDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '$days day',
    );
    return 'Known for $_temp0';
  }

  @override
  String connectionKnownMonths(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: '$months months',
      one: '$months month',
    );
    return 'Known for $_temp0';
  }

  @override
  String connectionKnownYears(int years) {
    String _temp0 = intl.Intl.pluralLogic(
      years,
      locale: localeName,
      other: '$years years',
      one: '$years year',
    );
    return 'Known for $_temp0';
  }

  @override
  String connectionSummary(String duration, String date) {
    return '$duration\nsince $date';
  }

  @override
  String connectionSinceDate(String date) {
    return 'since $date';
  }

  @override
  String get settingsTooltip => 'Settings';

  @override
  String get appearanceSectionTitle => 'Appearance';

  @override
  String get accentColorLabel => 'Accent color';

  @override
  String get accentHexLabel => 'HEX color';

  @override
  String get accentVioletLabel => 'Violet';

  @override
  String get accentBlueLabel => 'Blue';

  @override
  String get accentTealLabel => 'Teal';

  @override
  String get accentAmberLabel => 'Amber';

  @override
  String get accentRoseLabel => 'Rose';

  @override
  String get appearanceDefaultLabel => 'Default';

  @override
  String get feedWallpaperLabel => 'Feed wallpaper';

  @override
  String get chatWallpaperLabel => 'Chat wallpaper';

  @override
  String get wallpaperPhotoLabel => 'Photo from gallery';

  @override
  String get wallpaperPersonalLabel => 'Only for me';

  @override
  String get wallpaperForBothLabel => 'For both participants';

  @override
  String get wallpaperForEveryoneLabel => 'For everyone in the room';

  @override
  String get wallpaperPickLabel => 'Choose photo';

  @override
  String get wallpaperPickPersonalLabel => 'Choose photo for myself';

  @override
  String get wallpaperPickForBothLabel => 'Choose photo for both';

  @override
  String get wallpaperPickForEveryoneLabel => 'Choose photo for everyone';

  @override
  String get wallpaperResetLabel => 'Restore default wallpaper';

  @override
  String get wallpaperClearPersonalLabel => 'Remove personal wallpaper';

  @override
  String get wallpaperClearSharedLabel => 'Remove shared wallpaper';

  @override
  String get wallpaperSaveError => 'Couldn’t change the wallpaper. Try again.';

  @override
  String get themeLabel => 'Theme';

  @override
  String get themeLightLabel => 'Light';

  @override
  String get themeDarkLabel => 'Dark';

  @override
  String get navigationStyleLabel => 'Navigation';

  @override
  String get navigationFloatingLabel => 'Floating';

  @override
  String get navigationClassicLabel => 'Classic';

  @override
  String get aboutTitle => 'About Amicus';

  @override
  String get authWelcomeMessage => 'A little closer to your people.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get notificationsSectionTitle => 'Notifications';

  @override
  String get notifyAppUpdatesLabel => 'App update announcements';

  @override
  String get notifyFavoritesLabel => 'Posts from favorite friends';

  @override
  String get notifyCommentsLabel => 'Comments on your posts and replies to you';

  @override
  String get notifyDigestLabel => 'Digest of posts from everyone else';

  @override
  String get notifyInactiveLabel => 'Reminders after a quiet week';

  @override
  String get failedToLoadSettingsError =>
      'Failed to load settings. Please try again.';

  @override
  String get failedToSaveSettingsError => 'Failed to save. Please try again.';

  @override
  String appVersionLabel(String version, String build) {
    return 'Version $version ($build)';
  }

  @override
  String get languageSectionTitle => 'Language';

  @override
  String get languageSystemLabel => 'System default';

  @override
  String get accountSectionTitle => 'Account';

  @override
  String get signOutButton => 'Sign out';

  @override
  String get signOutDialogTitle => 'Sign out?';

  @override
  String get signOutDialogContent =>
      'You\'ll need to sign in again to use the app.';

  @override
  String get failedToSignOutError => 'Failed to sign out. Please try again.';

  @override
  String get deleteAccountLabel => 'Delete account';

  @override
  String get deleteAccountDialogTitle => 'Delete account?';

  @override
  String get deleteAccountDialogContent =>
      'This is permanent: your profile, posts, comments, and connections will all be deleted. This can\'t be undone.';

  @override
  String get failedToDeleteAccountError =>
      'Failed to delete account. Please try again.';

  @override
  String get roomsTitle => 'Rooms';

  @override
  String get roomFallbackName => 'Room';

  @override
  String get noRoomsYetMessage =>
      'No rooms yet. A room is a separate chat for the people you invite into it.';

  @override
  String get newRoomTitle => 'New room';

  @override
  String get createRoomButton => 'Create room';

  @override
  String get failedToLoadRoomsError =>
      'Failed to load rooms. Please try again.';

  @override
  String get selectRoomMembersMessage =>
      'Pick who joins. One person makes a room just for the two of you, and it can never take a third.';

  @override
  String get pickAtLeastOneMemberError => 'Pick at least one person.';

  @override
  String get roomNameLabel => 'Room name';

  @override
  String get roomNameHint => 'Leave it empty to use the members\' names';

  @override
  String get failedToCreateRoomError =>
      'Failed to create the room. Please try again.';

  @override
  String get notYourConnectionError =>
      'You can only add your own connections to a room.';

  @override
  String get roomMembersTitle => 'Members';

  @override
  String roomMembersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return '$_temp0';
  }

  @override
  String get roomOwnerLabel => 'Owner';

  @override
  String get addMemberButton => 'Add member';

  @override
  String get noConnectionsToAddMessage =>
      'Everyone you know is already in this room.';

  @override
  String get removeMemberTooltip => 'Remove from room';

  @override
  String removeMemberDialogTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get removeMemberDialogContent =>
      'They lose access to this room\'s feed. You can add them again later.';

  @override
  String get failedToUpdateRoomMembersError =>
      'Failed to change the room\'s members. Please try again.';

  @override
  String get renameRoomTitle => 'Rename room';

  @override
  String get failedToRenameRoomError =>
      'Failed to rename the room. Please try again.';

  @override
  String get leaveRoomButton => 'Leave room';

  @override
  String get leaveRoomDialogTitle => 'Leave room?';

  @override
  String get leaveRoomDialogContent =>
      'The room disappears from your list and its conversation goes with it. Only the owner can bring you back.';

  @override
  String get leaveDirectRoomDialogContent =>
      'This room is just the two of you, so it goes for both — along with everything said in it.';

  @override
  String get failedToLeaveRoomError =>
      'Failed to leave the room. Please try again.';

  @override
  String get roomNotificationsLabel => 'Notifications';

  @override
  String get roomNotificationsDescription =>
      'Pushes about new messages in this room. Unread messages are counted either way.';

  @override
  String get roomMutedLabel => 'Notifications off';

  @override
  String get failedToUpdateRoomNotificationsError =>
      'Failed to change notifications. Please try again.';

  @override
  String get roomChatTitle => 'Chat';

  @override
  String get mediaMessagePreview => 'Photo';

  @override
  String get chatDateSeparatorToday => 'Today';

  @override
  String get chatDateSeparatorYesterday => 'Yesterday';

  @override
  String get chatOriginalMessageUnavailableLabel =>
      'Original message unavailable';

  @override
  String get typingStatus => 'typing…';

  @override
  String someoneTypingStatus(String name) {
    return '$name is typing…';
  }

  @override
  String severalTypingStatus(int count) {
    return '$count people typing…';
  }

  @override
  String get onlineStatus => 'online';

  @override
  String onlineCountStatus(int count) {
    return '$count online';
  }

  @override
  String get messageHint => 'Message';

  @override
  String get sendMessageTooltip => 'Send';

  @override
  String get voiceMessageLabel => 'Voice message';

  @override
  String get voiceRecord => 'Record voice message';

  @override
  String get voiceFinishRecording => 'Finish recording';

  @override
  String get voiceCancelRecording => 'Cancel recording';

  @override
  String get voiceDeleteDraft => 'Delete recording';

  @override
  String get voiceCaptionHint => 'Add a caption';

  @override
  String get voiceReplyDraft => 'Replying to a message';

  @override
  String get voicePlay => 'Play voice message';

  @override
  String get voicePause => 'Pause voice message';

  @override
  String get voicePlaybackSpeed => 'Playback speed';

  @override
  String get voiceMicrophoneDenied =>
      'Allow microphone access in Settings to record a voice message.';

  @override
  String get voiceTooShort =>
      'The recording is too short. Try recording again.';

  @override
  String get voiceRecordError => 'Couldn\'t record a voice message. Try again.';

  @override
  String get voiceDraftError =>
      'Couldn\'t save the voice draft on this device.';

  @override
  String get voicePlaybackError =>
      'Couldn\'t play the voice message. Try again.';

  @override
  String voiceTrimAt(String time) {
    return 'Trim at $time';
  }

  @override
  String voiceSeekPosition(String time) {
    return 'Playback position $time';
  }

  @override
  String get attachMediaTooltip => 'Attach a photo or video';

  @override
  String get removeAttachmentTooltip => 'Remove attachment';

  @override
  String get noMessagesYetMessage => 'Quiet in here. Send the first message.';

  @override
  String get deletedMessageLabel => 'Message deleted';

  @override
  String get editedMessageLabel => 'edited';

  @override
  String get editingMessageLabel => 'Editing message';

  @override
  String get cancelEditTooltip => 'Cancel editing';

  @override
  String get saveEditTooltip => 'Save';

  @override
  String get deleteMessageDialogTitle => 'Delete message?';

  @override
  String get deleteMessageDialogContent =>
      'It disappears for everyone in the room, leaving only a note.';

  @override
  String get formerMemberLabel => 'Former member';

  @override
  String get roomMessageStatusSentLabel => 'Sent';

  @override
  String get roomMessageStatusDeliveredLabel => 'Delivered';

  @override
  String get roomMessageStatusReadLabel => 'Read';

  @override
  String roomMessageReadCount(int read, int total) {
    return 'Read $read/$total';
  }

  @override
  String roomMessageDeliveredCount(int delivered, int total) {
    return 'Delivered $delivered/$total';
  }

  @override
  String get failedToLoadMessagesError =>
      'Failed to load messages. Please try again.';

  @override
  String get failedToSendMessageError => 'Failed to send. Please try again.';

  @override
  String get failedToDeleteMessageError =>
      'Failed to delete the message. Please try again.';

  @override
  String get failedToEditMessageError =>
      'Failed to save the changes. Please try again.';

  @override
  String get editWindowPassedError =>
      'A message can only be edited within 48 hours of sending.';

  @override
  String get notifyRoomMessagesLabel => 'Messages in rooms';

  @override
  String get roomAvatarLabel => 'Room picture';

  @override
  String get changeRoomAvatarButton => 'Change picture';

  @override
  String get removeRoomAvatarButton => 'Remove picture';

  @override
  String get failedToUpdateRoomAvatarError =>
      'Failed to change the room picture. Please try again.';

  @override
  String get reportButton => 'Report';

  @override
  String get reportSheetTitle => 'Report';

  @override
  String get reportSheetSubtitle =>
      'We will take a look and decide what to do. The author will not learn who reported it.';

  @override
  String get reportReasonSpam => 'Spam or advertising';

  @override
  String get reportReasonHarassment => 'Harassment or abuse';

  @override
  String get reportReasonHate => 'Hate speech';

  @override
  String get reportReasonViolence => 'Violence or threats';

  @override
  String get reportReasonSexual => 'Explicit content';

  @override
  String get reportReasonIllegal => 'Something illegal';

  @override
  String get reportReasonOther => 'Something else';

  @override
  String get reportNoteLabel => 'What happened (optional)';

  @override
  String get reportSubmitButton => 'Send report';

  @override
  String get reportSentMessage => 'Report sent. Thank you.';

  @override
  String get reportAlreadySentMessage => 'You have already reported this.';

  @override
  String get failedToReportError =>
      'Could not send the report. Please try again.';

  @override
  String writeRestrictedError(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'You cannot post right now — the restriction lasts until $dateString.';
  }

  @override
  String connectionActionsTooltip(String name) {
    return 'Actions for $name';
  }

  @override
  String get managePhotosTitle => 'Profile photos';
}
