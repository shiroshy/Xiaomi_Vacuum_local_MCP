import path from "node:path";
import { fileURLToPath } from "node:url";

import { MemoryLogger } from "./logger.mjs";
import { VacuumService } from "./vacuum-service.mjs";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
const command = args.find((argument) => !argument.startsWith("--"));
const allowMovement = args.includes("--allow-movement");
const supported = new Set(["status", "locate", "start", "pause", "stop", "dock"]);

if (!supported.has(command)) {
  process.stderr.write("Usage: node termux/local-control.mjs <status|locate|start|pause|stop|dock> [--allow-movement]\n");
  process.exit(2);
}
if (["start", "pause", "stop", "dock"].includes(command) && !allowMovement) {
  process.stderr.write("Movement commands require --allow-movement.\n");
  process.exit(2);
}

const logger = new MemoryLogger();
const service = new VacuumService({ root, logger, pythonPath: process.env.XIAOMI_VACUUM_PYTHON });

try {
  await service.validate();
  const result = command === "status" ? await service.getStatus() : await service.execute(command === "stop" ? "pause" : command);
  process.stdout.write(`${JSON.stringify(result, null, 2)}\n`);
} catch (error) {
  process.stderr.write(`${JSON.stringify({ success: false, errorCode: error?.code ?? "device_unavailable", message: error.message })}\n`);
  process.exitCode = 1;
}
