import Foundation
import TestFlows

@main
struct ServerWebTestMain {
    static func main() async {
        await TestFlowCLI.run(
            ServerWebSiteTestSuite.testSuite,
            ServerWebServeTestSuite.testSuite,
            ServerWebLiveTestSuite.testSuite,
            ServerWebHostTestSuite.testSuite,
            ServerWebCacheTestSuite.testSuite,
            ServerWebPackTestSuite.testSuite
        )
    }
}
