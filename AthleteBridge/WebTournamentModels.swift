import Foundation

// Models for the web tournament manager's Firestore collections
// (webTournaments / webPlayers), mirroring public/tournament/index.html.
// The score/advancement logic here is a direct port of the web JS — keep the
// two in sync if the web manager's rules change.

enum WebTournamentEvents {
    static let displayNames: [String: String] = [
        "mens_singles": "Men's Singles",
        "womens_singles": "Women's Singles",
        "mens_doubles": "Men's Doubles",
        "womens_doubles": "Women's Doubles",
        "mixed_doubles": "Mixed Doubles",
        "senior_mens_singles": "Senior Men's Singles",
        "senior_womens_singles": "Senior Women's Singles",
        "senior_mens_doubles": "Senior Men's Doubles",
        "senior_womens_doubles": "Senior Women's Doubles",
        "senior_mixed_doubles": "Senior Mixed Doubles",
        "junior_boys_singles": "Junior Boys' Singles",
        "junior_girls_singles": "Junior Girls' Singles",
        "junior_boys_doubles": "Junior Boys' Doubles",
        "junior_girls_doubles": "Junior Girls' Doubles",
        "junior_mixed_doubles": "Junior Mixed Doubles",
    ]

    static func displayName(_ key: String) -> String {
        displayNames[key] ?? key.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// App-side participant event names → web event keys (for create-from-app).
    static let appEventKeys: [String: String] = [
        "Men's Doubles": "mens_doubles",
        "Women's Doubles": "womens_doubles",
        "Mixed Doubles": "mixed_doubles",
    ]
}

struct WebSetScore: Hashable {
    var s1: Int?
    var s2: Int?

    static let empty = WebSetScore(s1: nil, s2: nil)

    static func parse(_ raw: Any?) -> WebSetScore {
        guard let dict = raw as? [String: Any] else { return .empty }
        return WebSetScore(s1: intOrNil(dict["s1"]), s2: intOrNil(dict["s2"]))
    }

    var firestoreValue: [String: Any] {
        ["s1": s1 as Any? ?? NSNull(), "s2": s2 as Any? ?? NSNull()]
    }
}

struct WebMatch: Identifiable, Hashable {
    let id: String
    var round: Int
    var pos: Int
    var p1: String?
    var p2: String?
    var sets: [WebSetScore]
    var win: String?
    var bye: Bool
    var next: String?
    var slot: String?
    var loseNext: String?
    var loseSlot: String?
    var bracket: String   // "W" | "L" | "GF" | "RR"
    var court: Int?
    var scheduledTime: String?

    static func parse(_ raw: Any?) -> WebMatch? {
        guard let d = raw as? [String: Any], let id = d["id"] as? String else { return nil }
        var sets = (d["sets"] as? [Any] ?? []).map { WebSetScore.parse($0) }
        while sets.count < 3 { sets.append(.empty) }
        return WebMatch(
            id: id,
            round: intOrNil(d["round"]) ?? 1,
            pos: intOrNil(d["pos"]) ?? 0,
            p1: d["p1"] as? String,
            p2: d["p2"] as? String,
            sets: sets,
            win: d["win"] as? String,
            bye: d["bye"] as? Bool ?? false,
            next: d["next"] as? String,
            slot: d["slot"] as? String,
            loseNext: d["loseNext"] as? String,
            loseSlot: d["loseSlot"] as? String,
            bracket: d["bracket"] as? String ?? "W",
            court: intOrNil(d["court"]),
            scheduledTime: d["scheduledTime"] as? String
        )
    }

    var firestoreValue: [String: Any] {
        [
            "id": id,
            "round": round,
            "pos": pos,
            "p1": p1 as Any? ?? NSNull(),
            "p2": p2 as Any? ?? NSNull(),
            "sets": sets.map { $0.firestoreValue },
            "win": win as Any? ?? NSNull(),
            "bye": bye,
            "next": next as Any? ?? NSNull(),
            "slot": slot as Any? ?? NSNull(),
            "loseNext": loseNext as Any? ?? NSNull(),
            "loseSlot": loseSlot as Any? ?? NSNull(),
            "bracket": bracket,
            "court": court as Any? ?? NSNull(),
            "scheduledTime": scheduledTime as Any? ?? NSNull(),
        ]
    }
}

struct WebPlayerEntry: Identifiable, Hashable {
    let id: String
    var name: String
    var seed: Int
    var playerUID: String?

