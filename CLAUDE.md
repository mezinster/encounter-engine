# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Ruby on Rails 8 web app for running urban "encounter" games — teams register, join a game, and
race through levels by answering location-based puzzle codes. It was ported from Merb 1.1 (see
`git log` before this port's commits); the framework, vendored submodules, and Merb conventions
are gone. This is a plain, current Rails app — Rails idioms apply.

## Setup

```bash
bundle install
bin/rails db:setup db:test:prepare
```

libvips is a **system library**, not a gem — `bundle install` succeeds without it, and uploads
cannot work without it. **The package name differs by distribution**, and getting it wrong reads
as "libvips is unavailable" rather than "you typed the wrong package":

```bash
sudo apt-get install -y libvips42t64 libheif1 libheif-plugin-libde265   # Ubuntu 24.04 "noble" and later
sudo apt-get install -y libvips42   libheif1                           # Debian bookworm — what the Dockerfile installs
```

Ubuntu renamed the library package in its 64-bit `time_t` transition, so on noble `libvips42` has
no candidate at all and `apt-get` answers *"Unable to locate package"*. This bit a real session:
the instruction here originally said `libvips42` for both, was reviewed twice, and was correct —
for the container. The error existed only at the seam between the image and a developer's machine.

`libheif1` is the HEIC half specifically, and it is not optional in practice: libvips can be built
without HEIC, a photo from any iPhone arrives as HEIC, and HEIC is the one in-scope upload format
that needs converting. **On Ubuntu, `libheif1` alone is not enough either**: newer libheif ships its
codecs as separate plugin packages, and `libheif1` on its own pulls in only the AV1 ones — HEIC is
HEVC, not AV1. Without `libheif-plugin-libde265` too, the `.heic` loader module still registers
(so anything that only checks *registration* reports success), but every real decode fails. This
bit a real session the same way the package-name issue above did: `Vips.get_suffixes.include?(".heic")`
and `Vips::Operation.new("heifload")` both said "HEIC ok" on a machine that could not decode a
single HEIC byte. Debian's `libheif1` does not split this way, which is why it is not listed above
for Debian — verify locally regardless, since "should be fine" is exactly what went wrong:

```bash
ruby -e '
  require "vips"
  Vips::Image.new_from_file("spec/fixtures/files/photo.heic").write_to_buffer(".jpg")
  puts "HEIC decode ok"
'   # must print "HEIC decode ok", not raise Vips::Error
```

Run from the repository root, after cloning, so the fixture path resolves. A registration check
(`Vips.get_suffixes.include?(".heic")`) is not a substitute for this: it can be true while the line
above still raises.

Without libvips at all, `spec/image_processing_spec.rb` fails on purpose: it **raises** rather than
skips, so a missing libvips shows up as a red build instead of a quietly-pending example — see that
spec and the `shared.countdown.*` note under Testing for the same pattern. Without *HEIC* support
specifically, one conversion example in `spec/models/game_file_upload_spec.rb` skips locally and
**raises in CI**, since the shipped image is built with libheif and the `app-image` job proves it.

Ruby is pinned to **3.3.14** (`.ruby-version`, `Gemfile`, `Dockerfile`, the CI containers and every `setup-ruby` step), installed via rbenv, and is **not on
`PATH` in non-login shells**. Prefix commands with:

```bash
export PATH="$HOME/.rbenv/bin:$HOME/.rbenv/shims:$PATH"
```

`config/database.yml` is committed and points development/test at sqlite (`db/development.sqlite3`,
`db/test.sqlite3`); production uses Postgres via `DATABASE_URL`. Neither sqlite file is in the
repository — `db:setup`/`db:test:prepare` create them from `db/schema.rb`.

## Commands

```bash
bundle exec cucumber                                       # full feature suite — the acceptance gate
bundle exec cucumber features/games/create-game.feature     # single feature
bundle exec rspec                                           # all specs (no path argument needed)
bundle exec rspec spec/models/game_passing/check_answer_spec.rb   # single spec file
bin/rails server                                             # dev server, port 3000
bin/rails db:migrate                                         # migrations (db/migrate/*, standard Rails)
bin/rails zeitwerk:check                                     # autoloading sanity check
```

`RAILS_ENV` is the standard Rails environment switch (`development`, `test`, `production`).

## The acceptance-suite rule

`features/**/*.feature` files are the contract this port was validated against — byte-identical to
what the original Merb app passed, scenario for scenario. **Never edit a `.feature` file**, not
even whitespace, regardless of how compelling the reason seems. If a feature looks wrong, that is
a signal to look harder at the implementation, or to raise it as a separate, explicit decision —
not to "fix" the spec. Step definitions (`features/*/steps/*_steps.rb`, `features/support/env.rb`)
are fair game.

**Which files the freeze covers.** All 59, but for two different reasons, and the distinction
decides whether an edit needs the owner's authorisation:

  * **The 58 inherited Russian files** are the Merb contract. "Byte-identical to what the original
    app passed" is a claim anyone can check mechanically with `git diff` against the pre-port
    revision, and that check is the whole value — it is what separates "the port preserved
    behaviour" from "the app and its spec drifted toward each other." Editing one takes an explicit,
    recorded decision by the repository owner. The three below are the only ones so far.
  * **One file this port wrote itself** — `features/i18n/switch-language.feature`, English, added
    2026-08-04 in `6d554a8` for the locale switcher, which is platform behaviour the Merb app never
    had. It has no pre-port ancestor, so there is nothing for it to be identical *to* and no owner
    authorisation to obtain; it changes under ordinary review, like any other test this repository
    owns. It has been edited once, in `d802659`, where review found the scenario was guarding a bug
    that did not exist and repurposed it onto a real one. That is not a fourth amendment and is not
    counted as one. A new `.feature` file written by this repository joins this set; adding one is
    not an amendment either.

What does **not** vary by provenance: no `.feature` file of either set is edited to make a failing
test pass. On an inherited file that is a contract breach; on a port-authored one it is the same
mistake wearing different clothes — deleting a requirement and booking it as a fix.

**Three authorised exceptions exist so far.** On 2026-08-06 the repository owner explicitly authorised
amending `features/games/user-profile-view-and-edit.feature` to drop the ICQ and Jabber fields,
which were retired from the product along with their database columns (see
`docs/superpowers/specs/2026-08-06-profiles-and-games-list-design.md` §2.3). Four scenarios lost
their ICQ/Jabber steps and table rows; the two step definitions that carried those arguments were
narrowed to match. The scenario count did not change — 234 before and after — and the step total
fell by 4, which is exactly the four `ввожу ... в поле` lines removed.

On 2026-08-07 the repository owner explicitly authorised a second amendment, to the same file:
the "Изменение пароля пользователя" scenario in `user-profile-view-and-edit.feature` gained one
step, `Если ввожу "testpass" в поле "Текущий пароль"`, immediately before the existing
new-password steps. This is because the profile form now requires the current password before
accepting a new one (CWE-620, task 2 of the 2026-08-07 security-account-protection plan): the
form previously let anyone with a logged-in browser set a new password with no verification of
the old one, and this app has no password-reset flow — a later task in that same plan (task 5)
adds one — so an unverified change was a permanent, unrecoverable takeover for the legitimate
owner. The scenario count did not change — 234 before and after — and the step total rose by 1,
from 2358 to 2359, which is exactly the one step added.

On 2026-08-08 the repository owner explicitly authorised a third amendment, a product redesign of
signup rather than a fix from a security review: registration no longer collects a password at
all (nickname and email only) — the server generates the first one, the welcome letter keeps
carrying it and gains a line urging the user to change it promptly, and a successful login is
treated as the email verification (no verification column, no gating — implicit by design). Three
changes follow, all in the signup surface:
  * `features/signup/signup.feature`, "Удачная регистрация" — the two `ввожу ... в поле "Пароль"`/
    `"Подтверждение"` steps are gone (there is nothing left to fill), and the final assertion
    changed from `И одно письмо с текстом "1234" должно быть выслано на aldor@diesel.kg` to
    `И одно письмо должно быть выслано на aldor@diesel.kg` — the scenario can no longer know the
    generated value, only that a letter went out. The new step shape had no existing definition;
    one was added to `features/steps/mail_steps.rb`.
  * `features/signup/signup.feature`, "Подтверждение пароля не совпадает" — deleted outright. With
    no confirmation field at signup there is nothing left for it to assert.
  * `features/games/signup-password.feature` — deleted outright. Its one scenario asserted that
    the signup form's `Пароль`/`Подтверждение` fields were `type="password"`; both fields are gone.
  * "Повторная регистрации с тем же именем и адресом" (yes, that's the scenario's real title, typo
    and all — not something this task touched) is unchanged: nickname is still a signup field and
    its duplicate-name assertion still holds.
  The scenario count went from 234 to 232 (the two deleted scenarios); the step total went from
  2359 to 2342 (-2 for the removed password/confirmation fills, -11 for the deleted
  "Подтверждение пароля не совпадает" scenario, -4 for the deleted signup-password.feature file).

**If you re-count the scenarios yourself**, expect 3 fewer than the figures above. Those are
Cucumber's numbers; a `grep -c` of `Сценарий:`/`Scenario:` headers gives 231/229, because
`features/time/time-in-header.feature` holds the suite's only `Структура сценария` and Cucumber
counts its 4 `Примеры` rows as 4 scenarios where the grep counts the outline once. An amendment is
audited on the *delta*, and the deltas agree either way: 0, 0, -2.

This is recorded so the amendments are traceable, **not** to soften the rule. The rule stands exactly
as written above: a feature file is changed only on an explicit, recorded decision by the
repository owner, never as a convenience and never to make a failing test pass.

Cucumber features are written in **Russian Gherkin** (`# language: ru`). Step defs live beside
their features and are loaded by `features/support/env.rb` via `-r features/support` (see
`config/cucumber.yml`) — `features/step_definitions/` is deliberately gitignored and unused; don't
add steps there or Cucumber will auto-require them a second time.

## i18n design

- **Platform chrome is translated; author-written game content never is.** Menus, buttons,
  validation messages, flash notices, and mailer boilerplate go through `t()`/`l()`. Game titles,
  level descriptions, hints, and question text are free-text authored by game creators and are
  rendered verbatim — running them through `t()` would print `translation missing:` into a live
  game the moment a key doesn't exist. See `features/i18n/switch-language.feature` and the comment
  in `app/views/layouts/_header.html.erb`.
- **`ru` is the default locale**, and **seven** locales are registered
  (`config.i18n.available_locales` in `config/application.rb`), all seven complete at **1201 leaf
  keys** each (`be` 1202, its one deliberate `date.abbr_month_names` override; measured 2026-10-05): `ru`, `en`, `uk`, `ka`, and `tr`, `be`, `pl` added on 2026-08-09.
  `config.i18n.fallbacks` sends anything missing to `:ru`, which is what makes it safe to add a key
  to `ru.yml` before the others catch up — `spec/i18n_spec.rb` enforces exact `ru`↔`en` parity but
  only requires the other five to be a subset, so they can lag without a red build. Translations
  live in `config/locales/{en,ru,uk,ka,tr,be,pl}.yml`. **Count the keys rather than trusting this
  number**; it was documented as 489 for some time after it was 587, as 725 for some time after it
  was 764, as 782 for some time after it was 964, as 964 while it was already 966, and as 967 while
  it was already 973 — this entry has now been stale **six** times, in the file that warns about it,
  and twice it went stale the same day it was written. The fifth instance surfaced only because two
  branches each corrected it independently, to two different wrong numbers, and the merge forced
  someone to measure: neither 988 nor 967 was right, because the locale files had merged cleanly
  underneath both claims. The sixth: this entry said 995 (measured 2026-08-21) while the manual-on-
  the-web branch was in flight; the real count at that branch's own starting point was already 999,
  four keys past what this file claimed, before that branch had added anything of its own. It then
  added two keys of its own (`left_menu.manual`, `manual.fallback_note`) to all seven files, landing
  at 1001. That count held through the manual-on-the-web branch's own merge — measured again at
  1001 at the start of the SMTP outage resilience work (`fb7956c`) — and the SMTP branch then added
  eight leaf keys of its own, across all seven files, for the two failure-visible UI changes: the
  signup page that shows the generated password on screen when the welcome letter could not be
  sent, and the invitation flash warning when a notification did not go out. 1001 + 8 = 1009 is
  correct this time because it was verified against both endpoints, not assumed. The test-admission
  notification work then added **eleven** more to all seven files — eight mailer leaves (two mails,
  each with a solo and a team subject and body) and three `test_admissions.*_unnotified` flash
  keys — landing at 1020, again measured at both ends. The UX foundations branch then added three
  (the styleguide's own chrome), taking it to 1023 — measured at the end, not computed from 1020.
  The widgets-and-review branch then took it to 1048 (measured 2026-10-01, at the end again): 18
  `.format` keys, two timezone-hint keys and five translation-review column keys, all in every
  file. The `.format` keys are leaves like any other, which is why the count moved by 25 rather
  than the 7 a reader would get by counting only the new prose (the 7 being the 2 hint keys plus
  the 5 review-column keys; the other 18 are the per-field `format` keys). Its follow-up added
  three more the same day, landing at 1051: `game_run`'s two `format` keys and a sentence for its
  blank start date, which the safety spec below demanded before it would accept the format. The guest-landing
  branch then took it from 1051 to 1088, measured at both ends: 35 keys under `index.index.*`
  plus `time.formats.home_card` and `home_row`, in every file. The operator-mobile branch then took
  it from 1088 to 1095, measured at both ends: `shared.live_status.{updated,pause,resume}`,
  `game_passings.index.{level_log_button,game_log_button}` and
  `logs.show_full_log.{no_answers,accepted}`, in every file.
  (The headline figure above still said 1088 when the operator-mobile branch landed at 1095 —
  the seventh stale instance, caught by the next branch.) The E1 polish branch then took it from
  1095 to 1179, measured at both ends: 42 `titles.*` keys, 33 `empty_states.*`, the `game_run`
  sentence messages and `index.index.team_separator`, less the two keys it deleted
  (`index.index.title`, `admin.entries.none`), in every file; `be` sits one higher at 1180 because
  it alone overrides `date.abbr_month_names` (lowercase), which `spec/i18n_spec.rb` exempts.
  The level-page redesign then took it from 1179 to 1178, measured at both ends: it deleted
  `levels.show.game_prefix` (the breadcrumb replaced it) and renamed `hints.list.minutes_colon` to
  `minutes`, which moves no count, in every file. The admin-console tab bar then took it from
  1178 to 1181, measured at both ends: nine `admin.tabs.*` keys added, six dashboard-footer and
  back-link keys removed, in every file. The per-game admin page then took it from 1181 to 1192,
  measured at both ends: twelve `admin.game_page.*` keys added, `admin.entries.back` removed.
  The user page and teams list then took it from 1192 to 1202, measured at both ends: eight
  `admin.user_page.*` and two `admin.teams_list.*` keys, in every file. The console's review
  follow-up then took it from 1202 to 1201, measured at both ends: `admin.games.index.delete_confirm`,
  orphaned when the games list lost its delete button, removed from every file.
  Recount rather than reason about it:

```bash
ruby -ryaml -e 'def leaves(h,p="") h.flat_map { |k,v| v.is_a?(Hash) ? leaves(v,"#{p}#{k}.") : ["#{p}#{k}"] } end
               puts leaves(YAML.unsafe_load_file("config/locales/ru.yml")["ru"]).size'
```
- **Subset-of-`ru` is not completeness, and the gap is invisible.** A locale file carrying nothing
  but its seven endonyms satisfies every check in `spec/i18n_spec.rb`, and fallbacks then render
  the *Russian* play screen mid-game to a player who chose another language — nothing raises,
  nothing is blank. `spec/i18n_play_screen_spec.rb` pins the eleven strings a team reads under time
  pressure across every locale on its `SHIPPED_LOCALES` list, reading the YAML files directly
  (going through `I18n` would resolve the fallback and assert nothing). A language joins that list
  in the same PR that translates it, and a second example fails if a registered locale is missing
  from the list altogether.
- **`locales.*` is the one block that cannot fall back, and registering a locale without it breaks
  every page with a header.** `locales.tr` missing from `tr.yml` falls back to `ru.yml` — where it
  is also missing, because it is a new *key*, not a new translation — and the test environment's
  `raise_on_missing_translations` turns that into a raise. Five views render `t("locales.#{l}")`
  for every available locale (`layouts/_header`, `users/edit`, `games/new`, `games/edit`,
  `shared/_language_tabs`), so adding `:xx` to `available_locales` without adding `locales.xx` to
  **all seven files** took 224 examples red in one go. `spec/i18n_spec.rb` guards this now.
- **`rails-i18n` is in the Gemfile, and the app's own files win over it.** It supplies what this
  repo would otherwise hand-author per language: `date:`/`time:` formats, ActiveRecord validation
  defaults, and CLDR plural rules. The gem's files enter `I18n.load_path` *before*
  `config/locales/*.yml`, so anything this repository defines takes precedence — only four key
  paths exist in both, and `spec/i18n_rails_defaults_spec.rb` pins the two whose values actually
  differ (`time.formats.short`, `activerecord.errors.messages.record_invalid`). Those two are the
  only places an inverted load order would ever be visible; a validation message the gem does not
  define cannot demonstrate anything about precedence.
- **No key in this app uses I18n pluralisation, and that was load-bearing before the gem.** The
  four `t()` calls passing `count:` are plain `%{count}` interpolation (`"Коды (%{count}):"`), and
  no `one:`/`few:`/`many:`/`other:` key exists anywhere. (The countdown *is* pluralised, but by
  hand and outside I18n entirely — see the `shared.countdown.*` note below.) Rails' built-in
  pluralizer knows `one`/`other` only, so the first genuinely pluralised key would have raised
  `I18n::InvalidPluralizationData` — in `ru`, the default locale, before any new language was
  involved. `rails-i18n` supplies the CLDR rules, so pluralised keys are now safe to write.
- **Five of the seven locales are machine-produced and unreviewed: `uk`, `ka`, `be`, `pl`, `tr`.**
  Only `ru` and `en` have been read by a speaker. All five are complete and structurally verified —
  every interpolation variable matches and all 782 keys resolve at runtime — but the *wording* has
  not been checked by anyone. This is a known, recorded state rather than an oversight, and the
  bottleneck on fixing it is native review, not engineering. Each file says so in its own header
  comment too. **Turkish is the one to get reviewed first** if only one can be: it needed
  structural rewording rather than word-for-word translation (see below), so it has the most room
  to read oddly. Treat reported wording problems in any of the five as real.

  **The same five languages now also have a machine-translated user manual** (`docs/manual/{uk,be,pl,tr,ka}.md`,
  written 2026-08-22), and the manual is a far larger surface than the interface: 32–77 KB of prose
  each against a few hundred short strings. Same status, same caveat, same bottleneck — each file
  carries an HTML comment on its first line saying so, and every one names the source it was
  translated from. `uk`/`be`/`pl` came from `ru.md`, `tr`/`ka` from `en.md`. If a native speaker is
  ever available for one language, the manual is where their time buys the most.
- **Turkish reworded every interpolated name rather than translating around it.** Turkish is
  agglutinative: a case suffix cannot attach to `%{team}`/`%{nickname}`/`%{game}`, because which
  suffix is correct depends on the name's final vowel and whether it ends in a consonant — and the
  value is a name a player typed. All 37 keys carrying a user-authored value put the suffix on a
  common noun instead, mostly via `«%{team}» adlı takım` ("the team named X"). If you add a key
  with a user-authored placeholder, do the same, and check it by rendering with a consonant-final
  and a vowel-final name — if only one reads naturally, the template is inflecting around the
  placeholder. The `i`/`İ` casing hazard needs nothing extra: both layouts set
  `<html lang="<%= I18n.locale %>">`, so the five `text-transform: uppercase` rules get Turkish
  casing from the browser. **Never add a Ruby-side `.upcase`/`.downcase` to user-facing text** —
  it is locale-blind and turns `i` into `I` rather than `İ`.
- **`shared.countdown.*` is a hand-rolled plural array, not an i18n pluralisation.** The countdown
  ticks client-side, so the rule has to be JavaScript — `n` changes after the page is sent.
  `app/views/shared/_countdown.html.erb` emits a three-element array per unit and a function
  picking one of the three indices. That function was **one hard-coded East Slavic rule for every
  locale** until 2026-08-09, which is right for `ru`/`uk`/`be` and wrong elsewhere in a way that
  only shows at particular numbers: its "one" slot fires for 1, 21, 31, 101…, so Polish read
  `21 rok` instead of `21 lat`, and English read `21 year`. It is now
  `ApplicationHelper#countdown_plural_function`, three rule families
  (`east_slavic`, `polish`, `one_other`) selected by locale, with `one_other` the default — safe
  both for simple pluralisation and for `tr`/`ka`, whose three slots hold the same word anyway.
  **If you add a locale, check whether it needs a family**; the default is correct unless it has
  Slavic-style few/many forms.
  `spec/helpers/countdown_plural_spec.rb` and the locale examples in `spec/views/countdown_spec.rb`
  run the emitted JavaScript **through `node`** rather than reimplementing the rule in Ruby — a
  Ruby mirror would agree with itself while the shipped JavaScript stayed broken. Both were
  mutation-tested against the old inline rule and fail with `21 dzień` / `21 day`.
- **The RSpec CI job installs `node`, and that step is load-bearing.** The job runs inside
  `container: ruby:3.3.14` — a Debian image with no `node`, and the runner's own `node` is not
  visible from inside a container. `spec/views/countdown_spec.rb` used to guard its Node examples
  with `skip(...)`, so from the day they were written until 2026-08-09 they reported **pending in
  every CI run**, which reads exactly like passing unless you count. They were only ever really
  running on a developer's laptop. Both files now **raise** instead of skipping: if the binary
  disappears the suite goes red rather than quietly shedding coverage. Don't turn that back into a
  `skip`, and don't drop the `actions/setup-node` step.
- **Georgian needed the same treatment as Turkish, and got it first.** It was restructured rather
  than translated word-for-word wherever the template's fixed word order fights the language: the
  hint delay labels, which bracket a number Georgian postposes; and anywhere a user-supplied name
  is interpolated, where the case suffix was moved onto a preceding common noun so it never lands
  on the name.
- **Locale precedence, highest first: `?locale=` → the session → the user's stored preference →
  `DEFAULT_LOCALE`** (`app/controllers/concerns/locale_selection.rb`). The session step exists
  because `?locale=` alone lasted exactly one page view: **no form in this app carries the
  parameter through its POST**, so the first button pressed after switching threw the language
  away, and both suites — which assert on one response at a time — saw nothing wrong. `?locale=`
  now writes `session[:locale]`, and `UsersController#update` deletes that key on a successful
  save so the profile form still wins over a preview taken earlier in the same session.
  `reset_session` on login and on logout drops it too, which is what makes logging in hand you
  your account's own preference rather than a guest's preview.
- **The switcher renders as plain labels, not links, on any page rendered from a non-GET request**,
  and that is a fix rather than an omission. Every href is `request.path` + `?locale=`, which is
  wrong the moment the path describes how the page was *submitted* rather than how it can be
  *fetched*: `POST /games/:id/access_codes/lookup` has no GET route, so the link was a guaranteed
  `ActionController::RoutingError`; and on `POST /games/:id/access_codes` the path *does* answer
  GET, so clicking a language walked the operator off the one page that ever shows the raw codes,
  which are unrecoverable. Same shape on every validation-error re-render, where it discards the
  typed input. `spec/requests/locale_switcher_spec.rb` pins both halves.
- `DEFAULT_LOCALE` (env var, defaults to `ru`) sets the instance-wide default in production —
  see `create-heroku-instance`.

## Known, deliberate design: the CSS-hidden locale dropdown

`app/views/layouts/_header.html.erb` renders the language switcher as a dropdown whose menu is
hidden by a rule in `public/stylesheets/layout.css` (`.locale-menu { display: none }`, revealed on
`:hover`/`:focus-within`). Hiding interactive links in an external stylesheet looks like something
to tidy up. **It is the only construction that works here**, and the reason is worth knowing before
touching it.

`features/i18n/switch-language.feature:37` is frozen, and its step definition does
`within("#locale-switcher") { click_link(label) }`. **Capybara's rack-test driver parses neither
stylesheets nor computed style** — `Capybara::Node::Simple#visible?` (capybara 3.40.0) checks
exactly five things: `input[type=hidden]`, `<template>`, the `hidden` **attribute**, an **inline**
`style` containing `display: none`, and `script`/`head`/`style` tags. So a link hidden by an
external CSS rule is fully clickable for the acceptance suite while being genuinely invisible to a
person. Verified: `bundle exec cucumber features/i18n` passes with the menu closed.

Therefore:

- Do **not** move the hiding into an inline `style` or a `hidden` attribute — either one is in that
  list of five and would make `click_link` fail.
- Do **not** rebuild it as `<details>`/`<summary>`. That element *is* special-cased: the matcher's
  `VISIBILITY_XPATH` contains `(~x.self(:summary) & XPath.parent(:details)[!XPath.attr(:open)])`,
  so non-summary children of a closed `<details>` are invisible. (The rule tests the *direct*
  parent, so deeper nesting happens to slip through — do not rely on that.)
- Do **not** make it a `<select>`. It would need JavaScript to navigate on change, and this app has
  no Turbo and no rails-ujs — see the `GET /logout` wart below.
- Keep real `<a>` elements inside an element with `id="locale-switcher"`.

Why a dropdown at all: one link per locale wrapped the phone header onto three rows. Measured on
the home page at 390×660 with seven locales registered, header height went **225px → 125px** and
the switcher **88px → 44px**; at 375×553 the same 225px was 41% of the visible screen. Desktop
(1280×800) is unchanged at 69px. Horizontal overflow is 0 at every size, and the open menu is
absolutely positioned, so it overlays the page instead of growing the header (verified: header
stays 125px with the menu forced open). Layout is not visible to either suite — re-measure with
`bin/measure-play-screen` (see **Layout is invisible to both suites** below) before changing any
of this.

## Layout is invisible to both suites, and that is how a broken screen shipped

Capybara's rack-test driver parses no stylesheet and computes no style, and RSpec request specs
only see markup. So every assertion either suite can make about a page is satisfied by markup that
is entirely below the bottom of the phone. This is not hypothetical:

`public/stylesheets/layout.css` set `min-height: 100vh` on `.page` and `height: 100dvh` on
`.page--focused`, the same element. **`min-height` clamps `height`**, so the `dvh` — chosen
deliberately, with a comment explaining that `100vh` on a phone is the URL-bar-*hidden* height —
never took effect. On a 390×844 iPhone with ~680px actually visible, the play shell computed to
844: the answer bar's submit button sat at y=764–808 against a fold at 680, at every scroll
position. Both suites were green throughout, and it reached production.

What made it invisible to the *measuring* that this repository does do is worth knowing too: in a
headless browser at a fixed window size, `100vh`, `100svh` and `100dvh` are all the same number.
Every measurement recorded in these stylesheets' comments was taken in the one environment where
this class of bug cannot appear.

So:

- **`bin/measure-play-screen`** drives a real headless browser at 390×680, 375×553 and 1280×800 and
  asserts the properties that survive a redesign: the submit button is *hit-testable* (not merely
  present) at both ends of the scroll, the captain's exit and the last answer are reachable,
  nothing scrolls inside anything else, and horizontal overflow is 0. Run it after **any** change
  to `.playbar`, `.play-body`, `.play-exit` or `.page--focused`. It is mutation-tested: un-sticking
  the bar, re-capping it into a scrollport, and forcing horizontal overflow each fail it.
- `bin/measure-play-screen` is not the whole story any more. **`spec/layout/`** holds eleven specs
  now — `play_screen_layout_spec.rb`, `translate_panel_layout_spec.rb`, (added alongside the
  manual, 2026-08-22) `manual_layout_spec.rb`, `styleguide_layout_spec.rb`, which measures the
  styleguide in both themes: input-border contrast, tap size, type scale, invalid border, `.check`
  layout and generic-thumbnail fit, and `translation_review_layout_spec.rb`, which measures the
  superadmin translation review: the flagged-row edge in both the table and card layouts (exactly
  one edge per card), cards on phones, long unbroken text wrapping, and no sideways scroll, including
  a quiz-option row whose label embeds a long option text, and `home_layout_spec.rb`, which
  measures the home page (guest and signed in, both themes, 390×680 and 1280×800): every button
  and link in the content, game-name links included, at least 44px tall; status tags on one line
  and on screen; timeline numbers centred on their connecting line (guest only); content capped at 44rem on
  desktop; a visible gap between the blocks inside each section, each timeline step's h3-to-p gap included (the rhythm check, added because
  the plan's first CSS had none — the same class of bug as the manual's); and no sideways scroll —
  `operator_standings_layout_spec.rb`, which measures the operator's standings screen: phone rows
  at most 90px for ordinary names; Pause/Resume hit-testable at both scroll ends on phones and at
  the top on desktop; the paused render proven from the server's text; panel controls at least
  44px; the icon-sized panel button keeping «Вмешательство» as text and at least 44px; the frozen
  log-link cells hidden on phones only and visible on desktop; no team text under the panel
  button; the refresh status line hidden until the script runs; no page or inner sideways scroll;
  and `operator_logs_layout_spec.rb`, which measures the full log (restacked on phones, still a
  grid on desktop), the live channel, per-team level and game logs, the game page and the admin
  entries, each page guarded to render the long strings it measures, with no sideways scroll, plus
  the live channel's phone row-height check (short rows <= 90px, with a non-empty guard; rows
  carrying the long strings are excluded because they must wrap) — and `game_facts_layout_spec.rb`,
  which measures the game page's facts panel (both themes, 390×680 and 1280×800): the `.fact-sep`
  separators the frozen features read as text (`Автор - avthor`, `Описание:`) hidden by stylesheet
  alone, labels upright and dimmer than values, tiles several to a row and the operator's
  pass/code buttons side by side on desktop, and no sideways scroll — and
  `level_sheet_layout_spec.rb`, which measures the author's level page the same way: the hidden
  `.fact-sep` colons (`Коды (2):` is a frozen *negative* assertion, real only while the colon is
  in the text), upright dim section labels, every button at least 44px, each code's delete button
  on that code's row on desktop even for an unbroken code, and no sideways scroll — and
  `admin_console_layout_spec.rb`, which measures the superadmin console (both themes, 390×680,
  845×700 and 1280×800): the eight section tabs all visible, full-size and never clipped — they
  wrap rather than scroll, because a scrolling bar hid half of them at 845–1024px — every
  control on the per-game admin page at least 44px, exactly two actions on every games-list
  row, every user-page control at least 44px, the teams list's «Ещё» disclosures closed and
  full-size, and no sideways scroll —
  all eleven driving the same
  `spec/support/layout_measurement.rb` harness (`measure`, `chrome`), extracted from the play-screen
  spec once a second screen needed measuring. A new screen with real layout risk gets a twelfth file
  the same way, not a special case bolted onto an existing one.
