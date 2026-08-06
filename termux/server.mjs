import crypto from "node:crypto";
import http from "node:http";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import express from "express";
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";

import { MemoryLogger, SafeLogger } from "./logger.mjs";
import { VacuumService } from "./vacuum-service.mjs";

const EMPTY_INPUT_SCHEMA = Object.freeze({
  type: "object",
  properties: {},
  additionalProperties: false,
});

const OUTPUT_SCHEMA = Object.freeze({
  type: "object",
  properties: {
    success: { type: "boolean" },
    message: { type: "string" },
    state: { type: ["string", "null"] },
    battery: { type: ["integer", "null"] },
    stateChanged: { type: "boolean" },
    skipped: { type: "boolean" },
    errorCode: { type: ["string", "null"] },
    auditId: { type: "string" },
    mode: { type: ["string", "null"] },
    chargingState: { type: ["string", "null"] },
    mainBrushLifePercent: { type: ["integer", "null"] },
    mainBrushLeftHours: { type: ["integer", "null"] },
    sideBrushLifePercent: { type: ["integer", "null"] },
    sideBrushLeftHours: { type: ["integer", "null"] },
    filterLifePercent: { type: ["integer", "null"] },
    filterLeftHours: { type: ["integer", "null"] },
    cleaningTimeMinutes: { type: ["integer", "null"] },
    cleaningArea: { type: ["integer", "null"] },
  },
  required: ["success", "message", "state", "battery", "stateChanged", "skipped", "errorCode", "auditId"],
  additionalProperties: false,
});

const TOOL_DEFINITIONS = Object.freeze([
  {
    name: "vacuum_get_status",
    description: "Получить текущий статус подтверждённого Xiaomi-пылесоса. Read the current status of the confirmed Xiaomi vacuum. No arguments are accepted.",
    inputSchema: EMPTY_INPUT_SCHEMA,
    outputSchema: OUTPUT_SCHEMA,
    annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
  },
  {
    name: "vacuum_start_cleaning",
    description: "Начать общую уборку, только если пылесос ещё не убирает. Start general cleaning only when the vacuum is not already cleaning. No arguments are accepted.",
    inputSchema: EMPTY_INPUT_SCHEMA,
    outputSchema: OUTPUT_SCHEMA,
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
  },
  {
    name: "vacuum_pause_cleaning",
    description: "Остановить текущую уборку, только если пылесос убирает; на dreame.p2140p действие Stop Sweeping переводит его в idle. Stop/pause cleaning only while the vacuum is cleaning; on dreame.p2140p Stop Sweeping enters idle. No arguments are accepted.",
    inputSchema: EMPTY_INPUT_SCHEMA,
    outputSchema: OUTPUT_SCHEMA,
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
  },
  {
    name: "vacuum_return_to_dock",
    description: "Вернуть пылесос на базу, если он ещё не на базе и не возвращается. Return the vacuum to its dock unless already docked or returning. No arguments are accepted.",
    inputSchema: EMPTY_INPUT_SCHEMA,
    outputSchema: OUTPUT_SCHEMA,
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
  },
  {
    name: "vacuum_locate",
    description: "Воспроизвести безопасный звуковой сигнал поиска на пылесосе. Play the vacuum's safe locate sound. No arguments are accepted.",
    inputSchema: EMPTY_INPUT_SCHEMA,
    outputSchema: OUTPUT_SCHEMA,
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
  },
]);

const COMMANDS = Object.freeze({
  vacuum_start_cleaning: "start",
  vacuum_pause_cleaning: "pause",
  vacuum_return_to_dock: "dock",
  vacuum_locate: "locate",
});