    static func parse(_ raw: Any?) -> WebPlayerEntry? {
        guard let d = raw as? [String: Any], let id = d["id"] as? String else { return nil }
        return WebPlayerEntry(id: id, name: d["name"] as? String ?? "?", seed: intOrNil(d["seed"]) ?? 0, playerUID: d["playerUID"] as? String)
    }
}

struct WebBracket: Hashable {
    var matches: [WebMatch]
    var rounds: Int
    var fmt: String   // "SE" | "DE" | "RR" | drop flights "AB" | "ABC" | "ABCD"

    static func parse(_ raw: Any?) -> WebBracket? {
        guard let d = raw as? [String: Any] else { return nil }
        let matches = (d["matches"] as? [Any] ?? []).compactMap { WebMatch.parse($0) }
        return WebBracket(matches: matches, rounds: intOrNil(d["rounds"]) ?? 1, fmt: d["fmt"] as? String ?? "SE")
    }

    var firestoreValue: [String: Any] {
        ["matches": matches.map { $0.firestoreValue }, "rounds": rounds, "fmt": fmt]
    }
}

struct WebEventData: Hashable {
    var players: [WebPlayerEntry]
    var bracket: WebBracket?
    var status: String        // "setup" | "active" | "complete"
    var champion: String?     // player entry id

    // Raw fields we don't model (waitlist etc.) preserved for write-back
    var rawWaitlist: [[String: String]]

    static let empty = WebEventData(players: [], bracket: nil, status: "setup", champion: nil, rawWaitlist: [])

    static func parse(_ raw: Any?) -> WebEventData {
        guard let d = raw as? [String: Any] else { return .empty }
        let players = (d["players"] as? [Any] ?? []).compactMap { WebPlayerEntry.parse($0) }
        var waitlist: [[String: String]] = []
        for w in (d["waitlist"] as? [Any] ?? []) {
            if let wd = w as? [String: Any] {
                var entry: [String: String] = [:]
                for (k, v) in wd { entry[k] = "\(v)" }
                waitlist.append(entry)
            }
        }
        return WebEventData(
            players: players,
            bracket: WebBracket.parse(d["bracket"]),
            status: d["status"] as? String ?? "setup",
            champion: d["champion"] as? String,
            rawWaitlist: waitlist
        )
    }

    var firestoreValue: [String: Any] {
        [
            "players": players.map { p -> [String: Any] in
                var v: [String: Any] = ["id": p.id, "name": p.name, "seed": p.seed]
                if let uid = p.playerUID { v["playerUID"] = uid }
                return v
            },
            "bracket": bracket?.firestoreValue as Any? ?? NSNull(),
            "status": status,
            "champion": champion as Any? ?? NSNull(),
            "waitlist": rawWaitlist,
        ]
    }

    func playerName(_ entryId: String?) -> String? {
        guard let entryId = entryId else { return nil }
        return players.first(where: { $0.id == entryId })?.name
    }
}

struct WebTournament: Identifiable, Hashable {
    let id: String
    var name: String
    var date: String          // "yyyy-MM-dd"
    var startTime: String
    var location: String
    var sport: String
    var format: String        // "SE" | "DE" | "RR"
    var status: String        // "setup" | "active" | "complete" (legacy: "completed")
    var numCourts: Int
    var events: [String]      // event keys; empty = legacy single-event at root
    var eventData: [String: WebEventData]
    var createdBy: String?

    /// Legacy docs keep players/bracket at the root instead of eventData.
    var legacyRoot: WebEventData?