- The manual's own layout regression is why this file's rhythm assertion exists: `.manual`'s three
  original examples (no page-level horizontal overflow at three viewports) all **passed** on the
  page with `.manual > * + * { margin-top: var(--space-4) }` missing — a wrapper div one level
  too deep for `.main > * + *` to reach left every heading and paragraph flush against its
  neighbors, and none of the three examples measured spacing, only overflow. A fourth example
  (computed `margin-top`, `list-style-type`, and inter-block gaps against the line's own leading)
  is what actually catches that class of bug; the first three prove only that nothing scrolls
  sideways, which readable prose was never at risk of doing.
- The examples live in `spec/layout` and are **excluded** from an ordinary `bundle exec rspec` —
  `config.filter_run_excluding :layout` in `spec/rails_helper.rb` — because they need a browser
  binary CI does not install. *Excluded*, not skipped: a skipped example reports as pending, which
  reads like a pass, which is exactly how the countdown examples went unnoticed for a fortnight
  (see the `shared.countdown.*` note above). When they are asked to run, a missing browser
  **raises**.
- It needs `chrome-headless-shell` (`npx playwright install chromium`). The full `chromium-*` build
  is **not** a substitute — it clamps windows to 500px wide, so every phone size silently measures
  as 500.
- **Measure at the visible viewport, not the device height.** An iPhone 14 Pro is 390×844; Safari
  leaves roughly 680. That ~164px gap is where these bugs live.

## Known, deliberate wart: `GET /logout`

`config/routes.rb` defines both `get "/logout"` and `delete "/logout"`, and
`app/views/layouts/_left_menu.html.erb` links to it with a plain `<a>`, not a `button_to`/DELETE
form. This looks wrong for a Rails app and it is tempting to "fix" by removing the GET route and
converting the link to a DELETE button. **Don't** — `features/authentication/logout.feature:9`
drives logout with a raw `GET /logout` (Capybara `#visit`), and feature files are read-only (see
above). The GET route has to stay for that scenario to keep passing. Both routes are kept
deliberately; this is documented in `config/routes.rb` too.

## AI translation of game content

A superadmin can translate a game's author-written content via the Claude API
(`app/services/translation/`, `TranslationRunsController`,
`TranslationProposalsController`). Four things about it are non-obvious:

- **It is staged.** The runner writes `translation_proposals`, never
  `content_translations`. Accepting a proposal goes through
  `TranslatableContent#translations_attributes=` — the same setter the
  authoring form uses — so the stored row is byte-identical to a hand-typed
  one and the game cannot tell the difference. Provenance lives only in
  `translation_proposals`.
- **The loop order is cost-critical: units outer, locales inner.** Prompt
  caching is a strict prefix match and the prompt is
  `[rules][this unit's source][translate into X]`. Holding the unit still
  while the locales vary means every locale after the first reads a cached
  prefix. Reversing the loops makes every call a cache miss. The locale calls
  must also stay sequential — a cache entry is only readable once the first
  response begins streaming. `spec/services/translation/runner_spec.rb` pins
  the order.
- **`Translation::Flags` is the safety story, not a nicety.** A superadmin
  reviewing Polish cannot evaluate Polish. Five mechanical checks —
  `empty`, `identical`, `lost_digits`, `lost_latin`, `length` — catch what
  they can still act on. `identical` guards the exact failure documented in
  `TranslatableContent#translation_draft`: text saved unchanged into another
  language's slot, which then satisfies the publish gate.
- **The run is a bare `Thread`, wrapped in `Rails.application.executor.wrap`.**
  There is no ActiveJob backend here and the host has one vCPU. The wrap is
  load-bearing: an unwrapped thread leaks a connection from the pool.
  `TranslationRun.sweep_stale!` exists because a thread killed by a deploy
  would otherwise leave the game locked out of translation forever. Replacing
  this with a real queue was costed on 2026-08-27 and deliberately declined —
  see **Why there is no background-job queue** below before proposing it again.

`ANTHROPIC_API_KEY` is an env var via the Kamal secret, not Azure Key Vault —
Kamal 2.12 ships no Azure adapter, so Key Vault would mean a custom adapter or
an entrypoint shim, and a new boot-time failure mode for the whole app, for one
key. With the variable unset the feature is entirely absent, so development and
CI need no credential. See
`docs/superpowers/specs/2026-08-16-ai-translation-design.md`.

## Why there is no background-job queue

Adding SolidQueue via the Puma plugin — Active Job in-process, no extra
container — was designed out to the point of choosing a mode and a database on
2026-08-27, and then **declined on the evidence**. It is written down because
it is an obvious idea that will occur to the next reader too, and because three
of the four benefits anyone would expect from it are already implemented by
hand here.

**What a queue would NOT buy, because the code already does it.** The AI
translation runner is the site that looks most like it needs a job, and it is
the one that needs it least:

  * **Retries** — `Translation::Runner#translate` rescues `Client::Error` *per
    unit, never per run*. A field that failed simply has no proposal row.
  * **Resumability** — `already_proposed?` is scoped to `@run` and its own
    comment says so: it asks "did THIS run already do it".
  * **Not re-paying on resume** — same mechanism. A resumed run skips every
    field it already proposed, so recovery costs nothing at the API.
  * **A way to trigger the resume** — `TranslationRunsController#retry`,
    `FAILED`-only, calling `start(run)` on the *same* run.

So the recovery path after a deploy kills a run is complete today: the row sits
in `running`, the next visitor trips `sweep_stale_runs` which marks it `FAILED`,
and the operator clicks Retry, which resumes free. **The entire delta a queue
would add at this site is that nobody has to click Retry.**

**A scheduler has no customer either.** `sweep_stale!` is the only thing that
wants one, and it is retired by the same change that would introduce it.
Everything else that looks periodic is deliberately not:

  * Time-based state is **evaluated lazily on read** — `access_codes.expires_at`,
    `game_runs.starts_at`, the registration deadline. `AccessCode#active?` asks
    `expires_at > Time.now`. Nothing needs a sweep to *transition* anything.
  * The real periodic work lives in **GitHub Actions on purpose** — and there
    are exactly four scheduled workflows, `smtp-probe.yml` (`17 */6 * * *`),
    `vm-scale.yml` (`*/15 * * * *`), `gem-advisories.yml` (`23 6 * * 1`) and
    `patch-health.yml` (`37 9 * * *`), the last two added 2026-11-22;
    `perf-probe.yml` is `workflow_dispatch` only, not a cron. Three of them
    must run *when the app or host is down or unhealthy*, which is precisely
    what an in-app scheduler cannot do, and `gem-advisories.yml` audits the
    repository rather than the app. Moving any of them in would be a
    regression, not a tidy-up.

**The one site with a real problem is the one a queue cannot currently help.**
`GameFileUpload` burns 2.8 s plus 1.7 s per variant of libvips inside the Puma
worker holding the request (see `MAX_PIXELS` and its comment). That is worth
isolating in a separate process — but it is blocked on **memory**, not on
queueing, and the numbers are the reason:

  * A Rails process in this app boots at **170 MiB** RSS (`RAILS_ENV=production`,
    measured 2026-08-27 with the boot recipe under Testing).
  * SolidQueue's `fork` mode — the one that gives isolation — forks **one
    process per actor**: supervisor, dispatcher, scheduler, worker. Four Ruby
    VMs, not one. Copy-on-write erodes as the GC dirties pages.
  * Production `Available Memory Bytes` over 14 days: **min 472 MiB**, max 922
    MiB (measured 2026-08-27 via `ops/vmscale/gather.sh`, which is read-only).

Four forked actors do not fit inside a 472 MiB floor, and this file's VM-scaling
section explains why guessing wrong there is not survivable: the OOM killer
takes Postgres or Puma, and recovery is a restore rather than a resize. The fix
is the `B2s` rung (+$17.52/month) that the VM-scaling design already costed —
a money decision, not a software one.

`async` mode (workers as threads inside Puma) *does* fit, and suits the
I/O-bound translation work well since the GVL is released across the Claude API
call. It buys the one click above. It does not help the libvips case at all,
because the work stays in the web process either way.

**Re-measure before trusting any number here.** Both figures move:

```bash
bash ops/vmscale/gather.sh | jq -r 'def mib: (./1048576)|floor;
  [.metrics.hourly_14d.available_memory_bytes[].min | select(.!=null)]
  | "14d available memory: min \(min|mib) MiB, max \(max|mib) MiB"'
```

### What would flip this decision

Any one of these, and the answer changes. None of them is true today:

  1. **A product feature that needs a timer** — "your game starts in an hour",
     or a nudge as the registration deadline approaches. That would be the
     first genuine scheduler customer. Build the queue when you build that
     feature, not before.
  2. **The VM moves to `B2s` or higher.** Then `fork` mode fits, and the
     libvips isolation — a decompression bomb killing a worker instead of the
     play screen — becomes reachable. That is the actual prize.
  3. **A second web process or replica appears.** The process-local rate
     limiter breaks that day regardless (`config/environments/production.rb`
     says so at length), so this layer is being rethought anyway.
  4. **Mail volume grows** enough that synchronous SMTP hurts. Note that mail
     was deliberately excluded even from the declined design:
     `MailDelivery.attempt` returns `true|false` *so the controller can react*,
     and signup renders the generated password on screen when the letter did
     not go out. Enqueueing removes the boolean and that failure branch
     stops working.

## The user manual is served at runtime, not just read from a checkout

`/manual` (`ManualController`, `Manual::Source`, `Manual::Renderer`) renders
`docs/manual/<locale>.md` to HTML on request — all seven registered locales have one. Which locales
are actually served is answered by `Manual::Source.available_locales`, derived from the files
present rather than hard-coded; the renderer asks it so that a `](pl.md)` link inside a manual
becomes this app's own `/manual?locale=pl` instead of a GitHub URL. A locale with no manual falls
back to `ru` **and says so on the page** — `Manual::Source::Document#locale_used` is what the view
reads to decide. That makes `docs/manual` the **one part of `docs/` that has to exist inside the
container image** — everything else under `docs/` (security findings, design specs) is dev-only and
`.dockerignore` excludes `docs` wholesale on purpose. The `!docs/manual` re-include line right after
it is load-bearing, not incidental:

- **Every spec in this repository runs from a checkout**, where `docs/manual` obviously exists. Delete
  the `!docs/manual` line, or move the manuals somewhere else without updating it, and the entire
  RSpec and Cucumber suite stays green while `/manual` 500s in production — `Manual::Source::Missing`,
  raised only because the directory the image actually ships is missing the files. This is the exact
  seam the libvips package-name entry under Setup describes: *the error existed only at the seam
  between the image and a developer's machine.* Only the `Images / app-image` CI job — which asserts
  `GET /manual` returns 200 against the built image, not a checkout — can see it.
- **`docs/manual/*.md` is content now, not just documentation**, and editing it can redden the
  *default* `bundle exec rspec` run in ways a documentation-only contributor won't expect.
  `spec/services/manual/renderer_spec.rb` renders the actual shipped files, so renaming a heading
  breaks the anchor-integrity examples if a `](#anchor)` still points at the old id. That is the point
  of writing it against real files rather than a fixture, and it applies to **every** file in
  `docs/manual/`, not only the two the app serves — the performance manual, added by a different
  branch, is covered by these specs without having asked to be.

  What is *not* worth guarding: the spec originally pinned the exact file list by name, and
  `performance.{en,ru}.md` landing on master took the default RSpec run red for an ordinary
  documentation change. It now asserts only that the glob found the two served manuals and at least
  four files — enough to catch a mis-rooted glob, which is all that example was ever for. The
  fenced-code example learned the same lesson: it asserts fences and `<pre><code>` *correlate*, since
  a manual is allowed to contain no code at all.

## The docs site is a second renderer over the same files

`.github/workflows/docs-site.yml` publishes thirteen files from `docs/` to
https://mezinster.github.io/encounter-engine/ — the seven user manuals, the two
installation guides, the two performance guides, `runbooks/restore.md` and
`perf/README.md`. `bin/stage-docs-site` copies them into `docs-site/build/`
and MkDocs Material builds that.

**It prints `staged 14 files`, and that is not a discrepancy**: thirteen files
are copied from `docs/`, and the fourteenth is `index.md`, generated by the
stager into the build directory only. Without it the site root served
Material's 404 page — MkDocs synthesises no index and `--strict` does not warn
about the absence.

Four things about it are non-obvious:

- **`docs/` is published by allowlist, not wholesale.** `docs/manual/*.md` goes
  by glob — that directory is already the vetted-public set, since it is what
  `.dockerignore` re-includes into the image — and everything else is named one
  file at a time in `DocsSite::Stager::EXTRA_FILES`. `docs/superpowers/`,
  `docs/security/` and `docs/handoff/` are not published, and the stager's
  closure check **fails the build** if a published page links to any of them.
  That check is the thing standing between "someone adds a helpful link" and
  the security findings register acquiring a public, indexed URL. It scans the
  **staged** tree, not `docs/` — the generated landing page exists in no source
  directory — and `mkdocs build --strict` is a real second net beside it, not a
  formality: `validation.links.not_found` parses the markdown properly and so
  catches titled links (`](x.md "T")`) the closure check's regex does not.
- **A new manual does NOT publish itself, and `nav:` is why.** The glob *stages*
  a new `docs/manual/*.md` automatically and the build then **fails** until a
  human names the file in `docs-site/mkdocs.yml`'s hand-written `nav:` and in
  `DocsSite::Stager::LABELS` (which supplies the landing page's label, and
  raises for a staged file it has no label for). Those are **two** independent
  gates on that path, not one, and both would have to be defeated: `LABELS`
  raises first, in Ruby, before MkDocs is invoked at all (measured: an
  unlabelled `manual/es.md` exits 1 from `bin/stage-docs-site`, never reaching
  the build), and `validation.omitted_files: warn` under `--strict` rejects a
  staged file no `nav:` entry names, second. Switching to MkDocs' automatic
  navigation "to stop maintaining the list" deletes the second and leaves the
  first, so a new manual still fails — from the stager, complaining about a
  missing label rather than a missing nav entry, which is the more confusing
  error of the two. Keep `nav:` hand-written anyway. Also note **only `.md` is
  staged** — if a manual ever gains an `![](screenshot.png)`, the image is not
  copied and `--strict` fails on the unresolved link. Red rather than silent,
  but worth recognising instead of debugging.
- **The anchors are the sharp edge, from the other side.**
  `spec/services/manual/renderer_spec.rb` guards kramdown's anchors for the
  in-app renderer; the Pages build renders the same files with
  **Python-Markdown**, whose default slugifier strips non-ASCII entirely and
  would break every `#6-первый-администратор` link *silently* — a wrong anchor
  is not a 404. `mkdocs.yml` sets `toc.slugify` to a constructed
  `pymdownx.slugs.slugify` with `case: lower` — the Unicode-preserving,
  lowercasing form that matches kramdown's own anchors, with lowercasing not
  optional (the factory's own default, `case: none`, produces capitalized
  anchors that don't match — and `validation.anchors` catches it: reverting
  just that kwarg makes `--strict` abort with 56 warnings) — and
  `validation.anchors: warn`, which `--strict` promotes to an error. Don't
  remove either.
- **The five machine-translated manuals get a visible banner, derived from
  their own first line.** The `<!-- Machine-translated ... -->` comment renders
  to nothing, which is fine in a repository and not fine on an indexed public
  page. The stager turns it into an admonition in the page's own language, and
  **raises** if a file declares a machine translation for a locale
  `DocsSite::Stager::BANNERS` has no text for — so a new translated manual
  cannot publish unmarked. A locale that gets a native review loses its banner
  by deleting that comment.

The stager is plain stdlib Ruby with no Rails and no gems, specced from
fixtures in `spec/docs_site/stager_spec.rb` — fixtures rather than the real
`docs/`, so that editing a manual cannot redden the default `bundle exec rspec`
run. The real files are checked by the closure check on every push and PR.

## Testing

- **Cucumber** — `features/**/*.feature`, Russian Gherkin. **Two numbers, and the difference is the
  whole point.** The *inherited contract* is **228 scenarios (226 passed, 2 undefined) / 2325 steps**
  — the 58 frozen files, byte-identical to what the Merb app passed, and the figure that must never
  move (the 2 undefined are pre-existing empty placeholders, not a regression). The *whole suite* is
  larger, because port-authored feature files are added by ordinary feature work: 238 scenarios /
  2386 steps, the extra 10/61 being `features/i18n/switch-language.feature` (4/17) and
  `features/games/game-files.feature` (6/44).

  **This entry said 232/2342 until 2026-08-14, and that was wrong** — in exactly the way the
  paragraph below warns against, which is why the warning stays. 232/2342 was the *whole suite*
  before `game-files.feature` landed on 2026-08-13; it already included `switch-language.feature`,
  port-authored since 2026-08-04. When the total moved to 238/2386 the old total was relabelled as
  the inherited contract and its 6/44 difference booked against the new file alone. Measured
  directly, per file: 228/2325 inherited, 10/61 port-authored, 238/2386 together, and the three
  add up.

  So: **measure it directly** — run Cucumber over every file that existed pre-port, and get that
  list from git rather than from memory:

  ```bash
  git ls-tree -r --name-only d035146 | grep '\.feature$' | sort > /tmp/inherited   # last Merb-era tree
  git ls-files 'features/**/*.feature' | sort > /tmp/current
  bundle exec cucumber $(comm -12 /tmp/inherited /tmp/current | tr '\n' ' ')
  ```

  A total that went up is not evidence the contract held, and neither is subtracting the number you
  expect to have added. Note also that **counts cannot move unless a `.feature` file changed** —
  they are a function of those files alone — so for any ordinary change the real question is whether
  the inherited scenarios still *pass*, not what they add up to.
  Profiles live in `config/cucumber.yml` (default / `rerun` / `wip` / `all`).
- **RSpec** — 3170 examples, 0 failures, 6 pending (unimplemented controller specs, pre-existing),
  measured 2026-10-01 at 913cd86d, the E1 polish branch's last code commit. (This line said 2930 when last
  written, and the real count at this branch's starting point was already 2955: it had drifted in
  the interval, not been mis-measured. The widgets-and-review branch's new specs took it to 2978,
  and its follow-up branch's seven more to 2985, measured at that branch's last code commit; the guest-landing branch then took it from 2985 to
  3040, measured at its last code commit; the asset-versioning fix then took it from 3040 to 3045, and the operator-mobile branch from 3045 to 3071, measured at its last code commit; the E1 polish branch then took it from 3071 to 3170, measured at its last code commit.) The history that follows dates from 2026-08-28: the count moved twice in one day, from 2904
  (2026-08-26, correct on the day) → 2920 when the perf-probe record-schema work added sixteen
  examples → 2930 when the VM-scaling fixes added ten more, six for `VMScale::Policy.affordability`
  and four for the committed role definitions. **The 2920 was stale before it merged**, and in an
  instructive way rather than a careless one: it was measured correctly, but two of the three
  branches in flight that morning added examples and neither touched this line, precisely so the
  three pull requests would not conflict over one integer. Avoiding the conflict is what produced
  the staleness. That is drift rather than a ninth mis-measurement, and it is spelled out because
  the paragraph below exists to say this number does not hold still — including when the reason it
  moved is that someone was being careful.
  This figure has been *wrong* — as opposed to merely overtaken — five times: 1603
  while the real number was 1751, then 1751 while it was 1829, then 1829 while it was 1851 —
  measured on 2026-08-16 before the AI translation work began — and it said 1934 while the real
  number was 2820. The Cucumber figure beside it was wrong once too. Which is the point of the
  sentence that follows. Note the *sixth* near-miss, caught in review: 2820 was measured
  correctly and then written into this file by someone else, whose own branch added seven
  examples before it landed. **Measure at the commit you are documenting**, not before it —
  a count handed over for transcription is stale the moment the transcriber commits.
  **Do not trust a quoted RSpec count** — this number has moved eight times in a week and stale
  copies have been cited as current twice. Re-run it. The inherited 228/2325 is the stable figure.
  `spec/rails_helper.rb` enables the legacy `should` syntax
  (`config.expect_with :rspec do |c| c.syntax = [:should, :expect] end`) because roughly 140
  assertions ported from the Merb-era RSpec 1.x suite still use `x.should == y`; new specs may use
  either syntax, prefer `expect`.
