import Testing

@testable import SpiccioliCore

@Suite("What to tell after a sync")
struct SyncNoticesTests {
    @Test func nothingWrongSaysNothing() {
        #expect(SyncNotices.from([]).isEmpty)
    }

    @Test func offlineHidesTheBanksTroubles() {
        let notices = SyncNotices.from([
            .bankNotAnswering(institution: "Fineco"), .offline, .other("Errore del server 500."),
        ])
        #expect(notices == [.offline])
    }

    @Test func banksWithTheSameTroubleShareOneNotice() {
        let notices = SyncNotices.from([
            .bankNotAnswering(institution: "Fineco"),
            .bankNotAnswering(institution: "Revolut"),
            .bankNotAnswering(institution: "Fineco"),
        ])
        #expect(notices == [.banksNotAnswering(institutions: ["Fineco", "Revolut"])])
    }

    @Test func whatTheUserMustDoComesBeforeWhatFixesItself() {
        let notices = SyncNotices.from([
            .other("Sincronizzazione non riuscita."),
            .bankBlocked(institution: "Fineco", reason: "limite"),
            .bankNotAnswering(institution: "Revolut"),
            .consentExpired(institution: "Intesa"),
        ])
        #expect(
            notices == [
                .consentExpired(institutions: ["Intesa"]),
                .banksNotAnswering(institutions: ["Revolut"]),
                .other("Sincronizzazione non riuscita."),
            ])
    }

    @Test func aBankThatRefusedForNowIsNotABanner() {
        let problems: [SyncProblem] = [
            .bankBlocked(institution: "Fineco", reason: "limite"),
            .bankBlocked(institution: "Fineco", reason: "limite"),
            .bankBlocked(institution: "Revolut", reason: "da poco"),
        ]
        #expect(SyncNotices.from(problems).isEmpty)
        #expect(
            SyncNotices.blockedBanks(in: problems) == [
                BlockedBank(institution: "Fineco", reason: "limite"),
                BlockedBank(institution: "Revolut", reason: "da poco"),
            ])
        #expect(SyncNotices.blockedBanks(in: problems + [.offline]).isEmpty)
    }

    @Test func aRepeatedSentenceCountsOnce() {
        let notices = SyncNotices.from([.other("Uno."), .other("Uno.")])
        #expect(notices == [.other("Uno.")])
    }
}
