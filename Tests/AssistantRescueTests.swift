import XCTest
@testable import Core

final class AssistantRescueTests: XCTestCase {
    func testProposalWrittenInsideReplyBecomesCard() {
        let text = #"Feito! Confere aí. [proposta enviada: {"type":"routine","title":"Ler","blocks":[{"title":"Ler","start":"13:20","duration":20,"days":[1,2,3,4,5,6,7]}],"habits":[{"name":"Ler","unit":"páginas","goal":10}]}]"#
        let r = Assistant.rescue(AssistantReply(reply: text, proposal: nil))
        XCTAssertEqual(r.reply, "Feito! Confere aí.")
        XCTAssertEqual(r.proposal?.habits?.first?.goal, 10)
        XCTAssertEqual(r.proposal?.blocks?.first?.start, 13 * 60 + 20)
    }
    func testPlainReplyUntouched() {
        let r = Assistant.rescue(AssistantReply(reply: "Bora!", proposal: nil))
        XCTAssertEqual(r.reply, "Bora!")
        XCTAssertNil(r.proposal)
    }
}
