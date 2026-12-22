# LifeHub

A native SwiftUI iPhone app for your calendar, Woolworths shifts and pay, and money in one place.
Everything stays on the phone. It works offline and can be locked with Face ID.

## Install from Windows, free (no Mac)

GitHub builds the app on one of its Macs, and Sideloadly puts it on your iPhone with your free Apple ID.

**Once (about 30 minutes)**
1. Make a free account at github.com and install **GitHub Desktop** (desktop.github.com).
2. In GitHub Desktop: File > Add local repository > choose this LifeHub folder > "create a repository" > Publish repository.
   Untick "Keep this code private": building is free and unlimited only for public repositories.
3. On github.com, open the repository > **Actions** tab. A build starts by itself (about 15–25 minutes).
   - Green tick: open the run and download **LifeHub-ipa** under Artifacts. Unzip it to get LifeHub.ipa.
   - Red cross: open the failed step, copy the red error lines, and send them to Claude to fix. Push the fix in GitHub Desktop and it builds again.
4. Install **iTunes from apple.com** (not the Microsoft Store version) and **Sideloadly** (sideloadly.io).
5. On the iPhone: Settings > Privacy & Security > Developer Mode > On (the phone restarts).
6. Plug the iPhone into the ThinkPad, tap Trust on the phone. In Sideloadly, pick the iPhone, enter your Apple ID, drag in LifeHub.ipa, press Start.
7. On the iPhone: Settings > General > VPN & Device Management > your Apple ID > Trust. Open LifeHub.

**Every 7 days**
A free Apple ID signs apps for 7 days. Turn on Sideloadly's automatic refresh (and "Sync with this iPhone over Wi-Fi" in iTunes) so it renews while your ThinkPad is on and on the same Wi-Fi as your phone.
If it ever expires, plug in and press Start again with the same .ipa. Don't delete the app first, and your data stays.

**Updates**
Change the code, press Commit and Push in GitHub Desktop, wait for the green tick, and install the new LifeHub.ipa the same way. Your data stays.

**Limits of a free Apple ID**: 3 sideloaded apps at a time and 10 App IDs a week (LifeHub uses 2: the app and its widgets).
Never put backups or bank CSVs in this folder: the repository is public. The .gitignore file already blocks the usual names.

## Build on a Mac instead

## What you need

