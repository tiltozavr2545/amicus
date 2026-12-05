// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get unexpectedError => 'Неожиданная ошибка. Попробуйте ещё раз.';

  @override
  String get cancelButton => 'Отмена';

  @override
  String get deleteButton => 'Удалить';

  @override
  String get saveButton => 'Сохранить';

  @override
  String get nameLabel => 'Имя';

  @override
  String get passwordLabel => 'Пароль';

  @override
  String get nameRequiredError => 'Введите имя';

  @override
  String get emailRequiredError => 'Введите email';

  @override
  String get invalidEmailError => 'Проверьте адрес — он выглядит неправильно.';

  @override
  String get undeliverableEmailError =>
      'На этот домен нельзя отправить письмо. Укажите настоящий адрес.';

  @override
  String get invalidCredentialsError => 'Неверный email или пароль.';

  @override
  String get emailNotConfirmedError => 'Подтвердите email, прежде чем входить.';

  @override
  String get weakPasswordError => 'Слишком простой пароль. Попробуйте длиннее.';

  @override
  String get authRateLimitedError =>
      'Слишком много попыток. Подождите немного и повторите.';

  @override
  String get accountDisabledError => 'Этот аккаунт отключён.';

  @override
  String get signUpTitle => 'Регистрация';

  @override
  String get signUpButton => 'Зарегистрироваться';

  @override
  String get goToSignInButton => 'Перейти ко входу';

  @override
  String get alreadyHaveAccountButton => 'Уже есть аккаунт? Войти';

  @override
  String get emailAlreadyRegisteredError =>
      'Этот email уже зарегистрирован. Попробуйте войти.';

  @override
  String confirmationEmailSentMessage(String email) {
    return 'Письмо со ссылкой для подтверждения отправлено на $email. Перейдите по ссылке в письме, потом вернитесь сюда и войдите с этим email и паролем.';
  }

  @override
  String get signInTitle => 'Вход';

  @override
  String get signInButton => 'Войти';

  @override
  String get noAccountSignUpButton => 'Нет аккаунта? Зарегистрироваться';

  @override
  String get forgotPasswordButton => 'Забыли пароль?';

  @override
  String get resetPasswordTitle => 'Сброс пароля';

  @override
  String get resetPasswordInstructions =>
      'Введите email, привязанный к аккаунту, — пришлём ссылку для сброса пароля.';

  @override
  String resetPasswordSuccessMessage(String email) {
    return 'Если аккаунт с email $email существует, на него отправлено письмо со ссылкой для сброса пароля.';
  }

  @override
  String get sendLinkButton => 'Отправить ссылку';

  @override
  String get backToSignInButton => 'Вернуться ко входу';

  @override
  String get feedTabLabel => 'Лента';

  @override
  String get connectionsTitle => 'Знакомства';

  @override
  String get newPostTitle => 'Новый пост';

  @override
  String get profileTitle => 'Профиль';

  @override
  String get inviteSectionTitle => 'Пригласить';

  @override
  String get qrConnectionsTooltip => 'Знакомство по QR-коду';

  @override
  String get qrShowTitle => 'Показать QR-код';

  @override
  String get qrScanTitle => 'Сканировать QR-код';

  @override
  String get qrShowInstructions =>
      'Попросите собеседника отсканировать этот код в Amicus, чтобы добавиться в знакомые.';

  @override
  String get qrScanInstructions =>
      'Наведите камеру на QR-код собеседника в Amicus, чтобы добавиться в знакомые.';

  @override
  String get qrValidityMessage =>
      'Код действует до 5 минут. Его можно использовать один раз.';

  @override
  String get qrConnectionAddedMessage =>
      'Новый знакомый появился в вашем списке.';

  @override
  String get qrExpiredMessage => 'Срок действия QR-кода истёк.';

  @override
  String get qrNewCodeButton => 'Получить новый QR-код';

  @override
  String get qrCreateError => 'Не удалось создать QR-код.';

  @override
  String get qrRedeemError =>
      'Не удалось добавить знакомого. Проверьте интернет и попробуйте ещё раз.';

  @override
  String get qrInvalidError =>
      'Отсканируйте QR-код из раздела «Знакомства» в Amicus.';

  @override
  String get qrUnavailableError =>
      'Этот QR-код недоступен. Попробуйте отсканировать новый.';

  @override
  String get qrUsedError =>
      'Этот QR-код уже использовали. Попросите показать новый.';

  @override
  String get qrOwnError => 'Это ваш QR-код. Отсканируйте код собеседника.';

  @override
  String get qrCameraPermissionError =>
      'Разрешите Amicus доступ к камере в настройках устройства, чтобы сканировать QR-коды.';

  @override
  String get qrCameraUnavailableError =>
      'Не удалось открыть камеру. Попробуйте ещё раз.';

  @override
  String get qrTryAgainButton => 'Попробовать ещё раз';

  @override
  String get qrScanAgainButton => 'Сканировать снова';

  @override
  String get qrDoneButton => 'Готово';

  @override
  String get copyTooltip => 'Скопировать';

  @override
  String get codeCopiedMessage => 'Код скопирован';

  @override
  String get createInviteCodeButton => 'Создать код приглашения';

  @override
  String get createNewCodeButton => 'Создать новый код';

  @override
  String get rotateInviteCodeTitle => 'Создать новый код?';

  @override
  String get rotateInviteCodeContent =>
      'Текущий код сразу перестанет работать. Тот, кому вы его уже отправили, воспользоваться им не сможет.';

  @override
  String get haveCodeSectionTitle => 'У меня есть код';

  @override
  String get inviteCodeLabel => 'Код приглашения';

  @override
  String get inviteCodeRequiredError => 'Введите код приглашения';

  @override
  String get inviteCodeNotFoundError =>
      'Код приглашения не найден. Проверьте его и попробуйте ещё раз.';

  @override
  String get inviteCodeAlreadyUsedError =>
      'Этот код приглашения уже использован.';

  @override
  String get ownInviteCodeError =>
      'Это ваш собственный код — отправьте его кому-нибудь другому.';

  @override
  String get activateButton => 'Активировать';

  @override
  String get myConnectionsTitle => 'Мои знакомые';

  @override
  String get failedToLoadConnectionsError =>
      'Не удалось загрузить список. Попробуйте ещё раз.';

  @override
  String get noConnectionsYetMessage =>
      'Пока нет знакомых — активируйте код или создайте свой выше';

  @override
  String nowConnectedWithMessage(String name) {
    return 'Вы теперь знакомы с $name';
  }

  @override
  String get favoriteFriendTooltip => 'В избранное';

  @override
  String get unfavoriteFriendTooltip => 'Убрать из избранного';

  @override
  String get muteFriendTooltip => 'Заглушить';

  @override
  String get unmuteFriendTooltip => 'Включить обратно';

  @override
  String muteFriendTitle(String name) {
    return 'Заглушить $name?';
  }

  @override
  String get muteFriendContent =>
      'Их посты перестанут показываться в вашей ленте. Знакомство не разорвётся.';

  @override
  String get muteButton => 'Заглушить';

  @override
  String get blockFriendTooltip => 'Заблокировать';

  @override
  String blockFriendTitle(String name) {
    return 'Заблокировать $name?';
  }

  @override
  String get blockFriendContent =>
      'Ни вы, ни он не будете видеть посты друг друга. Знакомство не разорвётся.';

  @override
  String get blockButton => 'Заблокировать';

  @override
  String get unblockButton => 'Разблокировать';

  @override
  String get connectionRequestsTitle => 'Заявки в знакомые';

  @override
  String get connectionRequestSubtitle => 'Хочет добавить вас в знакомые';

  @override
  String get connectionRequestUnknownName =>
      'Кто-то, с кем у вас больше нет общей комнаты';

  @override
  String get acceptRequestTooltip => 'Принять';

  @override
  String get declineRequestTooltip => 'Отклонить';

  @override
  String get failedToAnswerRequestError =>
      'Не удалось ответить на заявку. Попробуйте ещё раз.';

  @override
  String get askToConnectTooltip => 'Позвать в знакомые';

  @override
  String get connectionRequestPendingLabel => 'Заявка отправлена';

  @override
  String connectionRequestSentMessage(String name) {
    return 'Заявка отправлена: $name';
  }

  @override
  String connectionRequestMutualMessage(String name) {
    return '$name тоже звал(а) вас — теперь вы знакомые';
  }

  @override
  String get failedToRequestConnectionError =>
      'Не удалось отправить заявку. Попробуйте ещё раз.';

  @override
  String get blockedUsersTooltip => 'Заблокированные';

  @override
  String get blockedUsersTitle => 'Заблокированные';

  @override
  String get noBlockedUsersMessage => 'Вы никого не заблокировали';

  @override
  String get publishButton => 'Опубликовать';

  @override
  String get editPostTitle => 'Редактировать пост';

  @override
  String get editButton => 'Редактировать';

  @override
  String get whatsNewHint => 'Что нового?';

  @override
  String get postVisibilityLabel => 'Кому виден пост';

  @override
  String get visibilityConnectionsLabel => 'Всем знакомым';

  @override
  String get visibilityFavoritesLabel => 'Только избранным';

  @override
  String get visibilityConnectionsDescription =>
      'Пост увидят все ваши знакомые.';

  @override
  String get visibilityFavoritesDescription =>
      'Пост увидят только те, кого вы добавили в избранное. Они об этом не узнают.';

  @override
  String get visibilityFavoritesBadge => 'Только избранные';

  @override
  String get addMediaButton => 'Добавить фото или видео';

  @override
  String get removeMediaTooltip => 'Убрать';

  @override
  String get playVideoTooltip => 'Воспроизвести видео';

  @override
  String get mediaLimitMessage => 'Можно добавить до 20 фото или видео';

  @override
  String get videoTooLongError => 'Видео должно быть короче 60 секунд';

  @override
  String get videoTooLargeError => 'Видео должно быть меньше 100 МБ';

  @override
  String get failedToAddMediaError => 'Некоторые файлы не удалось добавить';

  @override
  String get unsupportedImageFormatError =>
      'Формат изображения не поддерживается. Подойдут JPEG, PNG, WebP или HEIC.';

  @override
  String get unsupportedVideoFormatError =>
      'Формат видео не поддерживается. Подойдут MP4, MOV, M4V, 3GP, WebM или MKV.';

  @override
  String get addTextOrPhotoError => 'Добавьте текст, фото или видео';

  @override
  String get failedToPublishError =>
      'Не удалось опубликовать. Попробуйте ещё раз.';

  @override
  String get failedToSaveChangesError =>
      'Не удалось сохранить изменения. Попробуйте ещё раз.';

  @override
  String get deletePostTitle => 'Удалить пост?';

  @override
  String get deletePostContent =>
      'Пост, медиа и комментарии к нему будут удалены.';

  @override
  String get failedToLoadFeedError =>
      'Не удалось загрузить ленту. Попробуйте ещё раз.';

  @override
  String get failedToDeletePostError =>
      'Не удалось удалить пост. Попробуйте ещё раз.';

  @override
  String get noPostsYetMessage =>
      'Пока нет постов от знакомых. Добавьте знакомых или напишите первым.';

  @override
  String get addConnectionsButton => 'Добавить знакомых';

  @override
  String get postsTitle => 'Посты';

  @override
  String get noProfilePostsYetMessage => 'Пока нет постов';

  @override
  String get likeTooltip => 'Нравится';

  @override
  String get neutralTooltip => 'Нейтрально';

  @override
  String get dislikeTooltip => 'Не нравится';

  @override
  String get failedToLoadProfileError =>
      'Не удалось загрузить профиль. Попробуйте ещё раз.';

  @override
  String get editNameTitle => 'Изменить имя';

  @override
  String get failedToSaveNameError =>
      'Не удалось сохранить имя. Попробуйте ещё раз.';

  @override
  String get addPhotoButton => 'Добавить фото';

  @override
  String get reorderPhotosButton => 'Порядок фото';

  @override
  String get deletePhotoButton => 'Удалить фото';

  @override
  String get reorderPhotosTitle => 'Порядок фото';

  @override
  String get deletePhotosTitle => 'Удаление фото';

  @override
  String get photoLimitMessage => 'Можно добавить до 80 фото';

  @override
  String get failedToLoadPhotosError =>
      'Не удалось загрузить фото. Попробуйте ещё раз.';

  @override
  String get failedToAddPhotosError =>
      'Не удалось добавить фото. Попробуйте ещё раз.';

  @override
  String get failedToReorderPhotosError =>
      'Не удалось изменить порядок. Попробуйте ещё раз.';

  @override
  String get failedToDeletePhotosError =>
      'Не удалось удалить фото. Попробуйте ещё раз.';

  @override
  String get deletePhotosConfirmTitle => 'Удалить выбранные фото?';

  @override
  String get deletePhotosConfirmContent =>
      'Выбранные фото будут удалены без возможности восстановления.';

  @override
  String get commentsTitle => 'Комментарии';

  @override
  String get deleteCommentTitle => 'Удалить комментарий?';

  @override
  String get noCommentsYetMessage => 'Пока нет комментариев';

  @override
  String get writeCommentHint => 'Написать комментарий...';

  @override
  String get writeReplyHint => 'Написать ответ...';

  @override
  String get replyButton => 'Ответить';

  @override
  String get cancelReplyTooltip => 'Отменить ответ';

  @override
  String replyingToLabel(String name) {
    return 'Ответ: $name';
  }

  @override
  String inReplyToLabel(String name) {
    return 'В ответ: $name';
  }

  @override
  String get deletedCommentPlaceholder => 'Комментарий удалён';

  @override
  String get failedToLoadCommentsError =>
      'Не удалось загрузить комментарии. Попробуйте ещё раз.';

  @override
  String get failedToDeleteCommentError =>
      'Не удалось удалить комментарий. Попробуйте ещё раз.';

  @override
  String get failedToSendCommentError =>
      'Не удалось отправить. Попробуйте ещё раз.';

  @override
  String commentsTruncatedNotice(int count) {
    return 'Показаны первые $count комментариев. Более новые не показаны.';
  }

  @override
  String get connectionKnownLessThanDay => 'Знакомы меньше дня';

  @override
  String connectionKnownDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days дня',
      many: '$days дней',
      few: '$days дня',
      one: '$days день',
    );
    return 'Знакомы $_temp0';
  }

  @override
  String connectionKnownMonths(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: '$months месяца',
      many: '$months месяцев',
      few: '$months месяца',
      one: '$months месяц',
    );
    return 'Знакомы $_temp0';
  }

  @override
  String connectionKnownYears(int years) {
    String _temp0 = intl.Intl.pluralLogic(
      years,
      locale: localeName,
      other: '$years года',
      many: '$years лет',
      few: '$years года',
      one: '$years год',
    );
    return 'Знакомы $_temp0';
  }

  @override
  String connectionSummary(String duration, String date) {
    return '$duration\nс $date';
  }

  @override
  String connectionSinceDate(String date) {
    return 'с $date';
  }

  @override
  String get settingsTooltip => 'Настройки';

  @override
  String get appearanceSectionTitle => 'Оформление';

  @override
  String get accentColorLabel => 'Акцентный цвет';

  @override
  String get accentHexLabel => 'HEX-код цвета';

  @override
  String get accentVioletLabel => 'Фиолетовый';

  @override
  String get accentBlueLabel => 'Синий';

  @override
  String get accentTealLabel => 'Бирюзовый';

  @override
  String get accentAmberLabel => 'Янтарный';

  @override
  String get accentRoseLabel => 'Розовый';

  @override
  String get appearanceDefaultLabel => 'По умолчанию';

  @override
  String get feedWallpaperLabel => 'Обои ленты';

  @override
  String get chatWallpaperLabel => 'Обои чата';

  @override
  String get wallpaperPhotoLabel => 'Фото из галереи';

  @override
  String get wallpaperPersonalLabel => 'Только для меня';

  @override
  String get wallpaperForBothLabel => 'Для обоих участников';

  @override
  String get wallpaperForEveryoneLabel => 'Для всех участников';

  @override
  String get wallpaperPickLabel => 'Выбрать фото';

  @override
  String get wallpaperPickPersonalLabel => 'Выбрать фото только для себя';

  @override
  String get wallpaperPickForBothLabel => 'Выбрать фото для обоих';

  @override
  String get wallpaperPickForEveryoneLabel => 'Выбрать фото для всех';

  @override
  String get wallpaperResetLabel => 'Вернуть стандартные обои';

  @override
  String get wallpaperClearPersonalLabel => 'Убрать личные обои';

  @override
  String get wallpaperClearSharedLabel => 'Убрать общие обои';

  @override
  String get wallpaperSaveError =>
      'Не удалось изменить обои. Попробуйте ещё раз.';

  @override
  String get themeLabel => 'Тема';

  @override
  String get themeLightLabel => 'Светлая';

  @override
  String get themeDarkLabel => 'Тёмная';

  @override
  String get navigationStyleLabel => 'Навигация';

  @override
  String get navigationFloatingLabel => 'Плавающая';

  @override
  String get navigationClassicLabel => 'Классическая';

  @override
  String get aboutTitle => 'О приложении Amicus';

  @override
  String get authWelcomeMessage => 'Чуть ближе к своим.';

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get notificationsSectionTitle => 'Уведомления';

  @override
  String get notifyAppUpdatesLabel => 'Анонсы обновлений приложения';

  @override
  String get notifyFavoritesLabel => 'Посты избранных друзей';

  @override
  String get notifyCommentsLabel => 'Комментарии к вашим постам и ответы вам';

  @override
  String get notifyDigestLabel => 'Подборка постов от остальных знакомых';

  @override
  String get notifyInactiveLabel => 'Напоминания после недели без постов';

  @override
  String get failedToLoadSettingsError =>
      'Не удалось загрузить настройки. Попробуйте ещё раз.';

  @override
  String get failedToSaveSettingsError =>
      'Не удалось сохранить. Попробуйте ещё раз.';

  @override
  String appVersionLabel(String version, String build) {
    return 'Версия $version ($build)';
  }

  @override
  String get languageSectionTitle => 'Язык';

  @override
  String get languageSystemLabel => 'Как в системе';

  @override
  String get accountSectionTitle => 'Аккаунт';

  @override
  String get signOutButton => 'Выйти';

  @override
  String get signOutDialogTitle => 'Выйти?';

  @override
  String get signOutDialogContent =>
      'Чтобы снова пользоваться приложением, понадобится войти заново.';

  @override
  String get failedToSignOutError => 'Не удалось выйти. Попробуйте ещё раз.';

  @override
  String get deleteAccountLabel => 'Удалить аккаунт';

  @override
  String get deleteAccountDialogTitle => 'Удалить аккаунт?';

  @override
  String get deleteAccountDialogContent =>
      'Это необратимо: профиль, посты, комментарии и знакомства будут удалены навсегда. Отменить не получится.';

  @override
  String get failedToDeleteAccountError =>
      'Не удалось удалить аккаунт. Попробуйте ещё раз.';

  @override
  String get roomsTitle => 'Комнаты';

  @override
  String get roomFallbackName => 'Комната';

  @override
  String get noRoomsYetMessage =>
      'Пока нет ни одной комнаты. Комната — это отдельный чат для тех, кого вы в неё позвали.';

  @override
  String get newRoomTitle => 'Новая комната';

  @override
  String get createRoomButton => 'Создать комнату';

  @override
  String get failedToLoadRoomsError =>
      'Не удалось загрузить комнаты. Попробуйте ещё раз.';

  @override
  String get selectRoomMembersMessage =>
      'Выберите, кого позвать. Один человек — комната на двоих, и её уже нельзя будет расширить.';

  @override
  String get pickAtLeastOneMemberError => 'Выберите хотя бы одного человека.';

  @override
  String get roomNameLabel => 'Название комнаты';

  @override
  String get roomNameHint => 'Оставьте пустым — будут имена участников';

  @override
  String get failedToCreateRoomError =>
      'Не удалось создать комнату. Попробуйте ещё раз.';

  @override
  String get notYourConnectionError =>
      'Добавить в комнату можно только своих знакомых.';

  @override
  String get roomMembersTitle => 'Участники';

  @override
  String roomMembersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count участника',
      many: '$count участников',
      few: '$count участника',
      one: '$count участник',
    );
    return '$_temp0';
  }

  @override
  String get roomOwnerLabel => 'Владелец';

  @override
  String get addMemberButton => 'Добавить участника';

  @override
  String get noConnectionsToAddMessage =>
      'Все ваши знакомые уже в этой комнате.';

  @override
  String get removeMemberTooltip => 'Исключить из комнаты';

  @override
  String removeMemberDialogTitle(String name) {
    return 'Исключить $name?';
  }

  @override
  String get removeMemberDialogContent =>
      'Лента комнаты станет ему недоступна. Позже его можно добавить снова.';

  @override
  String get failedToUpdateRoomMembersError =>
      'Не удалось изменить состав комнаты. Попробуйте ещё раз.';

  @override
  String get renameRoomTitle => 'Переименовать комнату';

  @override
  String get failedToRenameRoomError =>
      'Не удалось переименовать комнату. Попробуйте ещё раз.';

  @override
  String get leaveRoomButton => 'Выйти из комнаты';

  @override
  String get leaveRoomDialogTitle => 'Выйти из комнаты?';

  @override
  String get leaveRoomDialogContent =>
      'Комната пропадёт из списка, а её переписка станет недоступна. Вернуть вас сможет только владелец.';

  @override
  String get leaveDirectRoomDialogContent =>
      'Эта комната — вы вдвоём, поэтому она исчезнет у обоих вместе со всей перепиской.';

  @override
  String get failedToLeaveRoomError =>
      'Не удалось выйти из комнаты. Попробуйте ещё раз.';

  @override
  String get roomNotificationsLabel => 'Уведомления';

  @override
  String get roomNotificationsDescription =>
      'Пуши о новых сообщениях в этой комнате. Непрочитанные считаются в любом случае.';

  @override
  String get roomMutedLabel => 'Уведомления выключены';

  @override
  String get failedToUpdateRoomNotificationsError =>
      'Не удалось изменить уведомления. Попробуйте ещё раз.';

  @override
  String get roomChatTitle => 'Чат';

  @override
  String get mediaMessagePreview => 'Фото';

  @override
  String get chatDateSeparatorToday => 'Сегодня';

  @override
  String get chatDateSeparatorYesterday => 'Вчера';

  @override
  String get chatOriginalMessageUnavailableLabel =>
      'Оригинал сообщения недоступен';

  @override
  String get typingStatus => 'печатает…';

  @override
  String someoneTypingStatus(String name) {
    return '$name печатает…';
  }

  @override
  String severalTypingStatus(int count) {
    return '$count печатают…';
  }

  @override
  String get onlineStatus => 'в сети';

  @override
  String onlineCountStatus(int count) {
    return '$count в сети';
  }

  @override
  String get messageHint => 'Сообщение';

  @override
  String get sendMessageTooltip => 'Отправить';

  @override
  String get voiceMessageLabel => 'Голосовое сообщение';

  @override
  String get voiceRecord => 'Записать голосовое сообщение';

  @override
  String get voiceFinishRecording => 'Завершить запись';

  @override
  String get voiceCancelRecording => 'Отменить запись';

  @override
  String get voiceDeleteDraft => 'Удалить запись';

  @override
  String get voiceCaptionHint => 'Добавить подпись';

  @override
  String get voiceReplyDraft => 'Ответ на сообщение';

  @override
  String get voicePlay => 'Воспроизвести голосовое сообщение';

  @override
  String get voicePause => 'Приостановить голосовое сообщение';

  @override
  String get voicePlaybackSpeed => 'Скорость воспроизведения';

  @override
  String get voiceMicrophoneDenied =>
      'Разрешите доступ к микрофону в настройках, чтобы записать голосовое сообщение.';

  @override
  String get voiceTooShort =>
      'Запись слишком короткая. Попробуйте записать ещё раз.';

  @override
  String get voiceRecordError =>
      'Не удалось записать голосовое сообщение. Попробуйте ещё раз.';

  @override
  String get voiceDraftError =>
      'Не удалось сохранить черновик голосового на этом устройстве.';

  @override
  String get voicePlaybackError =>
      'Не удалось воспроизвести голосовое сообщение. Попробуйте ещё раз.';

  @override
  String voiceTrimAt(String time) {
    return 'Обрезать на $time';
  }

  @override
  String voiceSeekPosition(String time) {
    return 'Позиция воспроизведения $time';
  }

  @override
  String get attachMediaTooltip => 'Прикрепить фото или видео';

  @override
  String get removeAttachmentTooltip => 'Убрать вложение';

  @override
  String get noMessagesYetMessage =>
      'Здесь пока тихо. Напишите первое сообщение.';

  @override
  String get deletedMessageLabel => 'Сообщение удалено';

  @override
  String get editedMessageLabel => 'изменено';

  @override
  String get editingMessageLabel => 'Редактирование';

  @override
  String get cancelEditTooltip => 'Отменить редактирование';

  @override
  String get saveEditTooltip => 'Сохранить';

  @override
  String get deleteMessageDialogTitle => 'Удалить сообщение?';

  @override
  String get deleteMessageDialogContent =>
      'Оно исчезнет у всех в комнате, останется только пометка.';

  @override
  String get formerMemberLabel => 'Бывший участник';

  @override
  String get roomMessageStatusSentLabel => 'Отправлено';

  @override
  String get roomMessageStatusDeliveredLabel => 'Доставлено';

  @override
  String get roomMessageStatusReadLabel => 'Прочитано';

  @override
  String roomMessageReadCount(int read, int total) {
    return 'Прочитано $read/$total';
  }

  @override
  String roomMessageDeliveredCount(int delivered, int total) {
    return 'Доставлено $delivered/$total';
  }

  @override
  String get failedToLoadMessagesError =>
      'Не удалось загрузить сообщения. Попробуйте ещё раз.';

  @override
  String get failedToSendMessageError =>
      'Не удалось отправить. Попробуйте ещё раз.';

  @override
  String get failedToDeleteMessageError =>
      'Не удалось удалить сообщение. Попробуйте ещё раз.';

  @override
  String get failedToEditMessageError =>
      'Не удалось сохранить изменения. Попробуйте ещё раз.';

  @override
  String get editWindowPassedError =>
      'Сообщение можно изменить только в течение 48 часов после отправки.';

  @override
  String get notifyRoomMessagesLabel => 'Сообщения в комнатах';

  @override
  String get roomAvatarLabel => 'Аватарка комнаты';

  @override
  String get changeRoomAvatarButton => 'Сменить аватарку';

  @override
  String get removeRoomAvatarButton => 'Убрать аватарку';

  @override
  String get failedToUpdateRoomAvatarError =>
      'Не удалось изменить аватарку комнаты. Попробуйте ещё раз.';

  @override
  String get reportButton => 'Пожаловаться';

  @override
  String get reportSheetTitle => 'Пожаловаться';

  @override
  String get reportSheetSubtitle =>
      'Мы посмотрим и решим, что с этим делать. Автор не узнает, кто пожаловался.';

  @override
  String get reportReasonSpam => 'Спам или реклама';

  @override
  String get reportReasonHarassment => 'Травля или оскорбления';

  @override
  String get reportReasonHate => 'Ненависть и вражда';

  @override
  String get reportReasonViolence => 'Насилие или угрозы';

  @override
  String get reportReasonSexual => 'Откровенный контент';

  @override
  String get reportReasonIllegal => 'Противозаконное';

  @override
  String get reportReasonOther => 'Другое';

  @override
  String get reportNoteLabel => 'Что случилось (необязательно)';

  @override
  String get reportSubmitButton => 'Отправить жалобу';

  @override
  String get reportSentMessage => 'Жалоба отправлена. Спасибо.';

  @override
  String get reportAlreadySentMessage => 'Вы уже жаловались на это.';

  @override
  String get failedToReportError =>
      'Не удалось отправить жалобу. Попробуйте ещё раз.';

  @override
  String writeRestrictedError(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Публиковать пока нельзя — ограничение действует до $dateString.';
  }

  @override
  String connectionActionsTooltip(String name) {
    return 'Действия: $name';
  }

  @override
  String get managePhotosTitle => 'Фотографии профиля';
}