    static func parse(id: String, data: [String: Any]) -> WebTournament {
        let events = data["events"] as? [String] ?? []
        var eventData: [String: WebEventData] = [:]
        if let edRaw = data["eventData"] as? [String: Any] {
            for (key, value) in edRaw { eventData[key] = WebEventData.parse(value) }
        }
        var legacy: WebEventData? = nil
        if events.isEmpty {
            legacy = WebEventData.parse(data)
        }
        return WebTournament(
            id: id,
            name: data["name"] as? String ?? "",
            date: data["date"] as? String ?? "",
            startTime: data["startTime"] as? String ?? "",
            location: data["location"] as? String ?? "",
            sport: data["sport"] as? String ?? "",
            format: data["format"] as? String ?? "SE",
            status: data["status"] as? String ?? "setup",
            numCourts: intOrNil(data["numCourts"]) ?? 1,
            events: events,
            eventData: eventData,
            createdBy: data["createdBy"] as? String,
            legacyRoot: legacy
        )
    }

    func eventData(for event: String?) -> WebEventData {
        if let event = event, !events.isEmpty {
            return eventData[event] ?? .empty
        }
        return legacyRoot ?? .empty
    }

    var isComplete: Bool { status == "complete" || status == "completed" }

    var parsedDate: Date? {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone.current
        return df.date(from: date)
    }

    static let managerBaseURL = "https://athletesbridge.com/tournament/"

    var webURL: URL? { URL(string: "\(Self.managerBaseURL)?id=\(id)") }
    var registerURL: URL? { URL(string: "\(Self.managerBaseURL)?id=\(id)&register=1") }
}

// MARK: - Score / bracket logic (port of the web manager's JS)

enum WebBracketLogic {

    static func setsWon(_ sets: [WebSetScore]) -> (w1: Int, w2: Int) {
        var w1 = 0, w2 = 0
        for s in sets {
            guard let a = s.s1, let b = s.s2, a != b else { continue }
            if a > b { w1 += 1 } else { w2 += 1 }
        }
        return (w1, w2)
    }

    static func matchWinner(sets: [WebSetScore], p1: String?, p2: String?) -> String? {
        let (w1, w2) = setsWon(sets)
        if w1 >= 2 { return p1 }
        if w2 >= 2 { return p2 }
        return nil
    }

    static func setsDisplay(_ m: WebMatch) -> String {
        m.sets.compactMap { s -> String? in
            guard let a = s.s1, let b = s.s2 else { return nil }
            return "\(a)–\(b)"
        }.joined(separator: ", ")
    }

    static func roundLabel(match: WebMatch, bracket: WebBracket) -> String {
        if isFlights(bracket.fmt) {
            let r = bracket.matches.filter { $0.bracket == match.bracket }.map { $0.round }.max() ?? match.round
            let name = match.round == r ? "Final" : match.round == r - 1 ? "Semifinals" : match.round == r - 2 ? "Quarterfinals" : "Round \(match.round)"
            return "\(match.bracket == "W" ? "A" : match.bracket) flight · \(name)"
        }
        switch bracket.fmt {
        case "SE":
            if match.round == bracket.rounds { return "Final" }
            if match.round == bracket.rounds - 1 { return "Semifinal" }
            return "Round \(match.round)"
        case "DE":
            if match.bracket == "GF" { return "Grand Final" }
            return match.bracket == "W" ? "Winners R\(match.round)" : "Losers R\(match.round)"
        default:
            return "Round \(match.round)"
        }
    }

    /// Propagate a result: winner into next match's slot, loser into loseNext.
    private static func doProp(_ ms: inout [WebMatch], _ i: Int, winner: String, loser: String?) {
        let m = ms[i]
        if let next = m.next, let slot = m.slot, let ni = ms.firstIndex(where: { $0.id == next }) {
            if slot == "p1" { ms[ni].p1 = winner } else { ms[ni].p2 = winner }
        }
        if let loseNext = m.loseNext, let loseSlot = m.loseSlot, let loser = loser,
           let li = ms.firstIndex(where: { $0.id == loseNext }) {
            if loseSlot == "p1" { ms[li].p1 = loser } else { ms[li].p2 = loser }
        }
    }

