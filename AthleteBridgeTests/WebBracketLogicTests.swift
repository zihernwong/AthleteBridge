import XCTest
@testable import AthleteBridge

/// Score entry and bracket advancement for the web tournament manager (WebBracketLogic is a port of
/// public/tournament/index.html, so a failure here likely exists on the web too).
final class WebBracketLogicTests: XCTestCase {

    private func match(_ id: String, round: Int, _ p1: String?, _ p2: String?, next: String? = nil, slot: String? = nil,
                       loseNext: String? = nil, loseSlot: String? = nil, bracket: String = "W") -> WebMatch {
        WebMatch(id: id, round: round, pos: 0, p1: p1, p2: p2, sets: [.empty, .empty, .empty], win: nil, bye: false,
                 next: next, slot: slot, loseNext: loseNext, loseSlot: loseSlot, bracket: bracket, court: nil, scheduledTime: nil)
    }

    private func sets(_ games: (Int, Int)...) -> [WebSetScore] {
        games.map { WebSetScore(s1: $0.0, s2: $0.1) } + Array(repeating: .empty, count: max(0, 3 - games.count))
    }

    private func players(_ ids: String...) -> [WebPlayerEntry] {
        ids.enumerated().map { WebPlayerEntry(id: $0.element, name: "Player \($0.element)", seed: $0.offset + 1, playerUID: nil) }
    }

    /// Four-player single elimination: A–B and C–D semifinals feed the final.
    private func fourPlayerKnockout() -> WebEventData {
        WebEventData(players: players("A", "B", "C", "D"),
                     bracket: WebBracket(matches: [
                        match("sf1", round: 1, "A", "B", next: "f", slot: "p1"),
                        match("sf2", round: 1, "C", "D", next: "f", slot: "p2"),
                        match("f", round: 2, nil, nil)
                     ], rounds: 2, fmt: "SE"),
                     status: "active", champion: nil, rawWaitlist: [])
    }

    private func m(_ ed: WebEventData, _ id: String) -> WebMatch { ed.bracket!.matches.first { $0.id == id }! }

