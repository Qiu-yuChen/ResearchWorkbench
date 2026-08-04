import XCTest
@testable import ResearchWorkbench

final class ServerMetricsParserTests: XCTestCase {
    func testParsesGPUAndSystemMetrics() throws {
        let output = #"""
KAI_GPU_TOOL|nvidia-smi
KAI_GPU|0, NVIDIA H100 80GB HBM3, 76, 40960, 81920, 58, 312.5
KAI_GPU|1, NVIDIA H100 80GB HBM3, 4, 1024, 81920, 42, N/A
KAI_GPU_USER|0|alice|16384
KAI_GPU_USER|0|alice|8192
KAI_GPU_USER|0|bob|4096
KAI_CPU|37.5|64
KAI_MEMORY|68719476736|137438953472
KAI_DISK|536870912000|1073741824000
KAI_LOAD|2.10|1.80|1.55
"""#

        let metrics = try XCTUnwrap(ServerMetricsParser.parse(output))
        XCTAssertEqual(metrics.cpuUsagePercent, 37.5)
        XCTAssertEqual(metrics.cpuLogicalCores, 64)
        XCTAssertEqual(try XCTUnwrap(metrics.cpuUsedCores), 24, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(metrics.memoryUsagePercent), 50, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(metrics.diskUsagePercent), 50, accuracy: 0.001)
        XCTAssertEqual(metrics.loadAverage, [2.10, 1.80, 1.55])
        XCTAssertEqual(metrics.gpus.count, 2)
        XCTAssertEqual(metrics.gpus[0].name, "NVIDIA H100 80GB HBM3")
        XCTAssertEqual(metrics.gpus[0].utilizationPercent, 76)
        XCTAssertEqual(try XCTUnwrap(metrics.gpus[0].memoryUsagePercent), 50, accuracy: 0.001)
        XCTAssertEqual(metrics.gpus[0].powerWatts, 312.5)
        XCTAssertNil(metrics.gpus[1].powerWatts)
        XCTAssertEqual(metrics.gpuProcessCount, 3)
        XCTAssertEqual(metrics.gpuTool, "nvidia-smi")
        XCTAssertEqual(metrics.gpus[0].users.count, 2)
        XCTAssertEqual(metrics.gpus[0].users[0].username, "alice")
        XCTAssertEqual(metrics.gpus[0].users[0].processCount, 2)
        XCTAssertEqual(metrics.gpus[0].users[0].memoryUsedMB, 24_576)
    }

    func testGPUStatJSONProvidesProcessCount() throws {
        let output = #"""
KAI_GPUSTAT|{"gpus":[{"index":0,"name":"NVIDIA RTX PRO 6000","temperature.gpu":51,"utilization.gpu":63,"power.draw":241.2,"memory.used":12288,"memory.total":98304,"processes":[{"pid":123,"username":"researcher","gpu_memory_usage":4096},{"pid":456,"username":"researcher","gpu_memory_usage":2048}]}]}
KAI_CPU|5.0
"""#

        let metrics = try XCTUnwrap(ServerMetricsParser.parse(output))
        XCTAssertEqual(metrics.gpus.first?.name, "NVIDIA RTX PRO 6000")
        XCTAssertEqual(metrics.gpus.first?.memoryTotalMB, 98_304)
        XCTAssertEqual(metrics.gpuProcessCount, 2)
        XCTAssertEqual(metrics.gpuTool, "gpustat + nvidia-smi")
        XCTAssertEqual(metrics.gpus.first?.users.first?.username, "researcher")
        XCTAssertEqual(metrics.gpus.first?.users.first?.processCount, 2)
        XCTAssertEqual(metrics.gpus.first?.users.first?.memoryUsedMB, 6_144)
    }

    func testLegacyServerJSONWithoutSSHTargetStillDecodes() throws {
        let json = #"""
        {
          "id": "B1900776-201F-4FA3-ABFD-BAD4900D97E0",
          "name": "H100",
          "host": "10.94.0.1",
          "port": 22,
          "kind": "SSH",
          "path": "/",
          "note": "SSH user: kai.wang"
        }
        """#

        let endpoint = try JSONDecoder().decode(ServerEndpoint.self, from: Data(json.utf8))
        XCTAssertNil(endpoint.sshTarget)
        XCTAssertEqual(endpoint.effectiveSSHTarget, "H100")
    }

    func testSSHMonitorWhenIntegrationTargetIsConfigured() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let target = environment["WORKBENCH_TEST_SSH_TARGET"],
              let host = environment["WORKBENCH_TEST_SSH_HOST"] else { return }

        let endpoint = ServerEndpoint(name: target, host: host, port: 22, kind: .ssh, sshTarget: target)
        let health = await ServerMonitor.check(endpoint)
        XCTAssertEqual(health.state, .online)
        let metrics = try XCTUnwrap(health.metrics, health.detail)
        XCTAssertNotNil(metrics.cpuUsagePercent)
        XCTAssertNotNil(metrics.cpuLogicalCores)
        XCTAssertNotNil(metrics.memoryUsagePercent)
        XCTAssertNotNil(metrics.diskUsagePercent)
        XCTAssertFalse(metrics.gpus.isEmpty)
        if environment["WORKBENCH_TEST_EXPECT_GPU_USERS"] == "1" {
            XCTAssertTrue(metrics.gpus.contains { !$0.users.isEmpty })
        }
    }
}