- The test database is real sqlite (`db/test.sqlite3`), managed the standard Rails way —
  `db/schema.rb` plus `ActiveRecord::Migration.maintain_test_schema!` in `rails_helper.rb`. Run
  `bin/rails db:test:prepare` after adding a migration, same as any Rails app.
- Object factories are plain helpers in `spec/spec_helpers/fixtures_helper.rb` (`create_user`,
  `create_game`, `create_level`, ...) — not FactoryBot. Keep using them; don't introduce FactoryBot
  for new specs without raising it first. **`create_user` takes no arguments** — it generates its own
  nickname and e-mail; passing a hash raises `ArgumentError`.
- **`Rails.cache` is real now, and process-global.** `config.cache_store = :memory_store` in both
  production and test (it was Rails' `:file_store` default, which in test persisted `tmp/cache`
  *between* runs). It does not roll back with the transaction around an example, so
  `spec/rails_helper.rb` and `features/support/env.rb` both clear it before each example/scenario.
  The Cucumber hook is load-bearing, not tidiness: `Given зарегистрирован пользователь X` drives the
  real signup form, so nearly every scenario POSTs through the rate-limited controller from
  `127.0.0.1` — with the hook removed, 5 of 11 scenarios fail in `features/signup` and
  `features/teams` alone.