    /// Recursively unwind a previous result before overwriting it.
    private static func undoProp(_ ms: inout [WebMatch], _ i: Int) {
        let m = ms[i]
        guard let win = m.win else { return }
        if let next = m.next, let slot = m.slot, let ni = ms.firstIndex(where: { $0.id == next }) {
            let occupant = slot == "p1" ? ms[ni].p1 : ms[ni].p2
            if occupant == win {
                if ms[ni].win != nil { undoProp(&ms, ni) }
                if slot == "p1" { ms[ni].p1 = nil } else { ms[ni].p2 = nil }
                ms[ni].sets = [.empty, .empty, .empty]
                ms[ni].win = nil
            }
        }
        if let loseNext = m.loseNext, let loseSlot = m.loseSlot,
           let li = ms.firstIndex(where: { $0.id == loseNext }) {
            let loser = win == m.p1 ? m.p2 : m.p1
            let occupant = loseSlot == "p1" ? ms[li].p1 : ms[li].p2
            if occupant == loser, loser != nil {
                if ms[li].win != nil { undoProp(&ms, li) }
                if loseSlot == "p1" { ms[li].p1 = nil } else { ms[li].p2 = nil }
                ms[li].sets = [.empty, .empty, .empty]
                ms[li].win = nil
            }
        }
    }

    /// Give the freed court to the next ready, unscheduled match.
    private static func scheduleNextMatch(_ ms: inout [WebMatch], freedCourt: Int) {
        guard let i = ms.firstIndex(where: { $0.p1 != nil && $0.p2 != nil && !$0.bye && $0.win == nil && $0.court == nil }) else { return }
        ms[i].court = freedCourt
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        ms[i].scheduledTime = df.string(from: Date())
    }

    struct ScoreOutcome {
        let winnerEntryId: String
        let loserEntryId: String?
        let oldWin: String?
        let oldSets: [WebSetScore]
        let p1: String?
        let p2: String?
    }

    /// Mirror of the web's saveScore mutation. Returns nil if the sets don't
    /// determine a 2-set winner.
    static func applyScore(eventData: inout WebEventData, matchId: String, sets: [WebSetScore],
                           courts: CourtContext = .none) throws -> ScoreOutcome? {
        guard var bracket = eventData.bracket,
              let mi = bracket.matches.firstIndex(where: { $0.id == matchId }) else { return nil }
        let m = bracket.matches[mi]
        guard let winner = matchWinner(sets: sets, p1: m.p1, p2: m.p2) else { return nil }

        let oldWin = m.win
        let oldSets = m.sets
        var ms = bracket.matches
        let loser = winner == m.p1 ? m.p2 : m.p1
        if oldWin == winner {
            // Correcting the score of a result that stands: later rounds keep their results
            ms[mi].sets = sets
        } else {
            if oldWin != nil { undoProp(&ms, mi) }
            ms[mi].sets = sets
            ms[mi].win = winner
            doProp(&ms, mi, winner: winner, loser: loser)
            if let freedCourt = ms[mi].court {
                scheduleNextMatch(&ms, freedCourt: freedCourt)
            }
        }
        bracket.matches = ms
        var updated = eventData
        updated.bracket = bracket
        if isFlights(bracket.fmt), try syncFlights(&updated) {
            fillIdleCourts(&updated.bracket!.matches, courts: courts)
        }
        // A changed result can reopen a finished event; checkDone re-crowns the champion if it's still complete
        if updated.status == "complete" {
            updated.status = "active"
            updated.champion = nil
        }
        checkDone(&updated)
        eventData = updated
        return ScoreOutcome(winnerEntryId: winner, loserEntryId: loser, oldWin: oldWin, oldSets: oldSets, p1: m.p1, p2: m.p2)
    }

    struct ClearOutcome {
        let oldWin: String
        let oldSets: [WebSetScore]
        let p1: String?
        let p2: String?
    }

