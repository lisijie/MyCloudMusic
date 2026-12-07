import XCTest
@testable import SynoMusicCore

final class QuickConnectResolverTests: XCTestCase {
    private let serverInfo = """
    [
      {
        "command": "get_server_info",
        "env": {"control_host": "usc.quickconnect.to", "relay_region": "us"},
        "errno": 0,
        "server": {
          "ddns": "NULL",
          "fqdn": "nas.example.com",
          "external": {"ip": "203.0.113.8", "ipv6": "::"},
          "interface": [
            {
              "ip": "192.168.1.20",
              "ipv6": [
                {"address": "fe80::1", "scope": "link"},
                {"address": "2001:db8::20", "scope": "global"}
              ]
            }
          ],
          "serverID": "030344165"
        },
        "service": {"port": 5001, "ext_port": 50551, "relay_ip": "relay.example", "relay_port": 8443},
        "version": 1
      },
      {
        "command": "get_server_info",
        "env": {"control_host": "usc.quickconnect.to", "relay_region": "us"},
        "errno": 0,
        "server": {
          "ddns": "NULL",
          "fqdn": "nas.example.com",
          "external": {"ip": "203.0.113.8", "ipv6": "::"},
          "interface": [
            {
              "ip": "192.168.1.20",
              "ipv6": [{"address": "2001:db8::20", "scope": "global"}]
            }
          ],
          "serverID": "030344165"
        },
        "service": {"port": 5000, "ext_port": 50550},
        "version": 1
      }
    ]
    """

    func testNormalizesCommonQuickConnectInputs() throws {
        XCTAssertEqual(try QuickConnectResolver.normalizedID(" my-nas "), "my-nas")
        XCTAssertEqual(
            try QuickConnectResolver.normalizedID("https://my-nas.quickconnect.to/"),
            "my-nas"
        )
        XCTAssertEqual(
            try QuickConnectResolver.normalizedID("my-nas.quickconnect.cn/"),
            "my-nas"
        )
        XCTAssertThrowsError(try QuickConnectResolver.normalizedID("https://192.168.1.20:5001"))
        XCTAssertThrowsError(try QuickConnectResolver.normalizedID("bad id!"))
    }

    func testPrefersChinaRegistryButKeepsGlobalFallback() {
        XCTAssertEqual(
            QuickConnectResolver.lookupEndpoints(prefersChina: true).map(\.absoluteString),
            [
                "https://global.quickconnect.cn/Serv.php",
                "https://global.quickconnect.to/Serv.php"
            ]
        )
        XCTAssertEqual(
            QuickConnectResolver.lookupEndpoints(prefersChina: false).map(\.absoluteString),
            [
                "https://global.quickconnect.to/Serv.php",
                "https://global.quickconnect.cn/Serv.php"
            ]
        )
    }

    func testDecodesServerInfoAndBuildsPrioritizedDirectCandidates() throws {
        let entries = try QuickConnectResolver.decodeEntries(from: Data(serverInfo.utf8))
        let candidates = QuickConnectResolver.candidates(from: entries)
        let urls = candidates.map(\.url.absoluteString)

        XCTAssertEqual(candidates.first?.url.absoluteString, "https://192.168.1.20:5001")
        XCTAssertTrue(urls.contains("http://192.168.1.20:5000"))
        XCTAssertTrue(urls.contains("https://nas.example.com:5001"))
        XCTAssertTrue(urls.contains("https://203.0.113.8:50551"))
        XCTAssertTrue(urls.contains("https://[2001:db8::20]:5001"))
        XCTAssertFalse(urls.contains { $0.contains("fe80::1") })
        XCTAssertEqual(Set(urls).count, urls.count, "Candidates should be de-duplicated")
    }

    func testBuildsRelayCandidatesFromTunnelResponse() throws {
        let json = """
        {
          "command": "request_tunnel",
          "errno": 0,
          "id": "dsm_portal_https",
          "service": {"relay_ip": "relay.example", "relay_port": 8443}
        }
        """
        let entries = try QuickConnectResolver.decodeEntries(from: Data(json.utf8))
        let candidates = QuickConnectResolver.relayCandidates(from: entries)
        XCTAssertEqual(candidates.first?.url.absoluteString, "https://relay.example:8443")
    }

    func testValidatesPingPongHash() {
        let valid = Data(#"{"success":true,"ezid":"36e618cde8a29a8a8ef945ae21402312"}"#.utf8)
        let wrong = Data(#"{"success":true,"ezid":"00000000000000000000000000000000"}"#.utf8)
        XCTAssertTrue(QuickConnectResolver.isExpectedPingResponse(valid, serverID: "030344165"))
        XCTAssertFalse(QuickConnectResolver.isExpectedPingResponse(wrong, serverID: "030344165"))
    }

    func testOldSavedConfigurationWithoutQuickConnectFieldStillDecodes() throws {
        let data = Data("""
        {
          "host": "192.168.1.20",
          "port": 5000,
          "useHTTPS": false,
          "account": "jesse",
          "allowSelfSignedCertificates": false,
          "library": "shared"
        }
        """.utf8)
        let configuration = try JSONDecoder().decode(ServerConfiguration.self, from: data)
        XCTAssertFalse(configuration.usesQuickConnect)
        XCTAssertEqual(configuration.host, "192.168.1.20")
    }
}
