import fs from "node:fs";
import path from "node:path";

export class SafeLogger {
  constructor(root, fileName = "termux-mcp.log") {
    this.logDir = path.join(root, "logs");
    this.logPath = path.join(this.logDir, fileName);
    fs.mkdirSync(this.logDir, { recursive: true, mode: 0o700 });
  }

  write(level, event, fields = {}) {
    this.rotateIfNeeded();
    const safeFields = Object.fromEntries(
      Object.entries(fields).filter(([key]) => !/token|password|secret|api.?key/i.test(key)),
    );
    const line = JSON.stringify({ timestamp: new Date().toISOString(), level, event, ...safeFields });
    fs.appendFileSync(this.logPath, `${line}\n`, { encoding: "utf8", mode: 0o600 });
    fs.chmodSync(this.logPath, 0o600);
  }

  info(event, fields) {
    this.write("info", event, fields);
  }

  warn(event, fields) {
    this.write("warning", event, fields);
  }

  rotateIfNeeded() {
    try {
      if (fs.statSync(this.logPath).size < 2 * 1024 * 1024) return;
      const previous = `${this.logPath}.1`;
      if (fs.existsSync(previous)) fs.unlinkSync(previous);
      fs.renameSync(this.logPath, previous);
    } catch (error) {
      if (error?.code !== "ENOENT") throw error;
    }
  }
}

export class MemoryLogger {
  constructor() {
    this.entries = [];
  }
  info(event, fields = {}) {
    this.entries.push({ level: "info", event, ...fields });
  }
  warn(event, fields = {}) {
    this.entries.push({ level: "warning", event, ...fields });
  }
}