- A Mac with **Xcode 26** or later (a uni Mac lab, a friend's Mac, or a rented cloud Mac).
- An **Apple ID** signed in to Xcode (Xcode > Settings > Accounts).
  - Free Apple ID: the app installs on your iPhone but stops opening after 7 days. Rebuild it from Xcode to renew.
  - Apple Developer Program (A$149/yr): no 7-day limit, and you can use TestFlight.
- An iPhone on **iOS 18 or later**, with **Developer Mode** turned on (Settings > Privacy & Security > Developer Mode).

## Build and install (about 15 minutes)

1. Copy this folder to the Mac.
2. Install XcodeGen. In Terminal: `brew install xcodegen` (Homebrew: https://brew.sh).
3. Open `project.yml` and change `com.pavankumar` (it appears twice) to something unique to you. Bundle IDs must be unique across all Apple accounts.
4. In Terminal, in this folder: `xcodegen generate`. This creates `LifeHub.xcodeproj`.
5. Open `LifeHub.xcodeproj` in Xcode.
6. Select the **LifeHub** target > Signing & Capabilities > Team: choose your Apple ID. Do the same for **LifeHubWidgets**.
   Both targets must show the same App Group (`group.<your prefix>.lifehub`). If Xcode shows a red App Groups error, click the refresh button next to the group, or untick and re-tick it.
7. Plug in your iPhone, pick it as the run destination at the top of Xcode, and press **Run** (⌘R).
8. The first time, iOS blocks the app: on the iPhone go to Settings > General > VPN & Device Management, tap your Apple ID, and tap **Trust**.

## Run the tests

In Xcode press **⌘U** (Product > Test). The tests cover:

- Pay: weekday, Saturday, Sunday before 9am, Christmas Eve from 7pm, the overnight rate after 3 hours, minimum engagement, daily and weekly overtime, part-time and flat rates.
- Tax: ATO 2026–27 Scale 1 and 2, fortnightly, no TFN, super at 12%.
- The assistant's spending, income and deadline answers, and its no-AI fallback.
- Uber-style entered earnings (no tax withheld, no super), bank CSV import (CommBank style, debit/credit columns, duplicates) and clash detection.

## First-time setup in the app

1. **Work > Employers & pay rules > Woolworths**: check your base rate, level and pay day.
   The defaults are casual Store Team Member Level 1, $28.26 base ($35.33 with casual loading).
2. Add your other jobs under Work > Employers & pay rules.
   - Hourly jobs (for example Pinnacle): choose "Hourly rate", the General Retail Award or Flat rate preset, and the rate.
   - Uber or other gig work: tap "Add Uber", or choose "I enter what I earn". On each shift you type what you earned; no tax or super is estimated.
   Only one hourly job should use the tax-free threshold (Scale 2). Set the others to Scale 1.
3. When pay lands in your bank, open Work and tap **Record pay received** under that employer. It fills in the estimated net pay as income; change it to the real amount. Adding a payslip does the same thing.
4. **Calendar > 🎓 Courses**: add each course with its teaching dates, then its weekly classes (day, time, room) and its assignments, quizzes and exams (due date and weight).
   Classes repeat every week until the last day of classes. You're reminded a week and a day before assignments, and a day and 2 hours before exams.
   To skip a class in the mid-semester break, delete that one occurrence from the calendar.
5. **Money > Accounts**: set opening balances to what your bank app shows today.
6. **Money > Recurring payments**: add rent, phone and subscriptions.
7. **Settings**: turn on Face ID, and Apple Calendar sync if you want shifts to show in the Calendar app.
8. Add widgets. Long-press the Home Screen > Edit > Add Widget > LifeHub ("Next up" or "Today").
   For the Lock Screen: long-press the Lock Screen > Customise > Lock Screen > tap the widget area > LifeHub.

## Ask LifeHub (the assistant)

Tap **Ask** at the top of Home. Questions like "How much did I spend this week?", "What's my income this week?" or "When is my next deadline?" are answered from your data.

- It uses Apple's on-device model (iOS 26 with Apple Intelligence turned on: Settings > Apple Intelligence & Siri). Your iPhone 17 Pro supports it.
  It runs on the phone, works offline and nothing is sent anywhere.
- The app works out every number itself and hands it to the model; the model only picks what to look up and words the answer.
- With Apple Intelligence off, common questions still get a direct answer from your data.

## Check it on your iPhone

Tick these off on the real phone:

- [ ] Add a Woolworths shift. It shows on the Calendar tab in green, and the Work tab shows its pay.
- [ ] Add a uni class that overlaps the shift. A red clash warning shows on Home and in Calendar.
- [ ] Add a shift on Thu 24 Dec from 3pm to 9pm. The pay breakdown shows 2 hours at the public holiday rate.
- [ ] Mark a past shift as worked with different actual times. The row shows the difference from the roster.
- [ ] Add an expense over a budget's alert level. A notification arrives.
- [ ] Settings > Send a test notification. It arrives with the phone locked.
- [ ] Add the Lock Screen widget. It shows your next event and moves on after the event ends.
- [ ] Open the app within 30 minutes of a shift. A Live Activity appears on the Lock Screen.
- [ ] Turn on Face ID, leave the app and come back. It asks to unlock.
- [ ] Settings > Back up now, then Restore from that file. Everything comes back.
- [ ] Import a CSV from your bank. Categories are guessed, and importing the same file again marks the rows as already imported.
- [ ] Add a payslip from a PDF. Check the amounts it found against the payslip, then compare with your shifts.
- [ ] Add a course with a Monday lecture. It shows every Monday until the last day of classes.
- [ ] Add an exam that overlaps a shift. A red clash shows on Home.
- [ ] Ask "How much did I spend this week?" and check the answer against the Money tab.
- [ ] Turn Apple Intelligence off and ask again. You still get a direct answer.
- [ ] Switch iPhone to Dark Mode. Every screen stays readable.

## Project layout

```
App/
  Payroll/     PayrollEngine, pay rule presets, ATO tax tables, SA public holidays (plain Swift, unit-tested)
  Core/        SwiftData models, storage, settings
  Services/    ShiftSync (shift → calendar → pay → forecast), conflicts, finance forecast, notifications,
               Apple Calendar, Live Activities, Face ID, backup, CSV import, payslip reading
  UI/          Home, Calendar, Work, Money, Settings screens and the shared design system
Shared/        Code used by both the app and the widgets (App Group, widget snapshot, Live Activity)
Widgets/       Home Screen, Lock Screen and Live Activity widgets
Tests/         XCTest unit tests
project.yml    XcodeGen project definition
```

## Limits worth knowing

- Pay, tax and super are estimates. Your payslip shows what you're actually paid, and your tax return decides the tax you owe.
- The Woolworths penalty table comes from an independent summary of the Woolworths Australian Food Group Agreement 2024.
  Check it against your first payslip; you can edit every band under Employers & pay rules.
- Public holidays are loaded for South Australia from December 2026 to December 2027. Add later years in Settings.
- Live Activities can only be started while the app is open (an iOS rule), so open LifeHub before a shift to get one.
- Apple Calendar sync copies LifeHub events into a "LifeHub" calendar. Changes made to them in the Calendar app aren't copied back.
- Payslip reading pulls out the numbers it can find. Always check them before you save.
