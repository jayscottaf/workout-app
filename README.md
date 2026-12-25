# Next Up

A native iPhone workout tracker (SwiftUI + SwiftData, iOS 17+) built around a rotation of days with no fixed schedule. It starts as
**Chest & triceps → Back & biceps → Shoulders & legs**, and the routine is yours to change. Whenever you show up, it offers whichever day is next.

## Opening it

1. Open `NextUp.xcodeproj` in Xcode 16 or newer.
2. Pick an iPhone simulator and press Run.
3. To run on your own phone, select the NextUp target → Signing & Capabilities → choose your Team.

To explore with six weeks of sample history (kept in memory, never saved): Product → Scheme → Edit Scheme → Run →
Arguments → add `-demoData`.
Add `-coachPreview` to see the rule-based coach card on the simulator. On a supported phone,
Apple Intelligence can reword the recap. The planner always supplies the next target.

## What it does

| Area | Behaviour |
| --- | --- |
| Rotation | Offers the day after the one you did last, however long ago. You can pick a different day. |
| Routine | Rename, add, remove and reorder days, and choose the exercises each day starts with, or switch to a ready-made routine (Push / Pull / Legs, Upper / Lower, Full body). Open it from Change → Edit routine on Today, or Settings → Days and exercises. Logged workouts and records are kept. |
| Abs | Add-on offered every few days (default 3, change in Settings). |
| Fast logging | Sets pre-filled with today's target, one tap to confirm, +/- for weight and reps (hold to keep changing, or tap the weight to type it, for big jumps like 135 to 225), rest timer starts by itself. |
| Plates and warm-ups | Barbell and plate-loaded exercises show what to put on each side (45 lb bar, standard plates), on the phone and the Watch. The phone also suggests lighter warm-up sets before the first set; they are not logged. |
| Rest on the Lock Screen | The rest countdown shows on the Lock Screen and in the Dynamic Island (a Live Activity), so you can see it without opening the app. |
| Overtime | After zero, the timer counts up automatically. +15 s adds time to this break only, or starts a fresh 15 seconds in overtime. Set rest saves an interval for that exercise or lets you end the current rest early. |
| Fix a past workout | Open a workout from the calendar or the summary, tap Edit, and change or remove a set. Personal records are worked out again afterwards. |
| Beat last time | Every set shows what you did last time and the number that beats it. |
| Gyms | Each gym has its own equipment list. Machines keep a separate history per station. Free weights and body weight share history across gyms. Removed equipment can be restored. |
| Swap | Choose a substitute for today or keep it as the default for that slot at this gym. A Watch swap applies to today. |
| Finding equipment | Tap the gym name during a workout. Choose a muscle group or search for a station, nickname or exercise. For example, Back shows both back extension options. Search for “lumbar” to find the seated machine. Every gym has the full catalog. Recent equipment comes from the sets you logged at this gym. |
| Using equipment | Tap a row to use the station, then choose an exercise if needed. Next Up remembers the station. Use + for custom machines. If a gym lacks what an exercise needs, tap Swap → My gym doesn't have this. Gyms lists the equipment you have used; Browse all equipment, at the top, opens the full list with search and muscle groups. |
| Changing equipment | On Back extension, tap Swap → Back extension machine to use the seated weight stack. Logged bench sets stay with the bench. Choose Just today to keep the original exercise for next time, or Always here to remember the change at this gym. |
| During a workout | Later, beside Swap, moves an exercise to the end when its machine is busy. The … menu adds any exercise (abs included), sets 2.5, 5 or 10 lb weight steps, keeps a note, and finds other equipment. Un-checking a set shows Undo. Later, steps and Add also work on the Watch. |
| Your own exercises and machines | Not on the list? "Create your own" under Add an exercise makes a new exercise (name, muscle, what it uses, rep range), and "Add a machine that is not listed" makes a new machine. Both then work like built-in ones: suggestions, records, swaps, per-gym equipment and the Watch. Manage them in Settings. |
| 20-minute version | Use a shorter plan with two sets per move. Logged weights still guide the next visit. The full plan keeps its routine set counts and extras. |
| Progress | Review strength, weekly volume and records. The strength chart opens on the exercise you did last, and its list starts with your latest ones. Assisted exercises chart the least help at matching reps. Timed holds track seconds. Neither adds to lifting volume. |
| Cardio | Today → Log cardio starts a timer or records a completed session with optional distance and active calories. No Watch or Health connection required. History is on Progress. Completed Next Up entries use the private workout store and backup. Unfinished timers stay on the original iPhone. |
| Apple Health | Optionally share individual cardio sessions. Reads cardio workouts (runs, walks, rides, elliptical, stairs, hikes and more) and body weight; cardio can count toward the weekly goal. Saves each lifting session as a strength workout. |
| Streak | Counts weeks where you hit your weekly goal (default 3), not days. |
| Pounds or kilograms | Settings → Workout → Units. Weights are always saved in pounds, so switching never changes your history; what is shown and typed, the plates (20 kg bar, kilogram plates) and the weight steps (5 lb ↔ 2.5 kg) and cardio distance (miles or km) follow the choice, on the phone and the Watch. |
| Export | Settings → Your data → Export workouts (CSV) creates a spreadsheet of logged sets with separate columns for seconds and assistance where needed. |
| Import | Review Strong or Hevy CSV files before saving. Check unlabeled units, gym, machine assignments, exercise matches and skipped rows. Workouts within a minute of an existing start are skipped. |
| Backup | Save a private JSON copy in Settings → Your data. Restore on a fresh setup once iCloud has finished syncing. Full restore protects existing lifting and gym data. Restore missing cardio only merges sessions without changing your setup or writing to Health. |
| First run | Say how many days a week you train and pick a routine (one is suggested), then pounds or kilograms and a lighter or standard starting guess. Everything can be changed later. |
| Supersets | In a workout, the … menu → Superset with… pairs two exercises; logging a set jumps to the other one, and rest starts after each round. |
| Machine settings | Name each station and save its notes, stack start and increment. Choose one before the first set to make it the preferred machine here. The Watch also shows setup notes. |
| How it felt | Tap … on a logged set to mark it easy, hard or failed, or to remove it. All easy at the top of the range jumps two steps; a failed set holds the weight. Optional. |
| Larger Text | The logging screen puts the active set first for larger text. Logging and editing give weight and reps separate rows when needed so a weight like 127.5 stays readable. |
| iCloud | Workouts, gyms, exercises, exercise notes, the routine and training settings sync through your private iCloud when it is on for the app. A new iPhone takes the settings already in iCloud. Notification and coach choices stay on each phone. |
| Privacy | Review the share text before choosing a recipient. Previous sets and the next plan are opt-in. The app and website policies are in docs/privacy.md and site/privacy.html. |
| Anonymous usage | On once first setup is done (its last screen says so), off in Settings > Your data. iPhones set up before it existed stay off until switched on. `NextUp/Core/UsageEvent.swift` lists everything that can be sent. It goes to TelemetryDeck, only from release builds, and only once `Usage.appID` is set. |