function responseFromStatus(status, auditId) {
  return {
    success: true,
    message: "Статус получен по локальной сети / Status read over LAN.",
    state: status.state ?? null,
    battery: status.battery ?? null,
    stateChanged: false,
    skipped: false,
    errorCode: status.error ?? null,
    auditId,
    mode: status.mode ?? null,
    chargingState: status.charging_state ?? null,
    mainBrushLifePercent: status.main_brush_life_percent ?? null,
    mainBrushLeftHours: status.main_brush_left_hours ?? null,
    sideBrushLifePercent: status.side_brush_life_percent ?? null,
    sideBrushLeftHours: status.side_brush_left_hours ?? null,
    filterLifePercent: status.filter_life_percent ?? null,
    filterLeftHours: status.filter_left_hours ?? null,
    cleaningTimeMinutes: status.cleaning_time_minutes ?? null,
    cleaningArea: status.cleaning_area ?? null,
  };
}

function responseFromOperation(operation, auditId) {
  const status = operation.after ?? operation.before ?? {};
  return {
    ...responseFromStatus(status, auditId),
    success: operation.success,
    message: operation.message,
    stateChanged: operation.stateChanged,
    skipped: operation.skipped,
    errorCode: null,
  };
}

function toolResult(payload, isError = false) {
  return {
    content: [{ type: "text", text: JSON.stringify(payload) }],
    structuredContent: payload,
    isError,
  };
}

function createProtocolServer(service, logger) {
  const server = new Server(
    { name: "xiaomi-vacuum-mcp-termux", version: "1.0.0" },
    { capabilities: { tools: {} } },
  );

  server.setRequestHandler(ListToolsRequestSchema, async () => ({ tools: TOOL_DEFINITIONS }));
  server.setRequestHandler(CallToolRequestSchema, async (request, extra) => {
    const tool = request.params.name;
    const auditId = crypto.randomUUID().replaceAll("-", "");
    const args = request.params.arguments ?? {};
    if (typeof args !== "object" || args === null || Array.isArray(args) || Object.keys(args).length !== 0) {
      logger.warn("vacuum_audit_rejected", { auditId, tool, errorCode: "invalid_arguments" });
      return toolResult({
        success: false,
        message: "Инструмент не принимает аргументы / This tool accepts no arguments.",
        state: null,
        battery: null,
        stateChanged: false,
        skipped: false,
        errorCode: "invalid_arguments",
        auditId,
      }, true);
    }
    if (!TOOL_DEFINITIONS.some((definition) => definition.name === tool)) {
      logger.warn("vacuum_audit_rejected", { auditId, tool, errorCode: "unknown_tool" });
      return toolResult({
        success: false,
        message: "Неизвестный инструмент / Unknown tool.",
        state: null,
        battery: null,
        stateChanged: false,
        skipped: false,
        errorCode: "unknown_tool",
        auditId,
      }, true);
    }

    logger.info("vacuum_audit_started", { auditId, tool });
    try {
      const payload = tool === "vacuum_get_status"
        ? responseFromStatus(await service.getStatus(extra?.signal), auditId)
        : responseFromOperation(await service.execute(COMMANDS[tool], extra?.signal), auditId);
      logger.info("vacuum_audit_completed", { auditId, tool, success: payload.success, stateChanged: payload.stateChanged });
      return toolResult(payload);
    } catch (error) {
      const errorCode = error?.code ?? "device_unavailable";
      logger.warn("vacuum_audit_failed", { auditId, tool, errorCode });
      return toolResult({
        success: false,
        message: errorCode === "request_cancelled"
          ? "Запрос отменён / Request cancelled."
          : "Пылесос временно недоступен; проверьте Wi-Fi и повторите запрос / Vacuum is temporarily unavailable; check Wi-Fi and retry.",
        state: null,
        battery: null,
        stateChanged: false,
        skipped: false,
        errorCode,
        auditId,
      });
    }
  });
  return server;
}

