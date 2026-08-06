import assert from "node:assert/strict";
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js";

import { MemoryLogger, SafeLogger } from "../logger.mjs";
import { createTermuxApp } from "../server.mjs";
import { VacuumService } from "../vacuum-service.mjs";

async function createFixture() {
  const logger = new MemoryLogger();
  const service = new VacuumService({ root: process.cwd(), logger, fake: true });
  const app = createTermuxApp({ service, logger, port: 0 });
  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const port = server.address().port;
  const client = new Client({ name: "termux-integration-test", version: "1.0.0" });
  const transport = new StreamableHTTPClientTransport(new URL(`http://127.0.0.1:${port}/mcp`));
  await client.connect(transport);
  return { client, server, logger };
}

async function closeFixture(fixture) {
  await fixture.client.close();
  await new Promise((resolve, reject) => fixture.server.close((error) => (error ? reject(error) : resolve())));
}

test("official MCP client sees only five strict vacuum tools", async () => {
  const fixture = await createFixture();
  try {
    const listed = await fixture.client.listTools();
    assert.deepEqual(
      listed.tools.map((tool) => tool.name).sort(),
      ["vacuum_get_status", "vacuum_locate", "vacuum_pause_cleaning", "vacuum_return_to_dock", "vacuum_start_cleaning"],
    );
    for (const tool of listed.tools) {
      assert.equal(tool.inputSchema.type, "object");
      assert.deepEqual(tool.inputSchema.properties, {});
      assert.equal(tool.inputSchema.additionalProperties, false);
      assert.equal(tool.annotations.openWorldHint, false);
      assert.equal(tool.annotations.destructiveHint, false);
    }
  } finally {
    await closeFixture(fixture);
  }
});

test("fake adapter preserves status and state-changing tool behavior", async () => {
  const fixture = await createFixture();
  try {
    const initial = await fixture.client.callTool({ name: "vacuum_get_status", arguments: {} });
    assert.equal(initial.isError, false);
    assert.equal(initial.structuredContent.state, "charging");

    const started = await fixture.client.callTool({ name: "vacuum_start_cleaning", arguments: {} });
    assert.equal(started.structuredContent.state, "sweeping");
    assert.equal(started.structuredContent.stateChanged, true);

    const paused = await fixture.client.callTool({ name: "vacuum_pause_cleaning", arguments: {} });
    assert.equal(paused.structuredContent.state, "idle");

    const docked = await fixture.client.callTool({ name: "vacuum_return_to_dock", arguments: {} });
    assert.equal(docked.structuredContent.state, "returning");

    const located = await fixture.client.callTool({ name: "vacuum_locate", arguments: {} });
    assert.equal(located.structuredContent.success, true);
    assert.equal(located.structuredContent.state, "returning");
    assert.ok(fixture.logger.entries.some((entry) => entry.event === "vacuum_audit_completed"));
  } finally {
    await closeFixture(fixture);
  }
});

test("unknown arguments are rejected before reaching the adapter", async () => {
  const fixture = await createFixture();
  try {
    const result = await fixture.client.callTool({ name: "vacuum_get_status", arguments: { raw: "forbidden" } });
    assert.equal(result.isError, true);
    assert.equal(result.structuredContent.errorCode, "invalid_arguments");
  } finally {
    await closeFixture(fixture);
  }
});

test("only read-only status is retried after a transient Wi-Fi failure", async () => {
  const logger = new MemoryLogger();
  const service = new VacuumService({ root: process.cwd(), logger, fake: false, pythonPath: "unused" });
  let statusCalls = 0;
  service.spawnAdapter = async (command) => {
    if (command !== "status") throw new Error("unexpected command");
    statusCalls += 1;
    if (statusCalls === 1) throw Object.assign(new Error("Wi-Fi unavailable"), { code: "device_unavailable" });
    return { ok: true, status: { state: "charging", battery: 80 } };
  };
  const status = await service.getStatus();
  assert.equal(status.state, "charging");
  assert.equal(statusCalls, 2);
});

test("state-changing adapter call is never retried", async () => {
  const logger = new MemoryLogger();
  const service = new VacuumService({ root: process.cwd(), logger, fake: false, pythonPath: "unused" });
  let commandCalls = 0;
  service.spawnAdapter = async (command) => {
    if (command === "status") return { ok: true, status: { state: "idle", battery: 80, is_cleaning: false, is_docked: false, is_returning: false } };
    commandCalls += 1;
    throw Object.assign(new Error("Wi-Fi unavailable"), { code: "device_unavailable" });
  };
  await assert.rejects(service.execute("start"), (error) => error.code === "device_unavailable");
  assert.equal(commandCalls, 1);
});

test("file logger removes secret-shaped fields", () => {
  const temporaryRoot = fs.mkdtempSync(path.join(os.tmpdir(), "vacuum-termux-log-"));
  try {
    const logger = new SafeLogger(temporaryRoot);
    logger.info("test_event", { token: "must-not-appear", tool: "vacuum_get_status" });
    const contents = fs.readFileSync(path.join(temporaryRoot, "logs", "termux-mcp.log"), "utf8");
    assert.doesNotMatch(contents, /must-not-appear/);
    assert.match(contents, /vacuum_get_status/);
  } finally {
    fs.rmSync(temporaryRoot, { recursive: true, force: true });
  }
});