A top set can offer a one-step change while logging. Accept it to change the next set or keep the current weight.
When a save fails, keep the app open and use Retry save. If the saved database cannot open, logging stays paused.

## Apple Watch

The Watch app (`NextUpWatch`, watchOS 10+) is installed with the iPhone app. The phone keeps all the data; the Watch
shows today's workout and sends back what you do on it.

- **Today:** the workout that is next, with Start and the 20 minute version.
- **Log a set:** tap weight or reps, turn the crown to change it, tap Log set (or double tap your fingers on newer Watches).
- **Rest:** a countdown ring that taps your wrist when rest is over.
- **Live:** swipe left for elapsed time, heart rate and calories, plus Swap and Finish.
- **Summary:** sets, records, calories and average heart rate.

A workout started on either device shows on both. The Watch records heart rate and calories and saves the workout to
Apple Health; when it does, the phone does not save a second copy. Sets logged while the phone is out of reach are
delivered when it is back in range. Starting a workout and swapping an exercise need the phone nearby.

To try the Watch screens with sample data and no phone, run the `NextUpWatch` scheme with the `-demoData` argument.

## The suggestion rules, in plain language

Each exercise has a rep range, for example 8 to 12.

- **Normal day:** same weight as last time, aim for one more rep on each set.
- **Top of the range on every set:** next time the weight goes up by one real step on that equipment
  (each piece of equipment has its own step size, set under Gyms).
- **A different weight on each set:** each set is judged by itself, so one that reaches the top goes up, and one
  that falls short twice in a row drops back, without the others.