    /// Mirror of the web's clearScore mutation.
    static func clearScore(eventData: inout WebEventData, matchId: String) throws -> ClearOutcome? {
        guard var bracket = eventData.bracket,
              let mi = bracket.matches.firstIndex(where: { $0.id == matchId }) else { return nil }
        let m = bracket.matches[mi]
        let outcome = m.win.map { ClearOutcome(oldWin: $0, oldSets: m.sets, p1: m.p1, p2: m.p2) }
        var ms = bracket.matches
        undoProp(&ms, mi)
        ms[mi].sets = [.empty, .empty, .empty]
        ms[mi].win = nil
        for i in ms.indices where ms[i].id != matchId {
            if ms[i].court != nil && (ms[i].p1 == nil || ms[i].p2 == nil) {
                ms[i].court = nil
                ms[i].scheduledTime = nil
            }
        }
        bracket.matches = ms
        var updated = eventData
        updated.bracket = bracket
        if isFlights(bracket.fmt) { _ = try syncFlights(&updated) }
        updated.status = "active"
        updated.champion = nil
        eventData = updated
        return outcome
    }

    /// If every real match has a result, mark the event complete and crown a champion.
    static func checkDone(_ eventData: inout WebEventData) {
        guard let bracket = eventData.bracket else { return }
        if isFlights(bracket.fmt) { flightsCheckDone(&eventData); return }
        let real = bracket.matches.filter { !$0.bye && $0.p1 != nil && $0.p2 != nil }
        guard !real.isEmpty, real.allSatisfy({ $0.win != nil }) else { return }
        eventData.status = "complete"
        if bracket.fmt == "RR" {
            let stats = rrStats(players: eventData.players, matches: bracket.matches)
            eventData.champion = eventData.players.sorted {
                (stats[$0.id]?.pts ?? 0) > (stats[$1.id]?.pts ?? 0)
            }.first?.id
        } else {
            let last = (bracket.matches.filter { $0.bracket == "GF" }
                        + bracket.matches.filter { $0.bracket != "GF" && $0.bracket != "L" })
                .sorted { a, b in
                    let ra = a.bracket == "GF" ? 1_000_000 : a.round
                    let rb = b.bracket == "GF" ? 1_000_000 : b.round
                    return ra > rb
                }.first
            eventData.champion = last?.win
        }
    }

    /// Recompute the tournament-level status the way the web's saveED does.
    static func overallStatus(events: [String], eventData: [String: WebEventData]) -> String {
        let statuses = events.map { eventData[$0]?.status ?? "setup" }
        if !statuses.isEmpty && statuses.allSatisfy({ $0 == "complete" }) { return "complete" }
        if statuses.contains(where: { $0 == "active" || $0 == "complete" }) { return "active" }
        return "setup"
    }

    struct RRStat {
        var w = 0, l = 0, pts = 0, sw = 0, sl = 0
    }

    static func rrStats(players: [WebPlayerEntry], matches: [WebMatch]) -> [String: RRStat] {
        var stats: [String: RRStat] = [:]
        for p in players { stats[p.id] = RRStat() }
        for m in matches {
            guard let win = m.win else { continue }
            let lid = m.p1 == win ? m.p2 : m.p1
            if stats[win] != nil { stats[win]!.w += 1; stats[win]!.pts += 2 }
            if let lid = lid, stats[lid] != nil { stats[lid]!.l += 1 }
            let (w1, w2) = setsWon(m.sets)
            if let p1 = m.p1, stats[p1] != nil { stats[p1]!.sw += w1; stats[p1]!.sl += w2 }
            if let p2 = m.p2, stats[p2] != nil { stats[p2]!.sw += w2; stats[p2]!.sl += w1 }
        }
        return stats
    }