- **Neither suite covers `config/environments/production.rb`.** Both run in the test environment, so
  that file is never evaluated — a change to it can be green locally and still break the image. The
  `app-image` CI job ("Prove the image actually serves") is what catches it. To check locally, boot
  the environment directly:
  `RAILS_ENV=production SECRET_KEY_BASE=x APP_HOST=example.com SMTP_USERNAME=u SMTP_PASSWORD=p SMTP_ADDRESS=s MAIL_FROM=m@e.com DATABASE_URL="sqlite3:/tmp/probe.sqlite3" bin/rails runner 'puts "ok"'`
  (sqlite because `pg` is production-group and not in the local bundle).
- **Neither suite executes `load_test/main.js` either, and `bin/check-load-test-script` is what
  does.** Same seam as the entry above, one layer further out: both suites run in the test
  environment against Rails, while that file is JavaScript handed to k6 on a machine neither of them
  touches. Until this check existed, a typo in it was discoverable only by *dispatching a probe* —
  which seeds 120 real accounts into production, provisions a VM in westeurope and opens port 22
  through the NSG before it gets as far as running k6. The script runs `k6 inspect` (which parses
  and prints resolved options, generating no load and creating nothing) and asserts eight things:
  the thresholds each of the three scenarios must carry, and the four startup refusals — an unknown
  `PHASE`, and cohorts smaller than the run asks for. The subtle one is why it exists: `hold`
  measures a tagged submetric and the other two measure the plain metrics, k6 builds
  `metric{tag:value}` **only where a threshold names it**, so deleting a threshold key does not
  error — it silently changes which population `ops/perf/build_record.rb` reads. Two files that must
  agree, with a disagreement that produces a plausible number rather than a crash. It also reads the
  k6 version pinned in `.github/workflows/perf-probe.yml` and `load_test/cloud-init.yml` and fails
  if they disagree with each other or with the binary it is running, since a probe whose two
  generators are different instruments would show up as a difference between records that no field
  explains. `ci.yml` runs it on every push and pull request; `perf-probe.yml` runs it again as a
  pre-flight, before anything is created. **It raises rather than skipping when k6 is missing**, for
  the reason the `shared.countdown.*` note gives.