- **One session without progress:** nothing changes, try again.
- **Two in a row without progress:** hold the weight and match last time. If reps fell below the bottom of the
  range, drop about 10% and rebuild.
- **Two to four weeks away:** start about 10% lighter, but keep the weight on sets that reached the top of the
  range, or where one step would be a cut of more than 15% (small dumbbells).
- **More than four weeks away:** start about 10% lighter.
- **During the workout:** log a different weight than planned and the sets still to come follow the last one you logged.
- **How it felt (optional):** every set marked easy at the top of the range jumps two steps; any set marked
  failed holds the weight until every set is clean. With a different weight on each set, this only changes that set.
- **First time on a machine:** a light starting guess; whatever you log becomes the baseline.

A set is a personal record when it is the heaviest weight, the most reps at that heaviest weight, or the best estimated
strength (sets of up to 12 reps) so far on that same equipment. Each exercise gets at most one a workout, on its best
set. Body weight moves, holds and assisted machines keep their own rules. The first session never counts, because there is nothing to beat yet.

## Layout

```
NextUp/Core/        The rules: catalog, rotation, suggestions, swaps, records, streak, recap. Plain Swift, no UI.
NextUp/Models/      What is saved on the phone (SwiftData).
NextUp/Services/    Saving and loading, Apple Health, rest timer, Apple Watch connection.
NextUp/Views/       The screens.
NextUp/Design/      Colours, fonts, shared pieces.
NextUpWatch/        The Apple Watch app: screens, connection to the phone, heart-rate recording.
NextUpRestActivity/ The small extension that draws the rest countdown on the Lock Screen.
Shared/             The data the phone and the Watch send each other, plus the plate and warm-up maths.
NextUpUITests/      Drives the app in the simulator through the main flow and screenshots each step.
Tests/              Unit tests for the rules.
docs/               The privacy policy web page.
site/               Landing page, waitlist and feature voting API.
promo/              Remotion video project, screenshots and voiceovers.
```

## Tests

Run the rules and coach tests on macOS or Linux.

```bash
swift test
```

For the iPhone walkthrough and regression tests, choose a simulator installed on your Mac.

```bash
xcodebuild test -project NextUp.xcodeproj -scheme NextUp \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -skip-testing:NextUpUITests/MarketingShotsTests
```

GitHub runs the rules and walkthrough on pull requests and pushes to `main`. Both simulator jobs check the test result.
The separate marketing workflow runs both screenshot tests.
The integration suite exercises backup, import, late and repeated Watch logs, and a simulated disk-write failure in isolated stores. Test real Health permissions and
Apple Intelligence on a supported device before release.

## Website and videos

Use `main` for the app, site and promotional assets. With Node 22.13 or newer in the 22.x series,
run these checks from the repository root.

```bash
npm --prefix site ci
npm --prefix site test
npm --prefix promo ci
npm --prefix promo run lint
npm --prefix promo run build
```

The website tests use in-memory storage. For a Vercel deployment, set the project root to
`site`, connect a private Blob store (`BLOB_READ_WRITE_TOKEN`), set a stable secret
`HASH_SALT` and check the allowed hosts in `site/api/_lib.js`. Exports stay disabled until
`EXPORT_KEY` is set. The beta buttons go to the waitlist until a public TestFlight link is
available. Signups are stored for later invitations. The site does not send email.

Run `npm --prefix promo run dev` to preview videos in Remotion Studio. Set
`REMOTION_BROWSER_EXECUTABLE` to a local Chrome executable to override the default browser.

### Cardio upgrades and release checks

The first launch stages completed Build 29 entries from cardio.json, keeps their UUIDs, saves SwiftData and only then removes those entries from the timer file. Version 2 backups include completed Next Up cardio and the weekly goal switch. Version 1 backups remain readable. Apple Health imports are display-only and never enter this record type or export. Matching uses a shared ID or matching activity and similar start and end times, within 20% of the shorter duration capped at two minutes.

Before relying on cross-device sync, confirm the CardioRecord and SavedSettings schemas and the ExercisePrefs note field in the development CloudKit container, review and deploy the additive schema to production, then test with two iPhones on the same iCloud account. Check a save, a repeat restore, a late Health import, an offline reconnect and a deletion. Confirm no duplicate day credit or monthly distance.
