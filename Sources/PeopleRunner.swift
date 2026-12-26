import AppKit
import Contacts
import CoreAudio

extension Sound {
    private static func text(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v?.takeRetainedValue() as String? : nil
    }
    private static func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> UInt32? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain), v = UInt32(0), size = UInt32(4)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    /// What sound can play on, or come from.
    static func devices(input: Bool) -> [(id: AudioObjectID, device: SoundJob.Device)] {
        let scope = input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            // Some are there for one app only and can't be chosen.
            guard number(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope) == 1, number(id, kAudioDevicePropertyIsHidden, scope) != 1, let name = text(id, kAudioObjectPropertyName) else { return nil }
            let kind = number(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) ?? 0
            return (id, SoundJob.Device(name: name, builtIn: kind == kAudioDeviceTransportTypeBuiltIn, bluetooth: kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE))
        }
    }

    static func current(input: Bool) -> AudioObjectID? {
        var a = AudioObjectPropertyAddress(mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), v = AudioObjectID(0), size = UInt32(4)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &v) == noErr && v != 0 ? v : nil
    }

    static func use(_ id: AudioObjectID, input: Bool) -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), v = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, 4, &v) == noErr
    }

    static func run(_ job: SoundJob) -> Outcome {
        switch job {
        case .list:
            let all = devices(input: false), now = current(input: false)
            guard !all.isEmpty else { return .failed("This Mac has nothing to play sound on") }
            return .list("Return switches to it", all.map { d in Suggestion(title: d.device.name, detail: d.id == now ? "In use" : "Play sound here", symbol: d.id == now ? "speaker.wave.2.fill" : "speaker", actions: [.tool(.ability(.sound(.use(d.device.name, input: false))))]) })
        case .use(let name, let input):
            let all = devices(input: input)
            guard let i = SoundJob.match(name, all.map(\.device)) else { return .failed("\u{201C}\(name)\u{201D} isn't connected. There is: \(all.map(\.device.name).joined(separator: ", "))") }
            return use(all[i].id, input: input) ? .done("\(input ? "Listening with" : "Sound plays on") \(all[i].device.name)") : .failed("\(all[i].device.name) couldn't be chosen")
        }
    }
}

@MainActor
enum People {
    private struct Found { var name: String; var ways: [(label: String, value: String)] }

    static func run(_ job: PeopleJob) async -> Outcome {
        guard case .reach(let way, let rest) = job else { return .done("") }
        // A number or an address needs no Contacts.
        for (name, message) in PeopleJob.cuts(rest) {
            let bare = name.replacingOccurrences(of: " ", with: "")
            if bare.contains("@") ? Interpreter.groups("[^ @]+@[^ @]+\\.[a-z]+", bare) != nil : (way != .email && Interpreter.groups("\\+?[0-9() -]{3,}", bare) != nil) { return open(way, bare, message, name) }
        }
        let store = CNContactStore()
        if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined { _ = try? await store.requestAccess(for: .contacts) }
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return .failed("To find people, Lily needs your contacts. Allow it in System Settings > Privacy & Security > Contacts") }
        let cuts = PeopleJob.cuts(rest)
        let hit: (people: [Found], message: String)? = await Task.detached {
            for (name, message) in cuts { let f = find(name, way, store); if !f.isEmpty { return (f, message) } }
            return nil
        }.value
        guard let hit else { return .failed("Nobody in your contacts is called \u{201C}\(cuts.last?.name ?? rest)\u{201D}") }
        let ways = hit.people.flatMap { p in p.ways.map { (p.name, $0.label, $0.value) } }
        guard !ways.isEmpty else { return .failed("\(hit.people[0].name) has no \(way == .email ? "email address" : "number") in your contacts") }
        if ways.count == 1 { return open(way, ways[0].2, hit.message, ways[0].0) }
        return .list("Which one?", ways.prefix(8).compactMap { w in PeopleJob.link(way, w.2, hit.message).map { Suggestion(title: w.0, detail: [w.1, w.2].filter { !$0.isEmpty }.joined(separator: ": "), symbol: "person.crop.circle", actions: [.openURL($0)]) } })
    }

    nonisolated private static func find(_ name: String, _ way: PeopleJob.Way, _ store: CNContactStore) -> [Found] {
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey].map { $0 as CNKeyDescriptor } + [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
        let all = (try? store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)) ?? []
        // Contacts also finds "Annabel" for "Ann", so the whole names come first and alone.
        let key = name.lowercased().split(separator: " ").map(String.init)
        let whole = all.filter { c in let parts = "\(c.givenName) \(c.familyName) \(c.nickname) \(c.organizationName)".lowercased().split(separator: " ").map(String.init); return key.allSatisfy(parts.contains) }
        return whole.map { c in
            let phones = c.phoneNumbers.map { (CNLabeledValue<NSString>.localizedString(forLabel: $0.label ?? ""), $0.value.stringValue) }, mails = c.emailAddresses.map { (CNLabeledValue<NSString>.localizedString(forLabel: $0.label ?? ""), $0.value as String) }
            return Found(name: CNContactFormatter.string(from: c, style: .fullName) ?? name, ways: way == .email ? mails : way == .call ? phones : phones + mails)
        }
    }

    private static func open(_ way: PeopleJob.Way, _ to: String, _ message: String, _ name: String) -> Outcome {
        guard let u = PeopleJob.link(way, to, message), NSWorkspace.shared.open(u) else { return .failed("That couldn't be opened") }
        return .done(way == .text || way == .email ? "It's ready for \(name). Look it over and send it yourself" : "Calling \(name). Your Mac asks first")
    }
}

/// Everything but the ones you name.
@MainActor
enum OtherApps {
    static func run(_ keep: [AppEntry], closing: Bool) -> Outcome {
        let front = GuardedInput.frontApp()
        let others = AppCatalog.runningApps.filter { a in
            a != .current && a.bundleIdentifier != "com.apple.finder" && !(keep.isEmpty && a == front) && !keep.contains { ($0.path == a.bundleURL?.path && !$0.path.isEmpty) || $0.name == a.localizedName }
        }.filter { closing || !$0.isHidden }
        guard !others.isEmpty else { return .done("Nothing else is \(closing ? "open" : "showing")") }
        if !closing { others.forEach { $0.hide() }; return .done("Hid \(others.count) app\(others.count == 1 ? "" : "s")") }
        guard Runner.confirm("Close \(others.count) app\(others.count == 1 ? "" : "s")?", others.compactMap(\.localizedName).joined(separator: ", "), button: "Close") else { return .done("Left everything open") }
        others.forEach { $0.terminate() }
        return .done("Closing \(others.count) app\(others.count == 1 ? "" : "s")")
    }
}
