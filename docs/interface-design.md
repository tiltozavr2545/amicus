# Amicus interface

Amicus is a personal album and a conversation with people the reader knows.
Photographs, names and messages carry the identity. Color marks an action or a
state rather than covering the entire interface.

This guide describes the mobile interface in the current checkout.
See [performance.md](performance.md) for resource and lifecycle behavior and
the [console guide](../console/README.md#using-the-console) for the local admin interface.

## Tokens

| Role | Light | Dark |
| --- | --- | --- |
| Background, album page | `#F5F5F7` | `#1B1B1F` |
| Content surface | `#FFFFFF` | `#242429` |
| Text, graphite | `#25252B` | `#EFEFF3` |
| Supporting text | `#666670` | `#B9B8C2` |
| Primary action, default | `#6354A5` | `#C3B6F2` |
| Favorite, amber | `#88651E` | `#D9BB79` |

The base backgrounds, avatars, navigation selection and chat bubbles use
neutral grays. The primary accent marks actions, active icons, links and focus.
Appearance offers preset accents and a custom hex color. The selected color
generates accent roles for both light and dark mode. Amber identifies favorites.
Red marks destructive actions and errors. Selected reactions use semantic
colors. Unselected reactions remain neutral.

Sofia Sans is bundled locally with its OFL license. Semibold headings and
regular body text support both Russian and English. Body text has a 1.45 line
height; metadata uses the same family at a quieter size. Fonts never load from
the network.

## Layout

Reading and forms are left aligned, with a maximum width of 720 logical pixels
(480 for authentication). Mobile content keeps a 16–24 pixel gutter. Posts use
rounded cards with a thin outline and a 16-pixel gap. The feed starts below the
compact brand signature in the app bar. Own and Connection profiles share the
same title, avatar, name, divider and post list. The avatar and name stack on
narrow screens. On the owner's profile, the top bar opens name editing and
Settings. Rooms use two-line previews, dates and a stronger weight for unread
conversations. Connections keep a compact invitation
disclosure above the people list. It
opens automatically for an empty list, and otherwise leaves room for people.
The **Invite** section offers **Show QR code** and **Scan QR code** alongside the
controls for creating and entering an invite code. Each QR action opens a
separate screen with a centered code or camera preview. The displayed code
uses a white background in both themes for optical contrast.
Relationship actions live in one trailing overflow menu with explicit labels.
Small, noninteractive marks beside the name identify favorite, muted and blocked
states. Profile photo tools live in a bottom sheet opened by the camera control on the avatar;
tapping the photograph itself still opens the viewer.

```text
Amicus                          Settings
  avatar  author                   menu
          date
  text / photo
  reactions                     replies

  feed   write   rooms   people   me
```

```text
                       Profile
  photograph          name
  --------------------------------
  Posts
    cards
```

```text
Settings
  Notifications
    source                         switch
  Appearance
    Navigation                    choice
    Language                      choice
    Theme                         choice
    Accent color                  picker
    Feed wallpaper                gallery
  Account
    Sign out
    Delete account
  About / version
```

## Review against the brief

Replacing teal with another fully tinted palette would preserve the original
problem: too much color on every screen. Reading surfaces and supporting text
stay neutral, while photographs, names and messages carry the identity. Colorful
profile panels and avatar placeholders were removed. Own chat messages use a slightly stronger neutral surface;
alignment and bubble tails also identify the sender. The active navigation
surface is neutral glass, with color restricted to the active icon. The compose
destination uses the standard plus symbol.

Authentication pairs a horizontal brand signature with a bounded form. Post
composition uses a spacious writing sheet instead of a short outlined field.
Chat headers pair the conversation avatar with its name and presence; chat and
comment inputs sit in a separate neutral tray. Settings group related controls
on shared surfaces, with headings outside; account actions form their own group.

The circle-of-people mark stays the identifying element. Its original authored
foreground is preserved byte for byte.
`python3 scripts/generate-branding.py` generates the Android launcher
backgrounds and iOS icon sizes (Pillow required). The launcher background
uses a diagonal gradient from deep violet (`#30234E`) to the theme's primary
accent (`#6354A5`). The in-app mark has a transparent background and follows
the theme. Android keeps its separate, heavier notification vector. Launch
screens use a neutral background. Original launch artwork is retained.

The shared theme reaches authentication, feed, comments, post creation/editing,
both profiles, galleries and gallery tools, Connections, blocked users, room
lists, room creation/details, chat, settings, reports and confirmation sheets.
Full-screen media keeps its black viewing surface. Forms, dialogs and buttons
share consistent controls, with visible focus and accessible tap targets.
Overflow menus, settings dropdowns and dialogs use a 24 dp corner radius.
Modal bottom sheets use the same radius on their top corners.

## Interaction

Floating and classic navigation remain available in Settings. The floating
bar keeps synchronized page gestures and its restrained glass selection.
Reduced motion skips settling animations and jumps directly to quoted messages
in chat. Full-screen photos fade at their final
viewport size, with bounded decoding and fourfold zoom. Videos pause when their
slide/tab is hidden or the app leaves the foreground; return does not autoplay.
Secondary screens cover the shell;
scroll tails clear floating navigation and the device safe area.

Feed notifications open the latest posts at the top of the feed. In chat,
incoming messages keep the reading position while someone browses older
messages. Pull down in Connections to reload the people list and incoming
requests. Uploading profile photos makes the first selected photo the avatar.

Profile links include the author area of a post, the full Connection row, the
direct-chat header and incoming author names in group chats. Direct chats use
bubble alignment to identify the sender. Group author links fit their text,
so short messages keep a compact bubble. Menus, reactions and relationship
controls remain independent targets. Settings show cached notification
preferences and refresh them in place. Saved theme, accent, language and
navigation are applied before the first frame. Failed changes restore the last
saved choice. Feed and chat wallpapers sit behind the post list or message
history. The photo is blended into the theme background so cards, message
bubbles and the composer retain their own surfaces. New posts restore
their local draft when reopened, including audience and attachment order. The
storage and navigation behavior is documented in
[client-architecture.md](client-architecture.md).

## Local previews

Run the interface layout tests from `app/` to capture previews.

```sh
flutter test --dart-define=AMICUS_PREVIEW_DIR=/private/tmp/amicus-preview test/interface_layout_test.dart
```

All people and content in these fixtures are fictional. Layout checks cover
both themes at 320, 390 and 800 logical pixels, with enlarged Russian text on
the narrow and wide variants. They compare the two profile layouts and check
narrow authentication forms, keyboard clearance and secondary navigation.
Send icons must maintain a contrast ratio of at least 4.5 against the filled
button in both themes.
