# Edveo mobile app — Design system

Written 10 Dec 2026 from the app's own code. The source of truth is the code in
`lib/core/theme/` and `lib/core/widgets/`. If this file and the code disagree, the code wins:
fix this file.

This replaces, for this app, the older `Documentation-ubotz2.0/docs/UI-UX/EDVEO-Mobile-Design-System.md`,
which says the brand colour is blue `#2563EB`. The app uses violet `#6154D9`.

## Where things live

| File | What it holds |
| --- | --- |
| `lib/core/theme/edveo_colors.dart` | `EdveoColors`: brand, text, surface, border and tint colours |
| `lib/core/theme/edveo_typography.dart` | `EdveoTypography`: named text styles |
| `lib/core/theme/edveo_metrics.dart` | `EdveoMetrics`: spacing, sizes, radii, motion |
| `lib/core/theme/workspace_theme.dart` | `buildWorkspaceTheme()`: the Material 3 theme (buttons, inputs, nav bar, app bar) |
| `lib/core/widgets/workspace_widgets.dart` | `WorkspaceCard`, `WorkspaceEmpty`, `WorkspaceState`, `workspaceInput`, error messages |
| `lib/core/widgets/course_cover.dart` | `CourseCover`: course image with placeholder |
| `lib/core/widgets/edveo_brand.dart`, `edveo_brand_header.dart` | Logo and header |
| `lib/core/widgets/edveo_search_field.dart` | Search field (academy search) |

## Colour

### Brand

| Token | Value | Use |
| --- | --- | --- |
| `EdveoColors.brandPrimary` / `workspaceBlue` | `#6154D9` violet | Filled buttons, selected tab, links, icons in empty states |
| `brandPrimaryHover` | `#5143C3` | Pressed / hover |
| `brandPrimarySoft` | `#6154D9` at 12% | Soft backgrounds behind brand icons |
| Nav indicator | `#EDEBFC` | Pill behind the selected bottom tab |
| Cover placeholder | `#EDEBFA` | Course cover while loading or missing |

`workspaceBlue` is named "blue" but is the same violet. Use `EdveoColors.brandPrimary` in new code.

### Neutrals

| Token | Value | Use |
| --- | --- | --- |
| `textPrimary` / `workspaceInk` | `#171820` | Titles and body text |
| `textSecondary` | `#6B7280` | Supporting text, placeholders |
| `textFaint` | `#737482` | Section eyebrows (small caps labels) |
| Nav label (unselected) | `#666775` | Bottom tab icons and labels |
| `background` / `workspaceBackground` | `#F7F7FA` | Page background |
| `surface` | `#FFFFFF` | Cards, inputs, bottom nav |
| `border` / `divider` | `#E5E7EB` | Hairlines |
| Card border | `#E8E8EF` | `WorkspaceCard` outline and dividers |
| Control border | `#DCDDE7` | Outlined buttons and inputs |
| `borderStrong` | `#9CA3AF` | Focused or emphasised borders |

### Status

There are no status tokens yet; screens use these values directly. Keep to them.

| Meaning | Text / icon | Soft background |
| --- | --- | --- |
| Success, paid, present | `#16A34A` (`accentGreen`) | `#16A34A` at 8% (`accentGreenSoft`) |
| Error, overdue, absent | `#DC2626` | `#FEF2F2` |
| Warning, due soon | `#D97706` | `#FEF3C7` |

### Academy tints

`EdveoColors.tintForSlug(slug)` picks one of six colours for an academy's avatar from its slug:
`#6154D9`, `#7C3AED`, `#16A34A`, `#F97316`, `#DC2626`, `#0891B2`. Use it only for avatars and
initials, never for buttons.

## Typography

One font family, `EdveoSans`, bundled as Roboto (Regular 400, Medium 500, Bold 700, Black 900) in
`assets/fonts/` so text looks the same offline.

| Style | Size | Weight | Colour | Use |
| --- | --- | --- | --- | --- |
| App bar title (theme) | 22 | 700 | ink | Top of each page |
| `screenH1` | 24 | 700, -0.4 tracking | ink | Big page heading (welcome, search) |
| Empty-state title | 20 | 800 | ink | `WorkspaceEmpty` |
| `cardTitle` | 15 | 600 | ink | Card and list item titles |
| `inputValue` | 15 | 400 | ink | Text typed in fields |
| Filled button (theme) | 15 | 700 | white | Main actions |
| Outlined button (theme) | 14 | 600 | ink | Secondary actions |
| `screenSub` | 13.5 | 400 | secondary | Line under a heading |
| `footerText` / `footerLink` | 13 | 400 / 600 | secondary / brand | Footers and inline links |
| `cardMeta` | 12.5 | 400 | secondary | Dates, counts, small details |
| `sectionEyebrow` | 11 | 600, 1.0 tracking | faint | Small labels above sections |
| Nav label (theme) | 11 | 700 selected / 500 | brand / grey | Bottom tabs |

