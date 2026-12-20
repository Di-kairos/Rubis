import Testing

@testable import Rubis_Music

/// Экран «Check It Yourself» не отстаёт от кода: каждый хост, к которому
/// приложение ходит само, обязан стоять в списке соединений.
struct CheckYourselfTests {
    @Test func everyKnownHostIsListed() {
        let listed = Set(CheckYourselfContent.connections.flatMap(\.hosts))
        for host in NetworkHosts.all {
            #expect(listed.contains(host), "\(host) is not on the Check It Yourself screen")
        }
    }

    @Test func everyConnectionSaysWhereItGoes() {
        #expect(!CheckYourselfContent.connections.isEmpty)
        for connection in CheckYourselfContent.connections {
            #expect(!connection.when.isEmpty, "\(connection.title) has no explanation")
            #expect(!connection.hostLine.isEmpty, "\(connection.title) names no host")
        }
    }

    @Test func updateFeedHostComesFromTheBundleOrFallback() {
        #expect(!NetworkHosts.updateFeed.isEmpty)
    }
}
