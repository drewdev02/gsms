import Foundation
import LibGM
import Testing
@testable import GSMSData
import GSMSDomain

struct LibGMBackendTests {
    @Test func mapsDetailedGaiaPairingFailureToDescriptiveTransportError() {
        let failure = LibGMBackend.mapPairingError(
            .gaiaPairingFailed(errorType: 1, errorCode: .clientAttestationMissing)
        )

        guard case .transport(let detail) = failure else {
            Issue.record("Expected transport failure with diagnostic detail, got \(failure)")
            return
        }
        #expect(detail.contains("CLIENT_ATTESTATION_MISSING"))
        #expect(detail.contains("type 1"))
    }

    @Test func preservesExplicitCancellationAsCancelledFailure() {
        #expect(LibGMBackend.mapPairingError(.pairingCancelled) == .cancelled)
        #expect(LibGMBackend.mapPairingError(.incorrectEmoji) == .incorrectEmoji)
        #expect(LibGMBackend.mapPairingError(.pairingTimeout) == .timedOut)
    }
}