    /// Port of the web's computeRatings for webPlayers stat updates.
    static func computeRatings(stats: [String: Any]) -> [String: Double] {
        let m = doubleOr(stats["matches"], 0)
        let neutral: [String: Double] = ["overall": 5.0, "winRate": 5.0, "clutch": 5.0, "dominance": 5.0, "tournament": 5.0]
        guard m >= 3 else { return neutral }
        func r(_ v: Double) -> Double { (min(10, max(0, v)) * 10).rounded() / 10 }
        let winRate = doubleOr(stats["wins"], 0) / m * 10
        let set3Apps = doubleOr(stats["set3Apps"], 0)
        let clutch = set3Apps > 0 ? doubleOr(stats["set3Wins"], 0) / set3Apps * 10 : 5
        let totalSets = doubleOr(stats["setsWon"], 0) + doubleOr(stats["setsLost"], 0)
        let dominance = totalSets > 0 ? doubleOr(stats["setsWon"], 0) / totalSets * 10 : 5
        let t = max(1, doubleOr(stats["tournaments"], 0))
        let perfPts = doubleOr(stats["titles"], 0) * 3 + doubleOr(stats["finals"], 0) * 2 + doubleOr(stats["semis"], 0)
        let tournament = min(10, perfPts / t * 3.5)
        let overall = winRate * 0.35 + clutch * 0.20 + dominance * 0.30 + tournament * 0.15
        return ["overall": r(overall), "winRate": r(winRate), "clutch": r(clutch), "dominance": r(dominance), "tournament": r(tournament)]
    }

    private static func doubleOr(_ v: Any?, _ fallback: Double) -> Double {
        (v as? NSNumber)?.doubleValue ?? fallback
    }
}

private func intOrNil(_ v: Any?) -> Int? {
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) }
    return nil
}

// MARK: - Drop flights (A/B, A/B/C, A/B/C/D)
// Port of the "DROP FLIGHTS" block in public/tournament/index.html; keep the two in step.
// Everyone starts in A (the main draw, bracket "W"). Byes don't count as a win.
// AB: lose your first match in A → B. ABC: lose your first match in A → C; win it and lose your
// second → B. ABCD: as ABC, and lose your first match in C → D. Every flight is single elimination.
// All flight data lives in the matches, so the website and the app can both continue a draw.
extension WebBracketLogic {

    struct FlightRefusal: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// The tournament's court count and the courts busy in its other events, for placing new matches.
    struct CourtContext {
        var count: Int
        var busyElsewhere: Set<Int>
        static let none = CourtContext(count: 0, busyElsewhere: [])
    }

    private struct DropRule { let source: String; let first: String?; let second: String? }
    private static let flightRules: [String: [DropRule]] = [
        "AB": [DropRule(source: "W", first: "B", second: nil)],
        "ABC": [DropRule(source: "W", first: "C", second: "B")],
        "ABCD": [DropRule(source: "W", first: "C", second: "B"), DropRule(source: "C", first: "D", second: nil)],
    ]

    static func isFlights(_ fmt: String?) -> Bool { fmt.map { flightRules[$0] != nil } ?? false }
    static func flightKey(_ letter: String) -> String { letter == "A" ? "W" : letter }
    static func flightMatches(_ ms: [WebMatch], _ letter: String) -> [WebMatch] {
        ms.filter { $0.bracket == flightKey(letter) }
    }
    static func flightLetters(_ fmt: String) -> [String] { fmt.map { String($0) } }

    /// Everyone placed in a draw's first round, byes included.
    static func drawEntrants(_ sm: [WebMatch]) -> [String] {
        sm.filter { $0.round == 1 }.flatMap { [$0.p1, $0.p2].compactMap { $0 } }
    }

    /// Who drops out of draw `source`, and whether everyone's drop is known yet.
    private static func drops(_ ms: [WebMatch], _ rule: DropRule) -> (ids: [String: [String]], firstKnown: Bool, secondKnown: Bool) {
        let sm = ms.filter { $0.bracket == rule.source }
        let real = sm.filter { $0.p1 != nil && $0.p2 != nil && !$0.bye }
        let complete = !sm.isEmpty && real.allSatisfy { $0.win != nil }
        var ids: [String: [String]] = [:]
        var firstKnown = true, secondKnown = true
        for pid in drawEntrants(sm) {
            let played = real.filter { $0.p1 == pid || $0.p2 == pid }.sorted { $0.round < $1.round }
            var wins = 0, lostIn = 0
            for m in played {
                guard let w = m.win else { break }
                if w == pid { wins += 1 } else { lostIn = wins + 1; break }
            }
            if let x = rule.first {
                if lostIn == 1 { ids[x, default: []].append(pid) }
                else if !(lostIn > 0 || wins >= 1 || complete) { firstKnown = false }
            }
            if let x = rule.second {
                if lostIn == 2 { ids[x, default: []].append(pid) }
                else if !(lostIn > 0 || wins >= 2 || complete) { secondKnown = false }
            }
        }
        return (ids, firstKnown, secondKnown)
    }