- **ActiveSupport core extensions are NOT all loaded in an environment file.** `config/application.rb`
  requires railties selectively rather than `rails/all`, so `active_support/all` is never pulled in,
  and an environment file is evaluated during `initialize!` before the component that would have
  loaded a given core extension. `32.megabytes` raises `NoMethodError` on `Integer` there while
  working fine anywhere that runs after boot. Write the literal, or require the specific core_ext.
- **A new validator needs its message in all seven locales.** The test environment sets
  `raise_on_missing_translations`, so a validator with no `activerecord.errors` entry fires
  correctly and then raises `I18n::MissingTranslationData` while rendering its message — which
  reads like a broken test rather than a missing key. `rails-i18n` supplies generic defaults
  (`blank`, `taken`, …) but nothing model-specific, so a per-model override still has to be written
  seven times.
- **A validation message is a predicate, not a sentence, and it needs a noun to attach to.** Every
  form in this app renders errors through `ApplicationHelper#error_messages_for`, which uses
  `errors.full_messages` — composed as `"%{attribute} %{message}"`. So a message written as a
  standalone sentence ("Нельзя прикрепить файл к чужой игре") renders with the attribute name
  bolted on the front, and if no `activerecord.attributes.<model>.<attr>` entry exists, that name
  is the **raw English column name**: `Game file не может быть пустым`. Write the pair — a noun
  under `activerecord.attributes`, and a predicate under `activerecord.errors.models`. In Russian,
  Ukrainian, Belarusian and Polish the predicate must **agree in gender with its own noun**
  (`Файл не выбран` masc, `Игра не выбрана` fem, `Имя файла не указано` neut), so the same English
  "can't be blank" becomes three different words depending on which attribute it follows.
  **The exception is a field whose every message is a whole sentence**: it may set
  `activerecord.errors.models.<model>.attributes.<attr>.format: "%{message}"` (honoured because
  `config.active_model.i18n_customize_full_message` is on), which drops the noun from the summary
  box entirely. Twenty fields across eight models (answer, game, game_entry, game_run,
  invitation, level, team, user) do — eighteen Merb-era ones, plus `game_run`'s two schedule
  fields, which add Game's own sentences and so need the same treatment. The design document
  first said 19 across 8 for the original set, a miscount of 18 across 7.
  `spec/i18n_sentence_messages_spec.rb` refuses a bare `%{message}` format unless **every**
  message the field can produce — including any from a validator added later — is a sentence,
  because a stock Rails predicate ("слишком длинный") under that format would render with no noun
  at all. `spec/i18n_spec.rb` exempts such keys from its en≠ru check, since a pure placeholder is
  identical in both languages by construction.
