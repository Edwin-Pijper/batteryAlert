// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.

// Unit tests. tests/unit-tests.sh compiles this file together with all files in Sources/
// (except Sources/main.swift) and runs the result. No Xcode or XCTest is needed.

import Cocoa

var checks = 0
var failures = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("    FAIL (line \(line)): \(message)")
    }
}

func section(_ title: String) {
    print("• \(title)")
}

let languages = ["en", "nl", "de", "fr", "es", "it", "pt", "ru", "ja", "zh", "ko", "pl", "tr"]

// MARK: - Settings: defaults

section("Settings: defaults")
Settings.resetAll()

check(Settings.warningThreshold == Config.warningThreshold, "warningThreshold default")
check(Settings.redUpTo == Config.redUpTo, "redUpTo default")
check(Settings.yellowUpTo == Config.yellowUpTo, "yellowUpTo default")
check(Settings.checkInterval == Config.checkInterval, "checkInterval default")
check(Settings.alarmRepeatInterval == Config.alarmRepeatInterval, "alarmRepeatInterval default")
check(Settings.alarmRepeatInterval == 30, "alarmRepeatInterval default is 30 seconds")
check(Settings.soundAlarm == Config.soundAlarmDefault, "soundAlarm default")
check(Settings.soundAlarm, "sound alarm is on by default")
check(!Settings.showTestMenuItem, "showTestMenuItem is off by default")
check(!Settings.showStartupMessage, "showStartupMessage is off by default")
check(!Settings.showAlreadyRunningMessage, "showAlreadyRunningMessage is off by default")
check(Settings.singleInstance, "singleInstance is on by default")
check(Settings.redUpTo <= Settings.yellowUpTo, "red limit is not above the yellow limit")
check(Settings.warningThreshold >= 1 && Settings.warningThreshold <= 99, "warningThreshold in 1...99")
check(Settings.systemSounds.contains(Settings.alarmSoundName), "default alarm sound is a known system sound")

let keys = Settings.all.map { $0.key }
check(Set(keys).count == keys.count, "setting keys are unique")
for def in Settings.all {
    switch def.kind {
    case .int(let lo, let hi, _):
        let value = Settings.currentNumber(def.key)
        check(value >= Double(lo) && value <= Double(hi), "default of \(def.key) is inside its allowed range")
    case .double(let lo, let hi, _):
        let value = Settings.currentNumber(def.key)
        check(value >= lo && value <= hi, "default of \(def.key) is inside its allowed range")
    case .choice(let options):
        check(options.contains(Settings.currentString(def.key)), "default of \(def.key) is one of the options")
    case .bool, .text:
        break
    }
}

// MARK: - Settings: changing and limits

section("Settings: changing values and limits")
var notifications = 0
let observer = NotificationCenter.default.addObserver(forName: Settings.didChange, object: nil, queue: nil) { _ in
    notifications += 1
}

Settings.setNumber("warningThreshold", 500)
check(Settings.warningThreshold == 99, "too high a value is limited to the maximum")
Settings.setNumber("warningThreshold", -3)
check(Settings.warningThreshold == 1, "too low a value is limited to the minimum")
Settings.setNumber("warningThreshold", 35)
check(Settings.warningThreshold == 35, "valid value is stored")
Settings.setNumber("checkInterval", 1)
check(Settings.checkInterval == 5, "checkInterval minimum is 5 seconds")
Settings.setNumber("speechDelay", 99)
check(Settings.speechDelay == 10, "speechDelay maximum is 10 seconds")
Settings.setNumber("alertIconSize", 1000)
check(Settings.alertIconSize == 128, "alertIconSize maximum is 128")
Settings.setNumber("doesNotExist", 1)
check(Settings.definition("doesNotExist") == nil, "unknown setting is ignored")
Settings.setBool("showTestMenuItem", true)
check(Settings.showTestMenuItem, "bool is stored")
Settings.soundAlarm = false
check(!Settings.soundAlarm, "sound alarm can be switched off")
Settings.setString("alarmSoundName", "Glass")
check(Settings.alarmSoundName == "Glass", "string is stored")
check(notifications >= 7, "a notification is posted for every change")

Settings.resetAll()
check(Settings.warningThreshold == Config.warningThreshold, "reset restores warningThreshold")
check(Settings.soundAlarm == Config.soundAlarmDefault, "reset restores the sound alarm")
check(!Settings.showTestMenuItem, "reset restores showTestMenuItem")
check(Settings.alarmSoundName == Config.alarmSoundName, "reset restores the alarm sound")
NotificationCenter.default.removeObserver(observer)