    /// For each drop flight: the players who drop into it, or nil while that isn't known yet.
    private static func flightPlan(_ ms: [WebMatch], fmt: String) -> [String: [String]?] {
        var plan: [String: [String]?] = [:]
        for rule in flightRules[fmt] ?? [] {
            let targets = [rule.first, rule.second].compactMap { $0 }
            guard ms.contains(where: { $0.bracket == rule.source }) else {
                for x in targets { plan[x] = .some(nil) }
                continue
            }
            let d = drops(ms, rule)
            if let x = rule.first { plan[x] = .some(d.firstKnown ? (d.ids[x] ?? []) : nil) }
            if let x = rule.second { plan[x] = .some(d.secondKnown ? (d.ids[x] ?? []) : nil) }
        }
        return plan
    }

    /// Bracket position → seed index: 1 v n, 2 v n-1 …, so the top seeds get any byes.
    static func bracketOrder(_ n: Int) -> [Int] {
        if n <= 2 { return Array(0..<n) }
        let prev = bracketOrder(n / 2)
        var r = [Int](repeating: 0, count: n)
        for (i, s) in prev.enumerated() { r[i * 2] = s; r[i * 2 + 1] = n - 1 - s }
        return r
    }

    private static func emptyMatch(_ id: String, round: Int, pos: Int, bracket: String) -> WebMatch {
        WebMatch(id: id, round: round, pos: pos, p1: nil, p2: nil, sets: [.empty, .empty, .empty], win: nil, bye: false,
                 next: nil, slot: nil, loseNext: nil, loseSlot: nil, bracket: bracket, court: nil, scheduledTime: nil)
    }

    /// Single-elimination draw in seed order (port of the web's genSingle); needs at least two players.
    static func genSingle(_ players: [WebPlayerEntry], bracket: String = "W", idPrefix: String = "") -> [WebMatch] {
        var n = 1
        while n < players.count { n *= 2 }
        let rounds = n.trailingZeroBitCount
        var all: [WebMatch] = []
        var mid = 1
        for r in 1...max(rounds, 1) {
            for pos in 0..<max(n >> r, 1) {
                all.append(emptyMatch("\(idPrefix)m\(mid)", round: r, pos: pos, bracket: bracket)); mid += 1
            }
        }
        var slots = [String?](repeating: nil, count: n)
        for (pos, seedIdx) in bracketOrder(n).enumerated() where seedIdx < players.count { slots[pos] = players[seedIdx].id }
        for i in all.indices where all[i].round == 1 {
            let k = all[i].pos
            all[i].p1 = slots[k * 2]
            all[i].p2 = slots[k * 2 + 1]
            all[i].bye = all[i].p1 == nil || all[i].p2 == nil
        }
        if rounds > 1 {
            for r in 1..<rounds {
                let cur = all.indices.filter { all[$0].round == r }.sorted { all[$0].pos < all[$1].pos }
                let nxt = all.indices.filter { all[$0].round == r + 1 }.sorted { all[$0].pos < all[$1].pos }
                for (i, ci) in cur.enumerated() {
                    let ni = nxt[i / 2]
                    all[ci].next = all[ni].id
                    all[ci].slot = i % 2 == 0 ? "p1" : "p2"
                    if all[ci].bye {
                        let w = all[ci].p1 ?? all[ci].p2
                        all[ci].win = w
                        if i % 2 == 0 { all[ni].p1 = w } else { all[ni].p2 = w }
                    }
                }
                // A bye only when the empty slot's feeder match has nobody in it, not when it is still to be played
                for ni in nxt {
                    let empty = [("p1", all[ni].p1), ("p2", all[ni].p2)].filter { $0.1 == nil }.map { $0.0 }
                    guard empty.count == 1 else { continue }
                    if let f = cur.first(where: { all[$0].next == all[ni].id && all[$0].slot == empty[0] }),
                       all[f].bye, all[f].win == nil {
                        all[ni].bye = true
                        all[ni].win = all[ni].p1 ?? all[ni].p2
                    }
                }
            }
        }
        return all
    }