function isLoopbackOrigin(origin) {
  if (!origin) return true;
  try {
    const parsed = new URL(origin);
    return (parsed.protocol === "http:" || parsed.protocol === "https:")
      && (parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost" || parsed.hostname === "[::1]");
  } catch {
    return false;
  }
}

export function createTermuxApp({ service, logger = new MemoryLogger(), port = 5050 }) {
  const app = express();
  app.disable("x-powered-by");
  app.use((request, response, next) => {
    const host = request.headers.host ?? "";
    const expectedPort = port === 0 ? "\\d+" : String(port);
    const allowedHost = new RegExp(`^(?:127\\.0\\.0\\.1|localhost|\\[::1\\]):${expectedPort}$`, "i").test(host);
    if (!allowedHost) return response.status(400).json({ error: "invalid_host" });
    if (!isLoopbackOrigin(request.headers.origin)) return response.status(403).json({ error: "origin_not_allowed" });
    if (request.headers.origin) {
      response.setHeader("Access-Control-Allow-Origin", request.headers.origin);
      response.setHeader("Vary", "Origin");
      response.setHeader("Access-Control-Allow-Headers", "Content-Type, MCP-Protocol-Version, MCP-Session-Id");
      response.setHeader("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS");
    }
    if (request.method === "OPTIONS") return response.sendStatus(204);
    return next();
  });
  app.use(express.json({ limit: "64kb" }));
  app.get("/healthz", (_request, response) => response.json({ status: "ok", model: "dreame.vacuum.p2140p", transport: "streamable-http" }));
  app.get(["/.well-known/oauth-protected-resource", "/.well-known/oauth-protected-resource/mcp"], (_request, response) => {
    response.status(404).json({ error: "oauth_metadata_not_configured" });
  });
  app.all("/mcp", async (request, response) => {
    const protocolServer = createProtocolServer(service, logger);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
    response.on("close", () => {
      void transport.close();
      void protocolServer.close();
    });
    try {
      await protocolServer.connect(transport);
      await transport.handleRequest(request, response, request.body);
    } catch {
      logger.warn("mcp_transport_failed", { method: request.method });
      if (!response.headersSent) response.status(500).json({ error: "mcp_transport_error" });
    }
  });
  return app;
}

export async function startTermuxServer({ root, fake = false, logger } = {}) {
  const resolvedRoot = root ?? path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
  const resolvedLogger = logger ?? new SafeLogger(resolvedRoot);
  const port = Number.parseInt(process.env.XIAOMI_MCP_PORT ?? "5050", 10);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error("XIAOMI_MCP_PORT must be between 1024 and 65535");
  const service = new VacuumService({
    root: resolvedRoot,
    logger: resolvedLogger,
    pythonPath: process.env.XIAOMI_VACUUM_PYTHON,
    fake,
  });
  const config = await service.validate();
  const app = createTermuxApp({ service, logger: resolvedLogger, port });
  const httpServer = http.createServer(app);
  await new Promise((resolve, reject) => {
    httpServer.once("error", reject);
    httpServer.listen(port, "127.0.0.1", resolve);
  });
  resolvedLogger.info("server_started", { address: `http://127.0.0.1:${port}/mcp`, model: config.model });
  return { httpServer, port, service, logger: resolvedLogger };
}

async function main() {
  const running = await startTermuxServer();
  let stopping = false;
  const stop = (signal) => {
    if (stopping) return;
    stopping = true;
    running.logger.info("server_stopping", { signal });
    running.service.shutdown();
    running.httpServer.close(() => process.exit(0));
    setTimeout(() => process.exit(1), 5_000).unref();
  };
  process.on("SIGINT", () => stop("SIGINT"));
  process.on("SIGTERM", () => stop("SIGTERM"));
  process.on("SIGHUP", () => stop("SIGHUP"));
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch((error) => {
    const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
    new SafeLogger(root).warn("server_start_failed", { errorType: error?.constructor?.name ?? "Error" });
    process.stderr.write(`Server failed to start: ${error.message}\n`);
    process.exitCode = 1;
  });
}

export { TOOL_DEFINITIONS };