    private func playOutKnockout() throws -> WebEventData {
        var ed = fourPlayerKnockout()
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf1", sets: sets((21, 10), (21, 12))))
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf2", sets: sets((21, 15), (21, 18))))
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "f", sets: sets((21, 19), (19, 21), (21, 17))))
        return ed
    }

    func testBestOfThreeNeedsTwoSets() throws {
        XCTAssertEqual(WebBracketLogic.matchWinner(sets: sets((21, 10), (21, 12)), p1: "A", p2: "B"), "A")
        XCTAssertEqual(WebBracketLogic.matchWinner(sets: sets((21, 10), (10, 21), (15, 21)), p1: "A", p2: "B"), "B")
        XCTAssertNil(WebBracketLogic.matchWinner(sets: sets((21, 10), (10, 21)), p1: "A", p2: "B"))
        XCTAssertNil(WebBracketLogic.matchWinner(sets: sets((21, 21), (21, 10)), p1: "A", p2: "B"), "tied sets don't count")
        var ed = fourPlayerKnockout()
        XCTAssertNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf1", sets: sets((21, 10))), "an undecided score is rejected")
        XCTAssertNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "f", sets: sets((21, 10), (21, 10))), "the final has no players yet")
    }

    func testWinnersAdvanceAndTheFinalCrownsTheChampion() throws {
        var ed = fourPlayerKnockout()
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf1", sets: sets((21, 10), (21, 12)))
        XCTAssertEqual(m(ed, "f").p1, "A")
        XCTAssertEqual(ed.status, "active")
        ed = try playOutKnockout()
        XCTAssertEqual(m(ed, "f").p2, "C")
        XCTAssertEqual(m(ed, "f").win, "A")
        XCTAssertEqual(ed.status, "complete")
        XCTAssertEqual(ed.champion, "A")
        XCTAssertEqual(WebBracketLogic.roundLabel(match: m(ed, "f"), bracket: ed.bracket!), "Final")
        XCTAssertEqual(WebBracketLogic.roundLabel(match: m(ed, "sf1"), bracket: ed.bracket!), "Semifinal")
        XCTAssertEqual(WebBracketLogic.setsDisplay(m(ed, "f")), "21–19, 19–21, 21–17")
    }

    func testCorrectingAScoreWithTheSameWinnerKeepsLaterResults() throws {
        var ed = try playOutKnockout()
        // The organizer fixes a typo in A's semifinal — A still won.
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf1", sets: sets((21, 19), (21, 17))))
        XCTAssertEqual(m(ed, "f").win, "A", "fixing a semifinal score erased the final's result")
        XCTAssertEqual(m(ed, "f").sets, sets((21, 19), (19, 21), (21, 17)))
    }

    func testChangingAnEarlierWinnerReopensACompletedEvent() throws {
        var ed = try playOutKnockout()
        // B actually won the semifinal, so the final has to be replayed.
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: "sf1", sets: sets((19, 21), (18, 21))))
        XCTAssertEqual(m(ed, "f").p1, "B")
        XCTAssertNil(m(ed, "f").win)
        XCTAssertEqual(ed.status, "active", "the event still says complete with no final result")
        XCTAssertNil(ed.champion, "A is still listed as champion")
    }

    func testClearingAScoreUndoesItsAdvancement() throws {
        var ed = try playOutKnockout()
        let cleared = try WebBracketLogic.clearScore(eventData: &ed, matchId: "sf2")
        XCTAssertEqual(cleared?.oldWin, "C")
        XCTAssertNil(m(ed, "sf2").win)
        XCTAssertNil(m(ed, "f").p2)
        XCTAssertNil(m(ed, "f").win)
        XCTAssertEqual(ed.status, "active")
        XCTAssertNil(ed.champion)
    }

    func testDoubleEliminationSendsLosersToTheLosersBracket() throws {
        var ed = WebEventData(players: players("A", "B", "C"),
                              bracket: WebBracket(matches: [
                                match("w1", round: 1, "A", "B", next: "gf", slot: "p1", loseNext: "l1", loseSlot: "p1"),
                                match("l1", round: 1, nil, "C", next: "gf", slot: "p2", bracket: "L"),
                                match("gf", round: 2, nil, nil, bracket: "GF")
                              ], rounds: 2, fmt: "DE"),
                              status: "active", champion: nil, rawWaitlist: [])
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "w1", sets: sets((21, 10), (21, 10)))
        XCTAssertEqual(m(ed, "gf").p1, "A")
        XCTAssertEqual(m(ed, "l1").p1, "B")
        // Rescored: B won — both slots swap
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "w1", sets: sets((10, 21), (10, 21)))
        XCTAssertEqual(m(ed, "gf").p1, "B")
        XCTAssertEqual(m(ed, "l1").p1, "A")
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "l1", sets: sets((21, 15), (21, 15)))
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "gf", sets: sets((15, 21), (15, 21)))
        XCTAssertEqual(ed.champion, "A")
        XCTAssertEqual(WebBracketLogic.roundLabel(match: m(ed, "gf"), bracket: ed.bracket!), "Grand Final")
    }

    func testRoundRobinStandings() throws {
        var ed = WebEventData(players: players("A", "B", "C"),
                              bracket: WebBracket(matches: [
                                match("r1", round: 1, "A", "B", bracket: "RR"),
                                match("r2", round: 2, "A", "C", bracket: "RR"),
                                match("r3", round: 3, "B", "C", bracket: "RR")
                              ], rounds: 3, fmt: "RR"),
                              status: "active", champion: nil, rawWaitlist: [])
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "r1", sets: sets((21, 10), (21, 10)))
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "r2", sets: sets((21, 10), (10, 21), (21, 10)))
        XCTAssertEqual(ed.status, "active")
        _ = try WebBracketLogic.applyScore(eventData: &ed, matchId: "r3", sets: sets((21, 10), (21, 10)))
        let stats = WebBracketLogic.rrStats(players: ed.players, matches: ed.bracket!.matches)
        XCTAssertEqual(stats["A"]?.pts, 4)
        XCTAssertEqual(stats["A"]?.sw, 4)
        XCTAssertEqual(stats["A"]?.sl, 1)
        XCTAssertEqual(stats["C"]?.l, 2)
        XCTAssertEqual(ed.status, "complete")
        XCTAssertEqual(ed.champion, "A")
        XCTAssertEqual(WebBracketLogic.overallStatus(events: ["mens_doubles", "mixed_doubles"],
                                                     eventData: ["mens_doubles": ed, "mixed_doubles": .empty]), "active")
    }

    func testPlayerRatings() throws {
        XCTAssertEqual(WebBracketLogic.computeRatings(stats: ["matches": 2, "wins": 2])["overall"], 5.0, "neutral until 3 matches")
        let r = WebBracketLogic.computeRatings(stats: [
            "matches": 10, "wins": 7, "set3Apps": 4, "set3Wins": 3, "setsWon": 15, "setsLost": 6,
            "tournaments": 2, "titles": 1, "finals": 1, "semis": 0
        ])
        XCTAssertEqual(r["winRate"], 7.0)
        XCTAssertEqual(r["clutch"], 7.5)
        XCTAssertEqual(r["dominance"], 7.1)
        XCTAssertEqual(r["tournament"], 8.8)
        XCTAssertEqual(r["overall"], 7.4)
    }

    func testParsingTheWebDocument() throws {
        let doc: [String: Any] = [
            "name": "Fall Open", "date": "2026-11-28", "format": "SE", "status": "completed", "numCourts": "3",
            "events": ["mens_doubles"],
            "eventData": ["mens_doubles": [
                "players": [["id": "A", "name": "Alex", "seed": 1], ["id": "B", "name": "Blake", "seed": "2"]],
                "bracket": ["rounds": 1, "fmt": "SE", "matches": [["id": "f", "round": 1, "p1": "A", "p2": "B",
                                                                 "sets": [["s1": 21, "s2": 15]]]]],
                "status": "active"
            ]]
        ]
        let t = WebTournament.parse(id: "w1", data: doc)
        XCTAssertTrue(t.isComplete, "legacy 'completed' status")
        XCTAssertEqual(t.numCourts, 3)
        let ed = t.eventData(for: "mens_doubles")
        XCTAssertEqual(ed.players.map(\.seed), [1, 2])
        XCTAssertEqual(ed.playerName("B"), "Blake")
        XCTAssertEqual(ed.bracket?.matches.first?.sets.count, 3, "sets are padded to best-of-three")
        XCTAssertEqual(WebTournamentEvents.displayName("mens_doubles"), "Men's Doubles")
        XCTAssertEqual(WebTournamentEvents.displayName("open_singles"), "Open Singles")
        XCTAssertEqual(t.webURL?.absoluteString, "https://athletesbridge.com/tournament/?id=w1")
    }

    // MARK: - Seeding and drop flights (port of the web's DROP FLIGHTS block)

    private func entries(_ n: Int) -> [WebPlayerEntry] {
        (1...n).map { WebPlayerEntry(id: "p\($0)", name: "Player \($0)", seed: $0, playerUID: nil) }
    }

    private func flightEvent(_ fmt: String, players n: Int) throws -> WebEventData {
        let ps = entries(n)
        var ed = WebEventData(players: ps, bracket: WebBracket(matches: WebBracketLogic.genSingle(ps), rounds: 0, fmt: fmt),
                              status: "active", champion: nil, rawWaitlist: [])
        try WebBracketLogic.syncFlights(&ed)
        return ed
    }

    /// Plays every match in order; the better seed wins.
    private func playAll(_ ed: inout WebEventData) throws {
        for _ in 0..<60 {
            guard let m = ed.bracket!.matches.first(where: { $0.p1 != nil && $0.p2 != nil && !$0.bye && $0.win == nil }) else { return }
            let seed = { (id: String) in Int(id.dropFirst())! }
            let p1wins = seed(m.p1!) < seed(m.p2!)
            XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: m.id,
                                                         sets: p1wins ? sets((21, 10), (21, 12)) : sets((10, 21), (12, 21))))
        }
        XCTFail("draw never finished")
    }

    private func entrants(_ ed: WebEventData, _ letter: String) -> Set<String> {
        Set(WebBracketLogic.drawEntrants(WebBracketLogic.flightMatches(ed.bracket!.matches, letter)))
    }

    func testSeedingPutsOneAgainstEightAndGivesByesToTopSeeds() throws {
        let r1 = WebBracketLogic.genSingle(entries(8)).filter { $0.round == 1 }.sorted { $0.pos < $1.pos }
        XCTAssertEqual(r1.map { "\($0.p1!)-\($0.p2!)" }, ["p1-p8", "p4-p5", "p2-p7", "p3-p6"])
        let six = WebBracketLogic.genSingle(entries(6)).filter { $0.round == 1 && $0.bye }
        XCTAssertEqual(Set(six.compactMap { $0.p1 ?? $0.p2 }), ["p1", "p2"])
    }

    func testABCDFlightsFillFromFirstAndSecondMatches() throws {
        var ed = try flightEvent("ABCD", players: 8)
        XCTAssertTrue(WebBracketLogic.flightMatches(ed.bracket!.matches, "B").isEmpty, "B waits for second matches")
        try playAll(&ed)
        XCTAssertEqual(entrants(ed, "B"), ["p3", "p4"], "won their first, lost their second")
        XCTAssertEqual(entrants(ed, "C"), ["p5", "p6", "p7", "p8"], "lost their first")
        XCTAssertEqual(entrants(ed, "D"), ["p7", "p8"], "lost their first in C")
        XCTAssertEqual(ed.status, "complete")
        XCTAssertEqual(ed.champion, "p1")
        XCTAssertEqual(WebBracketLogic.flightWinner(ed.bracket!.matches, "B"), "p3")
        XCTAssertEqual(WebBracketLogic.flightWinner(ed.bracket!.matches, "D"), "p7")
    }

    func testByesDoNotCountAsAWin() throws {
        // 6 players: seeds 1 and 2 have byes, so their first real match is in round 2
        var ed = try flightEvent("ABCD", players: 6)
        try playAll(&ed)
        XCTAssertEqual(entrants(ed, "C"), ["p5", "p6"])
        XCTAssertEqual(entrants(ed, "B"), ["p2", "p3", "p4"], "p2 had a bye, won its first real match and lost its second")
        var ab = try flightEvent("AB", players: 3)
        try playAll(&ab)
        XCTAssertEqual(entrants(ab, "B"), ["p3"])
    }

    func testAChangeThatMovesAStartedFlightIsRefused() throws {
        var ed = try flightEvent("ABC", players: 8)
        try playAll(&ed)
        let before = ed
        let r1 = ed.bracket!.matches.first { $0.bracket == "W" && $0.round == 1 && $0.p1 == "p1" }!
        XCTAssertThrowsError(try WebBracketLogic.clearScore(eventData: &ed, matchId: r1.id))
        XCTAssertEqual(ed, before, "nothing changes when refused")
        // Correcting a score without changing the winner is fine
        XCTAssertNotNil(try WebBracketLogic.applyScore(eventData: &ed, matchId: r1.id, sets: sets((21, 15), (21, 15))))
        XCTAssertEqual(ed.status, "complete")
    }

    func testFlightRoundLabels() throws {
        let ed = try flightEvent("AB", players: 8)
        let b = ed.bracket!
        let final = b.matches.first { $0.bracket == "W" && $0.round == 3 }!
        XCTAssertEqual(WebBracketLogic.roundLabel(match: final, bracket: b), "A flight · Final")
    }
}