    /// Flight `letter`'s draw; with fewer than two players, one walkover marker records who is in it.
    private static func genFlight(_ letter: String, players: [WebPlayerEntry]) -> [WebMatch] {
        let pre = letter.lowercased()
        if players.count < 2 {
            var m = emptyMatch("\(pre)0", round: 1, pos: 0, bracket: letter)
            m.p1 = players.first?.id
            m.bye = true
            m.win = m.p1
            return [m]
        }
        return genSingle(players, bracket: letter, idPrefix: pre)
    }

    /// Brings the drop flights in line with the results: makes a flight once everyone who drops into it
    /// is known, and takes back one that hasn't started if a changed result changes who drops into it.
    /// Returns whether anything changed; throws when a flight that has started would have to change.
    @discardableResult
    static func syncFlights(_ ed: inout WebEventData) throws -> Bool {
        guard let fmt = ed.bracket?.fmt, isFlights(fmt) else { return false }
        let order = ["B", "C", "D"].filter { fmt.contains($0) }
        var changed = false
        for _ in 0..<8 {
            let ms = ed.bracket!.matches
            let plan = flightPlan(ms, fmt: fmt)
            var again = false
            for x in order {
                let want = plan[x] ?? nil
                let sm = ms.filter { $0.bracket == x }
                if !sm.isEmpty {
                    if let want = want, Set(want) == Set(drawEntrants(sm)), want.count == drawEntrants(sm).count { continue }
                    if sm.contains(where: { $0.win != nil && !$0.bye }) {
                        throw FlightRefusal(message: "That changes who drops into the \(x) flight, which has already started. Clear the \(x) flight's results first.")
                    }
                    ed.bracket!.matches = ms.filter { $0.bracket != x }
                } else if let want = want {
                    let players = ed.players.filter { want.contains($0.id) }   // in seed order
                    ed.bracket!.matches = ms + genFlight(x, players: players)
                } else { continue }
                changed = true; again = true
                break
            }
            if !again { break }
        }
        return changed
    }

    static func flightWinner(_ ms: [WebMatch], _ letter: String) -> String? {
        flightMatches(ms, letter).max { $0.round < $1.round }?.win
    }

    /// Complete once every flight exists and every match is played; the event's winner is the A flight's.
    static func flightsCheckDone(_ ed: inout WebEventData) {
        guard let b = ed.bracket else { return }
        let made = flightLetters(b.fmt).allSatisfy { l in b.matches.contains { $0.bracket == flightKey(l) } }
        let done = made && b.matches.filter { !$0.bye && $0.p1 != nil && $0.p2 != nil }.allSatisfy { $0.win != nil }
        ed.status = done ? "complete" : "active"
        ed.champion = done ? flightWinner(b.matches, "A") : nil
    }

    /// Put waiting matches on any court with nothing in play.
    static func fillIdleCourts(_ ms: inout [WebMatch], courts: CourtContext) {
        guard courts.count > 0 else { return }
        var busy = courts.busyElsewhere
        for m in ms where m.court != nil && m.win == nil && m.p1 != nil && m.p2 != nil { busy.insert(m.court!) }
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        for c in 1...courts.count where !busy.contains(c) {
            guard let i = ms.firstIndex(where: { $0.p1 != nil && $0.p2 != nil && !$0.bye && $0.win == nil && $0.court == nil }) else { break }
            ms[i].court = c
            ms[i].scheduledTime = df.string(from: Date())
            busy.insert(c)
        }
    }
}