Body text in empty states uses line height 1.5.

## Spacing and size

| Token | Value |
| --- | --- |
| Page side padding | 20 |
| Small / medium section gap | 8 / 16 |
| Gap between list cards | 10 |
| Card padding (`WorkspaceCard`) | 18 |
| Empty-state padding | 28 |
| Minimum touch target | 44 × 44 (buttons are 48 high or more) |
| Filled button | min height 52, padding 20 × 14 |
| Outlined button | min height 48 |
| Text field | padding 16 × 18, white fill |
| Search field | height 50 |
| Bottom nav bar | height 74, icons 23 |
| Avatar | 42 |

## Shape and depth

| Element | Corner radius |
| --- | --- |
| Buttons, inputs | 12 |
| Search field, small cards (`radiusCard`) | 14 |
| `WorkspaceCard` | 18 |
| Avatars | round |

Surfaces are flat: white cards with a 1 px border on the `#F7F7FA` page, no elevation. The app
bar and nav bar have elevation 0 and no tint. The only shadow is a very light one on the top
search result (`#111827` at 4%, blur 2, y 1).

## Motion

| Use | Duration | Curve |
| --- | --- | --- |
| List results appearing | 160 ms, each item 30 ms after the last | ease-out |
| Field focus change | 120 ms | default |

## Components

- **WorkspaceCard** — the standard card. White, 18 radius, `#E8E8EF` border, 18 padding.
- **WorkspaceState** — wraps any loaded data: spinner while loading, `WorkspaceEmpty` with
  "Try again" on error, the content when ready. Use it on every screen that loads from the server.
- **WorkspaceEmpty** — empty and error states: round soft-violet icon (radius 34), title, message,
  optional filled button.
- **workspaceInput(label, hint, helper)** — standard text field decoration.
- **showWorkspaceError / friendlyError** — turn server errors into one plain sentence in a
  snackbar. A 403 reads "This feature is not available for your account or plan."
- **CourseCover** — course image at 16:9 with a violet placeholder; used by both learner and
  creator course cards so they look the same.
- **EdveoSearchField** — the academy search box.
- **EdveoBrand / EdveoBrandHeader** — the logo and the header with it.
- **Bottom navigation** — Material 3 `NavigationBar`, styled by the theme. Learner: Home,
  My Learning, Live, Community, Account. Creator: Home, Products, Live, Audience, More.

## Writing in the app

- Plain, short sentences. Say what happened and what to do: "Could not connect. Check your
  connection and try again."
- Buttons say the action: "Try again", "Ask a doubt", "Save".
- Empty states say why it is empty and what fills it ("No topic data yet. It comes from test
  questions tagged to a topic.").

## Rules for new screens

1. Use `buildWorkspaceTheme()` defaults first: `FilledButton`, `OutlinedButton`, `TextField`,
   `NavigationBar` already look right with no extra styling.
2. Take colours from `EdveoColors` and sizes from `EdveoMetrics`. Don't type new hex values.
3. Wrap loaded content in `WorkspaceState`; use `WorkspaceEmpty` for empty lists.
4. Keep touch targets at 44 or more and test at 320 px width and with large text.
5. Camera and microphone start off in live classes.

## Known gaps (not yet consistent with this system)

- **Off-brand blues.** About 28 files, mostly in `features/teacher_standalone/` (home, students,
  quizzes, marking, intelligence, file manager, live session, course manager) plus
  `auth/presentation/login_screen.dart`, `role_router_screen.dart`, `student_home_screen.dart` and
  student exam widgets, hard-code `#1D4ED8`, `#2563EB` or `#4F46E5` instead of the violet brand.
- **Tailwind greys.** Many screens use `#111827`, `#6B7280`, `#9CA3AF`, `#F9FAFB` directly rather
  than the tokens above.
- **Two names for one colour.** `workspaceBlue` / `workspaceInk` / `workspaceBackground` duplicate
  `EdveoColors.brandPrimary` / `textPrimary` / `background`.
- **No status or dark-mode tokens.** Success, error and warning colours are typed per screen; the
  app has no dark theme.