- **The Dynarch calendar and the jQuery autocomplete are retired**, and
  `spec/assets_retired_spec.rb` fails if any view references their files again. Date fields are
  native `datetime-local` inputs and the invitation nickname list is a `<datalist>`; neither needs
  JavaScript. Do not restore a widget to "fix" a browser's picker.
- **The mail-failure policy: rescue transport errors only, and redact rather than truncate.**
  `MailDelivery.attempt { ... }` (`app/services/mail_delivery.rb`) wraps every `deliver_now` call
  site and rescues a fixed list of SMTP *transport* errors — `Net::SMTPError`, timeouts,
  `SocketError`, TLS errors, the `Errno::E*` connection failures — and deliberately never
  `StandardError`. A bug in a mailer template or a `nil` recipient is a programming error, not an
  outage, and rescuing it here would hide it as a false "the mail didn't send" rather than raising
  where it belongs. The logged line (`Rails.logger.error("[mail] delivery failed: ...")`) carries
  the error class and message, but the message is **redacted, not merely truncated** — an SMTP
  rejection quotes the offending address back at you, and a real one runs ~70 characters, far under
  `MESSAGE_LIMIT` (200), so a truncate-only cap does nothing to remove it. This was the design's
  own bug, caught by a security review after the first implementation shipped. Two call sites
  matter beyond "log and move on": `PasswordResetsController` discards the returned boolean
  deliberately, so a failed delivery is indistinguishable from an unrecognised address — anything
  else would let an attacker use mail-server errors to enumerate accounts. `UsersController#create`
  does the opposite: on a failed welcome letter it shows the freshly generated password on the
  signup success page once, since this app has no password-reset-by-email fallback for the very
  account that just lost its only copy of the password. The four invitation call sites tell the
  acting captain the notification did not go out, via a flash warning, but still complete the
  invitation. See `docs/runbooks/smtp-failover.md` for the operational side.

## Form errors, the type scale, and the styleguide

- **`FieldErrorMarkup` replaced Rails' `field_with_errors` wrapper** (`app/services/field_error_markup.rb`,
  set as `field_error_proc`). That wrapper div landed between `.field` and its `<label>` and broke
  `.field > label`. Invalid controls now get `aria-invalid` and `is-invalid`, and their own messages
  in a linked `.field-error` span (`aria-describedby`) directly after the control — **without the
  attribute noun**, which is a further reason for the "a validation message is a predicate" rule
  above: the span shows `errors[attr]`, not `full_messages`, so a standalone sentence reads fine
  there and a predicate-only one reads fine in the summary box. It edits the opening tag as a
  string, never parsing and re-serialising it, because a `<textarea>` opens with a newline Rails
  adds on purpose and re-serialising would drop a leading newline from the user's own text. Source
  order in `components.css` matters: the invalid-border rule must stay *after* the shared input rule
  (same specificity), or every invalid input but the textarea keeps its neutral border.
- **`public/stylesheets/tokens.css` is a contract, and `spec/stylesheets/token_discipline_spec.rb`
  (default run) enforces it.** Font sizes are `var(--text-*)` steps, z-indexes `var(--z-*)`, and
  `@media` widths only 48rem/47.99rem/52rem/60rem; a raw value in any stylesheet fails the build.
  Add a step to `tokens.css` rather than a literal in a rule.
- **`/admin/styleguide` is the reference page** (superadmin-only): every shared control, button,
  flash, table and tag rendered as real markup — the invalid specimens come from a real
  `Game#valid?` through the real `field_error_proc` — and `spec/layout/styleguide_layout_spec.rb`
  measures it in both themes. A new shared component gets a specimen there before it gets used.

## The home page

`/` is `IndexController#index`, built from `UpcomingGames` (`app/services/upcoming_games.rb`:
running games, the next game as a card, other scheduled ones, code-gated ones; at most four rows,
two queries, and classification through `Game#status`, never re-derived in SQL), `IndexHelper`
(one status tag per game) and the partials under `app/views/index/`. Guests get a hero, how-to-play
and an organizers block; signed-in players get only the games, with their team's status. The
captain's card reuses `shared/_game_entry_controls`, the dashboard's partial, which now carries
`.btn` classes — its button text is unchanged because frozen Cucumber steps press the buttons by text.
The partial takes a `primary:` local: the home card passes `primary: true` so its apply/reapply
button is the screen's one filled `.btn--go`, while the dashboard's per-game list stays plain
`.btn` (`components.css`: `.btn--go` is the only filled warm control on a screen).

Four frozen anchors the page must keep, each with its feature file: «Список игр» links to
`games_path` (`games-list.feature`, `index-page.feature`); a signed-in user never sees
«Зарегистрироваться» (`signup.feature:15` — the match is case-sensitive, and two refusal notices
contain a lowercase «зарегистрироваться», which must never be capitalised); no `/dashboard` link
for guests (`dashboard.feature`); and never «Вы не авторизованы» (`index-page.feature`). Manual
links use per-locale anchor keys (`index.index.manual_player_anchor`/`manual_author_anchor`),
verified against each shipped manual by `spec/i18n_home_spec.rb` — renaming a manual heading
reddens it, which is the point.

## Operator screens on a phone

The standings screen and the logs are what an operator watches from a phone mid-game, and four
things about them are non-obvious.

