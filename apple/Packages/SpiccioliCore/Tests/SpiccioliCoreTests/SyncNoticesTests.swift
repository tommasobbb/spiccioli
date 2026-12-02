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
            .consentExpiring(institution: "BPER"),
            .consentExpired(institution: "Intesa"),
        ])
        #expect(
            notices == [
                .consentExpired(institutions: ["Intesa"]),
                .consentExpiring(institutions: ["BPER"]),
                .banksNotAnswering(institutions: ["Revolut"]),
                .other("Sincronizzazione non riuscita."),
            ])
    }

    @Test func banksThatExpireSoonShareOneNotice() {
        let notices = SyncNotices.from([
            .consentExpiring(institution: "Fineco"), .consentExpiring(institution: "Revolut"),
        ])
        #expect(notices == [.consentExpiring(institutions: ["Fineco", "Revolut"])])
        #expect(notices.map(\.isHeadsUp) == [true])
    }

    @Test func aPermissionThatRanOutSpeaksForTheOneThatExpiresSoon() {
        let notices = SyncNotices.from([
            .consentExpiring(institution: "Fineco"), .consentExpired(institution: "Fineco"),
        ])
        #expect(notices == [.consentExpired(institutions: ["Fineco"])])
        #expect(notices.map(\.isHeadsUp) == [false])
    }

    @Test func offlineHidesAPermissionThatExpiresSoon() {
        #expect(
            SyncNotices.from([.consentExpiring(institution: "Fineco"), .offline]) == [.offline])
    }

    @Test func aRefreshStillEndsWellWhenAPermissionExpiresSoon() {
        let expiring = SyncProblem.consentExpiring(institution: "Fineco")

        #expect(RefreshOutcome.from(newMovements: 0, problems: [expiring]) == .upToDate)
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

    @Test func aRefreshSaysWhatCameOrThatNothingDid() {
        let soon = SyncProblem.bankBlocked(institution: "Revolut", reason: "da poco")

        #expect(RefreshOutcome.from(newMovements: 3, problems: [soon]) == .newMovements(3))
        #expect(RefreshOutcome.from(newMovements: 0, problems: []) == .upToDate)
        #expect(
            RefreshOutcome.from(newMovements: 0, problems: [soon])
                == .blocked([BlockedBank(institution: "Revolut", reason: "da poco")]))
    }

    @Test func aRefreshIsSilentWhenABannerSpeaks() {
        let soon = SyncProblem.bankBlocked(institution: "Revolut", reason: "da poco")

        #expect(RefreshOutcome.from(newMovements: 0, problems: [.offline]) == .silent)
        #expect(
            RefreshOutcome.from(
                newMovements: 0, problems: [soon, .bankNotAnswering(institution: "Fineco")])
                == .silent)
    }

    @Test func aRepeatedSentenceCountsOnce() {
        let notices = SyncNotices.from([.other("Uno."), .other("Uno.")])
        #expect(notices == [.other("Uno.")])
    }
}