// MARK: - Own warning text

section("Own warning text")
check(Settings.warningTitle == currentText().title, "empty own text gives the standard title")
Settings.setString("customWarningText", "  Plug in the charger!  ")
check(Settings.warningTitle == "Plug in the charger!", "own text is used (spaces trimmed)")
Settings.setString("customWarningText", "   ")
check(Settings.warningTitle == currentText().title, "text with only spaces gives the standard title")

// Security: the own text is treated as plain text, never as a format string
Settings.setString("customWarningText", "%@ %d %s %n %@")
check(Settings.warningTitle == "%@ %d %s %n %@", "format characters in own text stay plain text")
_ = warningBody(for: BatteryStatus(percent: 20, isOnACPower: false, minutesToEmpty: 30))
let longText = String(repeating: "A", count: 100_000)
Settings.setString("customWarningText", longText)
check(Settings.warningTitle.count == 100_000, "very long own text does not crash")
Settings.resetAll()

// MARK: - Popup translations

section("Popup translations (Localization.swift)")
check(Set(translations.keys) == Set(languages), "all 13 languages are present")
for (code, text) in translations {
    check(!text.title.isEmpty && !text.close.isEmpty && !text.soundAlarm.isEmpty, "\(code): title, close and sound alarm texts")
    check(!text.calculating.isEmpty && !text.pluggedIn.isEmpty, "\(code): calculating and plugged-in texts")
    check(String(format: text.bodyFormat, 20).contains("20"), "\(code): bodyFormat shows the percentage")
    check(text.timeRemaining.contains("%@"), "\(code): timeRemaining has a placeholder")
    check(text.started.contains("%@"), "\(code): started has a placeholder")
    check(text.alreadyRunning.contains("%@"), "\(code): alreadyRunning has a placeholder")
    check(String(format: text.timeRemaining, "1 h").contains("1 h"), "\(code): timeRemaining can be filled in")
}

// MARK: - Popup text

section("Popup text")
let onBattery = warningBody(for: BatteryStatus(percent: 20, isOnACPower: false, minutesToEmpty: 83))
check(onBattery.contains("20"), "text shows the percentage")
check(onBattery.contains("23"), "text shows the estimated time (83 minutes = 1 h 23 min)")
check(onBattery.components(separatedBy: "\n").count == 2, "text has two lines: percentage and time")
check(warningBody(for: BatteryStatus(percent: 20, isOnACPower: true)).contains(currentText().pluggedIn),
      "plugged in: shows the plugged-in text")
check(warningBody(for: BatteryStatus(percent: 20, isOnACPower: false)).contains(currentText().calculating),
      "no estimate yet: shows the calculating text")

// MARK: - Menu, Preferences and Help translations

section("Menu, Preferences and Help translations (UIStrings.swift)")
check(Set(uiStrings.keys) == Set(languages), "all 13 languages are present")
let requiredKeys = ["menu.quit", "menu.preferences", "menu.help", "menu.testWarning", "prefs.reset", "prefs.cancel",
                    "unit.seconds", "prefs.note", "prefs.resetQuestion", "prefs.resetInfo", "help.settingsHeading",
                    "help.body"] + Settings.all.flatMap { [$0.titleKey, $0.helpKey] }
func headingCount(_ body: String) -> Int {
    body.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }.count
}
let englishHeadings = headingCount(uiStrings["en"]?["help.body"] ?? "")
check(englishHeadings >= 8, "English help text has at least 8 sections")
for language in languages {
    guard let texts = uiStrings[language] else {
        check(false, "\(language): no dictionary")
        continue
    }
    for key in requiredKeys {
        check(!(texts[key] ?? "").isEmpty, "\(language): missing text for \(key)")
    }
    check(headingCount(texts["help.body"] ?? "") == englishHeadings, "\(language): same number of help sections as English")
    check((texts["help.body"] ?? "").contains("gnu.org/licenses/gpl-3.0"), "\(language): help text mentions the GPLv3 license")
}

// MARK: - System sounds

section("System sounds")
for name in Settings.systemSounds {
    check(NSSound(named: name) != nil, "system sound \(name) exists")
}

// MARK: - Battery

section("Battery")
if let battery = readBattery() {
    check(battery.percent >= 0 && battery.percent <= 100, "percentage is between 0 and 100")
    if let minutes = battery.minutesToEmpty {
        check(minutes >= 0, "estimated minutes are not negative")
    }
} else {
    print("    (no battery found: skipped)")
}

// MARK: - Result

Settings.resetAll()
print("")
print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
