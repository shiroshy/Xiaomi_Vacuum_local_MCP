import { spawn } from "node:child_process";
import path from "node:path";

const sleep = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

export class VacuumService {
  constructor({ root, logger, pythonPath, fake = false }) {
    this.root = root;
    this.logger = logger;
    this.pythonPath = pythonPath ?? path.join(root, "python", ".venv-termux", "bin", "python");
    this.fake = fake;
    this.fakeState = "charging";
    this.timeoutMs = 15_000;
    this.queue = Promise.resolve();
    this.children = new Set();
    this.shuttingDown = false;
  }

  async validate() {
    if (this.fake) return { configured: true, model: "dreame.vacuum.p2140p", adapter: "fake" };
    const result = await this.invokeAdapter("validate", undefined, 1);
    this.timeoutMs = (result.timeout_seconds + 3) * 1000;
    return result;
  }

  runExclusive(operation, signal) {
    const run = async () => {
      if (this.shuttingDown) throw Object.assign(new Error("Service is shutting down"), { code: "request_cancelled" });
      if (signal?.aborted) throw Object.assign(new Error("Request cancelled"), { code: "request_cancelled" });
      return operation();
    };
    const result = this.queue.then(run, run);
    this.queue = result.catch(() => undefined);
    return result;
  }

  getStatus(signal) {
    return this.runExclusive(() => this.readStatusUnlocked(signal), signal);
  }

  execute(command, signal) {
    return this.runExclusive(async () => {
      const before = await this.readStatusUnlocked(signal);
      const skipReason = this.skipReason(command, before);
      if (skipReason) {
        return { success: true, operation: command, message: skipReason, before, after: before, stateChanged: false, skipped: true };
      }

      await this.invokeAdapter(command, signal, 1);
      const after = command === "locate" ? null : await this.readStatusUnlocked(signal);
      return {
        success: true,
        operation: command,
        message: command === "locate"
          ? "Команда locate принята устройством / Locate command accepted by the device."
          : "Команда выполнена и статус повторно прочитан / Command completed and status was read again.",
        before,
        after,
        stateChanged: after !== null && before.state.toLowerCase() !== after.state.toLowerCase(),
        skipped: false,
      };
    }, signal);
  }

  skipReason(command, status) {
    if (command === "start" && status.is_cleaning) return "Пылесос уже выполняет уборку / Vacuum is already cleaning.";
    if (command === "pause" && !status.is_cleaning) return "Пылесос сейчас не убирает; пауза не отправлена / Vacuum is not cleaning; pause was not sent.";
    if (command === "dock" && (status.is_docked || status.is_returning)) return "Пылесос уже на базе или возвращается / Vacuum is already docked or returning.";
    return null;
  }

  async readStatusUnlocked(signal) {
    if (this.fake) return this.fakeStatus();
    const result = await this.invokeAdapter("status", signal, 2);
    return result.status;
  }

  fakeStatus() {
    return {
      state: this.fakeState,
      battery: 80,
      is_cleaning: this.fakeState === "sweeping",
      is_docked: this.fakeState === "charging",
      is_returning: this.fakeState === "returning",
      error: null,
      adapter: "fake",
      model: "dreame.vacuum.p2140p",
      mode: "basic",
      charging_state: this.fakeState === "charging" ? "charging" : "not_charging",
      main_brush_life_percent: 90,
      main_brush_left_hours: 270,
      side_brush_life_percent: 80,
      side_brush_left_hours: 160,
      filter_life_percent: 75,
      filter_left_hours: 112,
      cleaning_time_minutes: 0,
      cleaning_area: 0,
    };
  }

  async invokeAdapter(command, signal, attempts) {
    if (this.fake) {
      if (command === "start") this.fakeState = "sweeping";
      if (command === "pause") this.fakeState = "idle";
      if (command === "dock") this.fakeState = "returning";
      return command === "status" ? { ok: true, status: this.fakeStatus() } : { ok: true, operation: command };
    }

    let lastError;
    for (let attempt = 1; attempt <= attempts; attempt += 1) {
      if (signal?.aborted) throw Object.assign(new Error("Request cancelled"), { code: "request_cancelled" });
      try {
        return await this.spawnAdapter(command, signal);
      } catch (error) {
        lastError = error;
        if (error?.code === "request_cancelled") throw error;
        if (attempt < attempts) await sleep(500);
      }
    }
    throw lastError;
  }

  spawnAdapter(command, signal) {
    return new Promise((resolve, reject) => {
      const child = spawn(this.pythonPath, ["-m", "vacuum_bridge.termux_adapter", command], {
        cwd: this.root,
        env: { ...process.env, PYTHONPATH: path.join(this.root, "python") },
        windowsHide: true,
        stdio: ["ignore", "pipe", "pipe"],
      });
      this.children.add(child);
      let stdout = "";
      let stderrBytes = 0;
      let settled = false;
      const finish = (callback) => {
        if (settled) return;
        settled = true;
        this.children.delete(child);
        clearTimeout(timer);
        signal?.removeEventListener("abort", abort);
        callback();
      };
      const abort = () => {
        child.kill("SIGTERM");
        finish(() => reject(Object.assign(new Error("Request cancelled"), { code: "request_cancelled" })));
      };
      const timer = setTimeout(() => {
        child.kill("SIGKILL");
        finish(() => reject(Object.assign(new Error("Vacuum operation timed out"), { code: "device_timeout" })));
      }, this.timeoutMs);

      signal?.addEventListener("abort", abort, { once: true });
      child.stdout.on("data", (chunk) => { if (stdout.length < 64 * 1024) stdout += chunk.toString("utf8"); });
      child.stderr.on("data", (chunk) => { stderrBytes += chunk.length; });
      child.on("error", (error) => finish(() => reject(Object.assign(error, { code: "adapter_start_failed" }))));
      child.on("close", (exitCode) => finish(() => {
        let payload;
        try {
          payload = JSON.parse(stdout.trim());
        } catch {
          this.logger.warn("adapter_invalid_output", { command, exitCode, stderrBytes });
          reject(Object.assign(new Error("Adapter returned invalid output"), { code: "adapter_error" }));
          return;
        }
        if (exitCode !== 0 || !payload.ok) {
          this.logger.warn("adapter_call_failed", { command, exitCode, errorCode: payload.error_code, stderrBytes });
          reject(Object.assign(new Error(payload.detail ?? "Vacuum is unavailable"), { code: payload.error_code ?? "device_unavailable" }));
          return;
        }
        resolve(payload);
      }));
    });
  }

  shutdown() {
    this.shuttingDown = true;
    for (const child of this.children) child.kill("SIGTERM");
  }
}