- **`public/javascripts/live_region.js` plus `shared/_live_status` poll one region.** Every 20 s it
  re-fetches the same URL and swaps the single `[data-live]` element, matched by id. One request at
  a time: a tick while one is in flight is skipped, not queued, and each request aborts after 15 s,
  so an older response can never land after a newer one and reset the stamp. It holds while the tab
  is hidden, a `<details>` in the region is open, a field anywhere has focus, or keyboard focus (`:focus-visible`) is
  inside the region — except a focused `<summary>` of a *closed* panel, because Chrome on Android focuses
  a tapped summary and the hold would otherwise never release. A response without the region (an
  error page, the login page after the session expired) swaps nothing and the stamp keeps counting.
  Without JavaScript the status line stays hidden: the rule is `.live-status:not([hidden])`, because
  an author `display` beats the `hidden` attribute — which is exactly the bug review caught. Its
  spec runs the shipped script under `node` and raises if node is missing.
- **The standings screen's log-link cells are hidden by an external rule only.**
  `features/logs/log.feature:29-61` clicks «(лог по уровню)»/«(лог по игре)» on this page, and
  rack-test ignores external CSS, so the cells stay in the row and phones hide them by stylesheet.
  Never an inline `style`, a `hidden` attribute, or a move into the closed `<details>` — the same
  construction as the locale dropdown above. Phones reach the logs through the panel's «Лог уровня»/
  «Лог игры» buttons, whose labels differ so `click_link` never sees two matches.
- **The phone row reserves the panel button's width as right padding for its full height.** A grid
  version collapsed the time column on long level names. The button is an icon whose label is
  clipped and transparent, still text for screen readers. `.ops`/`.opbar`: the bar is last in the
  markup so it can stick to the bottom on phones, and flex `order` puts it (and the superadmin
  «Коды на уровнях» fieldset) back on top from 48rem.
- **The full log's ✓ is `Level#find_question_by_answer`**, the game's own crediting rule, so it
  cannot disagree with scoring. That is why `show_full_log` preloads `:options` (`Question#quiz?`
  reads them) and `full_log_queries_spec` stays flat.

One lesson from building it: parallel agents running temporary CSS mutations in the same worktree
caused a real regression — a mutation's deletion was committed by another agent. Mutation checks
must run with no other writer.

## Titles, icons and empty states

- **Every screen sets its own `<title>`** on line 1 of its template:
  `<% page_title t("titles.x"), game: @game %>`, rendered by `ApplicationHelper#page_title_text` as
  «Page — Game · Активные городские игры». Player screens pass `game_name:` with the *translated*
  name (the same expression their heading uses) so the tab matches the page; operator and author
  screens pass `game:` (primary-locale name). Because it is set from the template, validation
  re-renders are titled too. Two templates are deliberately untitled: `users/show` (a dead view
  that can only raise) and `logs/index` (no route reaches it).
- **The title now carries names, so «должен увидеть» looks at the body only.**
  `features/steps/result_steps.rb` asserts `have_text(:all, …)` against `/html/body`, not the
  document. Before E1 the title was the constant site name and the difference was invisible; once
  it carried game, team and level names, ~58 frozen positive assertions could pass from `<head>`
  alone with the page body broken — and nothing went red. Proven by mutation: with the game name
  removed from `games/show`'s body, the scoped step fails and the unscoped one still passes. Keep
  any new text step scoped the same way.
- **The home-screen icon is one SVG, rendered once.** `public/icons/pin.svg` (the favicon is a copy)
  is the source; `icon-192.png`, `icon-512.png`, `icon-maskable-512.png` and
  `public/apple-touch-icon.png` were rendered from it with chrome-headless-shell — no ImageMagick
  here. To re-render, write a scratch page `<img src="file:///ABS/pin.svg" style="display:block;
  width:Npx;height:Npx">` and run `chrome-headless-shell --headless --disable-gpu --hide-scrollbars
  --default-background-color=00000000 --window-size=N,N --screenshot=OUT file:///scratch.html`.
  The `favicon.ico` link says `sizes="32x32"`, not `"any"`: Chromium prefers an ICO declared `any`
  over the SVG, and the ICO is the old Rails one.
- **`public/site.webmanifest` uses `display: "browser"`, not `standalone`, on purpose**: logout is a
  plain `GET /logout` link and several flows rely on the browser's own back button, so a shell
  without browser chrome would strand people.
- **`theme.js` keeps `<meta name="theme-color">` in step with the theme toggle** (on load and on
  every toggle); `spec/theme_script_spec.rb` runs the shipped script under `node` and ties its two
  colours to `tokens.css`'s `--bg`, so changing a background without the script reddens it.
- **`shared/_empty_state` is how a list says it is empty.** A quiet card (title, optional sentence,
  optional plain link — never `.btn--go`) or a one-line `:line` variant; `heading:` is h2/h3/h4,
  chosen to fit the page outline. The link appears only where the viewer may act, and never
  duplicates a button the page already has. Callers keep their containers and ids, and on
  live-refreshed screens the empty state sits **inside** the `[data-live]` element so one poll
  swaps it for rows. The live channel keeps its table header above the card because
  `live-channel.feature:46` asserts the column names on an empty channel.
- **Every checkbox and radio is a full-size `label.check` row**, except quiz options (their own
  answer UI) and the drawer toggle. `FieldErrorMarkup` adds no `.field-error` span to a checkbox or
  radio — inside a wrapping label it would land mid-row and become part of the control's
  accessible name — so an invalid row is marked by `.field label.check:has(.is-invalid)` (the
  control is inside the label, so only `:has()` can style the label from it) plus the summary box.

## Stylesheets and scripts are versioned by content

There is no asset pipeline: CSS and JS are plain files under `public/`, and the server sends no
`Cache-Control` for them, so browsers cache them heuristically. On 2026-10-01 that showed up as the
rebuilt home page rendering **unstyled** from a local container — the server was already sending the
new `screens.css`, but the browser kept the copy it had from before the deploy, paired with new
HTML. So every template links them through `ApplicationHelper#versioned_asset`, which appends
`?v=<first 12 hex of the file's SHA-256>`: the URL changes exactly when the file does, and only that
file is re-fetched after a deploy. `spec/assets_versioned_spec.rb` fails if any template links a
`/stylesheets/` or `/javascripts/` file by a literal URL again. The layout harness
(`spec/support/layout_measurement.rb`) strips the `?v=` before mapping a link to a file on disk.

Cache headers were deliberately left alone: a year-long `immutable` header would also pin the
unversioned public files (favicon, uploads) for a year, and the versioned URLs already fix
staleness. If someone reports a half-styled page, ask them to hard-reload first — a copy cached
before this change has no version in its URL — and then check the URL carries a `?v=`.

## Conventions

- Many older files start with `# -*- encoding : utf-8 -*-` (or, inconsistently,
  `# coding: utf-8` — see `app/models/level.rb`). It's not universal: files this port itself wrote
  (`config/application.rb`, `config/routes.rb`, `app/controllers/concerns/locale_selection.rb`,
  and others) have neither. Ruby's been UTF-8-by-default since Ruby 2.0, so the comment is a no-op
  either way — match the surrounding file, don't feel obligated to add it to new ones.
- Hash rockets (`:key => value`) are used throughout, including for symbol keys. Match the
  surrounding file rather than switching to `key:` syntax.
- User-facing strings and Cucumber features are in Russian (or `t()` calls resolving to Russian).
  Code, identifiers, and comments are in English.

## A carried-forward data-safety fix worth knowing about

`app/models/game_passing.rb`'s `AnsweredQuestionsCoder` reads/writes the `answered_questions`
column. Older rows (written before this coder existed, storing full YAML-dumped ActiveRecord
objects) can raise `Psych::DisallowedClass` under Rails' safe YAML loading. `.load` rescues that
and returns `[]` rather than 500ing — see the class comment and
`spec/models/game_passing/answered_questions_spec.rb` ("legacy pre-coder format" spec) for the
reasoning and proof.

## VM scaling proposals

`.github/workflows/vm-scale.yml` watches the production VM's load every fifteen minutes and
**proposes** a resize; it never performs one unasked. `ops/vmscale/gather.sh` makes every `az` call
and prints one JSON document; `ops/vmscale/policy.rb` is a pure function from that document to a
verdict — no network, no shelling out, no clock (`now_utc` arrives in the input) — which is why it
is testable from fixtures and why `spec/ops/vmscale_policy_spec.rb` needs `spec_helper` rather than
`rails_helper`. The shell gathers, the Ruby decides, the environment authorises.

Four things about it are non-obvious:

- **The primary trigger is CPU *credit depletion*, not CPU percentage.** On a burstable SKU 100%
  CPU is the product working — this VM peaks at 99% most days and spent three credits of 288 in the
  week it was measured. Running the bank down is what throttles it to a 20% baseline, and at that
  point the site is unusable while `Percentage CPU` reports a serene 20%. A threshold on CPU% fires
  constantly and means nothing. Memory has its own trigger because it is the axis with an actual
  floor, and there is no graceful degradation on it — the OOM killer takes Postgres or Puma, and
  recovery is a restore rather than a resize.
- **The approval is the authorisation, not a check in the code.** The `apply` job carries
  `environment: vm-resize`, and `ee-vmscale-operator-oidc` has exactly one federated credential
  whose subject is that environment. GitHub does not mint a token for a protected environment until
  a reviewer approves, so a bug in `policy.rb` cannot resize anything — it cannot obtain a
  credential Azure will accept. That guarantee is configuration, not code:
  `docs/runbooks/vm-scaling-setup.md` §5 re-verifies it, and it is worth re-running after any change
  to the identities or the environment.
- **The OIDC subject carries numeric IDs and the plain form matches nothing.** This repository has
  immutable subject claims enabled, so the real subject is
  `repo:mezinster@10500786/encounter-engine@1322568945:environment:…`. Azure matches by exact
  string; a credential registered as `repo:mezinster/encounter-engine:…` fails only at the first
  real run, with `AADSTS70021: No matching federated identity record found`. The comment in
  `deploy.yml` asserted the plain form for months and was wrong. Read the live value from
  `ee-deploy-oidc` rather than any comment, including this one.
- **The operator identity needs two role assignments, and `Virtual Machine Contributor` on the VM is
  only the first.** `az vm resize` is a **PUT on the VM**, which revalidates its network profile and
  therefore requires `Microsoft.Network/networkInterfaces/join/action` on the attached NIC —
  `webVMNic`, a sibling resource outside the VM's own scope. The role *does* grant that action
  (`Microsoft.Network/networkInterfaces/*` is in its definition); the assignment's scope simply
  contains no NIC, so it applies to nothing. The error is `LinkedAuthorizationFailed` and it names
  an action nobody asked for, which reads like the wrong role rather than the wrong scope. This was
  latent from setup until 2026-08-28 because **the cron only ever reaches `observe`**, which uses
  the reader — the first `apply` that ever ran is the one that found it.

  **It is not just the NIC, and the first fix was the wrong shape.** A VM PUT revalidates the whole
  VM model, so every *linked* resource needs its own grant: each NIC (`join/action`) and each
  attached managed disk (`write`). A NIC-scoped grant was added, the next dispatch failed on the OS
  disk, and a data disk was waiting behind that. Granting one resource at a time also re-breaks
  silently whenever a disk is replaced — which a restore or a storage resize does. So
  `vm-scaling-setup.md` §2 now creates **`VM Resize Links (vmscale)`**, two actions, assigned at
  **resource-group** scope: breadth of scope traded for narrowness of capability. That is the one
  place in this setup where an assignment is wider than a single resource, and the runbook's
  check (d) was **amended** to say so rather than left quietly false. The definitions live in
  `ops/vmscale/roles/*.json` as committed files with `__SUB__`/`__RG__` placeholders — this
  repository is public and derives the subscription id at runtime, and
  `spec/ops/vmscale_roles_spec.rb` fails if a real one lands in a role file or if the action list
  grows.
- **A manual dispatch overrides `policy.rb` wholesale, including its budget refusal.** The `Decide`
  step replaces the engine's verdict with the operator's chosen size and sets `apply=true`
  unconditionally. That is right for the scale-down path it was written for — cheaper is always
  under the ceiling — but the `target` input also offers two scale-*up* sizes, and on 2026-08-28 a
  hand-picked `Standard_B2ms` ($70.08 + the $7.50 baseline, against a $45 ceiling) reached
  `az vm resize` with nothing having priced it. It failed on the NIC permission above, not on the
  money. The apply job's `Re-verify the target` step — whose comment promises *"every check is made
  again here"* — now prices the target through `ops/vmscale/affordable.rb`, which shares
  `VMScale::Policy.affordability` with the engine so that one file prices a rung. An over-ceiling
  target needs `accept_over_budget=true`, deliberately, because on a credit subscription
  exhaustion **disables** rather than degrades — see the cost note in that runbook.
- **Absent data is never read as reassuring.** The engine refuses to infer a breach from a short
  metrics window, and equally refuses to infer *calm* from a gap in the 14-day rollup — a day
  missing from any series is unknown, not quiet. The second direction is the one that bites: a
  missed breach declines to act, while an inflated quiet streak proposes shrinking the machine on
  evidence nobody gathered. `gather.sh` drops metric points whose aggregation key Azure omitted
  rather than defaulting them to zero, for the same reason.

Scaling **down** uses the same workflow and the same gate — dispatch it manually with a `target`.
`az vm resize -g MEZINEU -n web --size Standard_B1ms` from a laptop always works too, and nothing
here can intercept it. The 48-hour cooldown suppresses **proposals** only; it is not a lock.

Design, costs, and the deferred alternatives (blue/green, managed Postgres, and why the second is a
prerequisite for the first) are in
`docs/superpowers/specs/2026-08-20-vm-scaling-track-1-design.md`.

## Deployment

Kamal 2, to a single Ubuntu VM on Azure — one instance serves every community, not one Heroku app
per instance as before. `config/deploy.yml` is the deploy config (service, proxy/TLS host, GHCR
registry, the `db` accessory running Postgres with wal-g/Azure Blob backups); `.kamal/secrets`
composes the secret env vars (`SECRET_KEY_BASE`, `DATABASE_URL`, SMTP credentials) from the
environment, never a literal. `.github/workflows/deploy.yml` (`workflow_dispatch`, `deploy` or
`setup`) runs `bundle exec kamal <command>` from CI, authenticating to Azure via OIDC to punch a
just-in-time hole in the NSG for the runner's IP and closing it again afterward. See
`docs/superpowers/specs/2026-08-05-kamal-deployment-design.md` for the design and
`docs/runbooks/restore.md` for restoring the production database.

**Copying a production-access step out of `deploy.yml` means copying what surrounds it, not just
the command.** `perf-probe.yml` did the first and not the second, and broke twice in two days for
two unrelated reasons that were the same mistake:

  * Its job carried no `environment: production`, so `SSH_PRIVATE_KEY`, `AZURE_CLIENT_ID`,
    `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` — all **environment** secrets, none of them
    repository secrets — interpolated to the empty string. Actions does not warn; the run died four
    steps later at `webfactory/ssh-agent` with *"The ssh-private-key argument is empty."* Nor was
    that half the story: `ee-deploy-oidc` trusts exactly one federated subject, ending
    `:environment:production`, so `azure/login` could not have worked either. **Any workflow in this
    repository that touches production needs that line**; `database.yml:44-50` explains it in place.
  * Its `az network nsg rule create` had no retry loop. The Azure CLI on the hosted runner is on
    Python 3.14, where `azure.cli.core` imports across threads and deadlocks on `_ModuleLock`
    (`_frozen_importlib._DeadlockError`, Azure/azure-cli#32980). `deploy.yml` grew a five-attempt
    loop when it hit this; the probe copied the command and left the loop behind. The tell that it
    is a **race and not a misconfiguration** is that `az network nsg rule delete` succeeded on its
    first attempt in the same job, seconds later — so treat a lone `DeadlockError` from any `az`
    call here as flakiness to retry, not as something you broke. Read-only calls
    (`az vm show`, `az monitor metrics list`) have not been observed hitting it; `vm-scale.yml`
    exercises them on a schedule.

Neither failure could have been caught before dispatch: both suites run in the test environment and
neither evaluates a workflow file. This is the same seam the libvips and `!docs/manual` entries
describe — the error exists only between a developer's machine and the thing CI actually runs.

**SMTP failover is a variable, not a set of secrets to rewrite.** Two vendors can serve production
mail, Gmail and Fastmail. `ops/smtp/endpoints.yml` (committed) maps each vendor name to its host
and port; the `MAIL_ROLE` **repository variable** — not a secret — names which one is live right
now. `.github/workflows/deploy.yml` and `.github/workflows/smtp-probe.yml` both resolve `MAIL_ROLE`
through the same pure function, `ops/smtp/roles.rb`, specifically so the deploy and the six-hourly
monitoring probe can never disagree about which vendor production is actually sending through.
Credentials are named by **vendor**, not by role: `SMTP_<VENDOR>_<USE>_<FIELD>`
(`SMTP_GMAIL_DEPLOY_USERNAME`, `SMTP_FASTMAIL_PROBE_PASSWORD`, and so on). That naming replaced an
earlier scheme where a secret's name meant a *role* — `SMTP_SPARE_*` meant "whichever vendor is not
primary right now" — so its correct value inverted on every cutover. Neither mistake that scheme
invited ever actually reached production: a review pass caught the `SMTP_SPARE_*` role-swap gap
before the cutover procedure was ever run (`5139ca8`), and caught a `gh secret set` missing
`--env production` the same way (`ef3ffbf`) — the runbook has never been walked end to end (its own
header still reads `Rehearsed: not yet`). The environment-versus-repository confusion that scheme
invited *did* bite once operationally, in the other direction: the SMTP probe's first live
scheduled run reported `primary not configured`, because `SMTP_USERNAME` lives in the `production`
**environment** while the probe job declares no `environment:` at all, so the value arrived as an
empty string rather than the job failing outright. A value that has to be right in two different
scopes, or right in two different secrets depending on which vendor is live, is a value someone
eventually gets wrong — which is the whole argument for naming by vendor. Naming by vendor instead
means `SMTP_GMAIL_DEPLOY_*` is always Gmail's deploy credential, live or not, so a cutover —
`gh variable set MAIL_ROLE --body fastmail`, then a deploy — never touches a secret at all. See
`docs/runbooks/smtp-failover.md` for the incident procedure and `docs/runbooks/smtp-credentials.md`
for the inventory of all eight secrets and how to rotate each.

`create-heroku-instance <app-name> <TZ> [DEFAULT_LOCALE]` is the old per-instance Heroku
provisioning script (sets `RAILS_ENV=production`, `TZ`, `DEFAULT_LOCALE`, generates a
`SECRET_KEY_BASE`). It is no longer how production is deployed — kept for now as history, not as a
live tool.

**Session secret:** this app has no `config/credentials.yml.enc`/`master.key` and no
`config/initializers/`, so `secret_key_base` (which the cookie session store, and everything else
that signs or encrypts, derives from) comes from the `SECRET_KEY_BASE` environment variable —
Rails' own default lookup, nothing app-specific reads or maps it. **In `development`/`test` Rails
auto-generates one per checkout** (`tmp/local_secret.txt`, gitignored, created on first boot) so a
fresh clone runs with no setup. **In `production` there is no fallback**: boot raises
`ArgumentError: Missing 'secret_key_base' for 'production' environment` if `SECRET_KEY_BASE` is
unset — verified by booting with `RAILS_ENV=production` both with and without it set. Never
introduce a committed default or fallback for production — this repository is public. In the Kamal
deploy, `SECRET_KEY_BASE` is a GitHub Actions secret, read into `.kamal/secrets`, and never
committed.

Historical note: the Merb app read a variable named `SESSION_SECRET_KEY` from
`config/init.rb`, which Task 1 deleted when the Rails skeleton replaced it. Both the Heroku script
and the current Kamal secrets set `SECRET_KEY_BASE`, the name Rails 8 actually reads; nothing in
this codebase reads `SESSION_SECRET_KEY` any more, so don't reintroduce that name expecting it to
do anything.

**Developer-machine credentials: never a literal in a config file.** The same rule as
`SECRET_KEY_BASE` above, extended to the tokens a working session touches. On 2026-08-06 a GitHub
PAT and a GitLab PAT were found sitting as plaintext strings in `~/.claude/settings.json`, read
aloud into a transcript by an ordinary `cat` of that file, and had to be revoked. Both were
`repo`-scoped classic tokens, and neither was load-bearing: `gh` keeps its own OAuth token in
`~/.config/gh/hosts.yml`, `origin` is SSH, and every PR that day was created through `gh`. Full
credentials, zero benefit.

So:

- **Prefer SSH and the `gh`/`glab` CLIs.** They hold their own credentials outside any file that
  gets pasted, quoted or summarised. Nothing in this repository's normal workflow needs a PAT.
- **If a token is genuinely required**, put the value in the environment (a `chmod 600` file your
  shell sources) and let the config reference only the variable *name*. Never the value.
- **Prefer fine-grained, single-repository, expiring tokens** over classic `repo` scope, so a leak
  is bounded in blast radius and in time.
- **When reading a config file, read the line you need** — `grep`, not `cat`. A whole-file dump of
  something under `~/.claude/`, `~/.config/` or `~/.ssh/` is how a secret reaches a transcript.
- A revoked credential left in place is not harmless: it is an invitation to "fix" the broken
  integration later by pasting a fresh one into the same slot. Remove the block, don't blank it.
