import WebSocket from "ws";

export interface GodotError {
  code: string;
  message: string;
  suggestion?: string;
  details?: unknown;
}

export class GodotCallError extends Error {
  constructor(public readonly info: GodotError) {
    super(info.message);
  }
}

type Pending = { resolve: (v: unknown) => void; reject: (e: unknown) => void; timer: NodeJS.Timeout };

const log = (...a: unknown[]) => console.error("[godot-mcp]", ...a);

/**
 * WebSocket client to the Godot editor plugin.
 * - Auto-reconnect with exponential backoff (1s -> 60s max)
 * - Heartbeat ping every 10s; connection is recycled if 2 pongs are missed
 * - Request/response correlation by id with per-call timeout
 */
export class GodotConnection {
  private ws: WebSocket | null = null;
  private nextId = 1;
  private pending = new Map<number, Pending>();
  private backoff = 1000;
  private readonly maxBackoff = 60000;
  private heartbeat: NodeJS.Timeout | null = null;
  private lastPong = 0;
  private reconnectTimer: NodeJS.Timeout | null = null;
  private waiters: Array<() => void> = [];
  private closed = false;
  public godotInfo: Record<string, unknown> = {};

  constructor(private readonly url: string) {}

  get connected(): boolean {
    return this.ws?.readyState === WebSocket.OPEN;
  }

  start(): void {
    this.connect();
  }

  stop(): void {
    this.closed = true;
    if (this.reconnectTimer) clearTimeout(this.reconnectTimer);
    if (this.heartbeat) clearInterval(this.heartbeat);
    this.ws?.close();
  }

  private connect(): void {
    if (this.closed) return;
    const ws = new WebSocket(this.url, { maxPayload: 64 * 1024 * 1024 });
    this.ws = ws;

    ws.on("open", () => {
      log(`connected to Godot at ${this.url}`);
      this.backoff = 1000;
      this.lastPong = Date.now();
      ws.send(JSON.stringify({ type: "hello", role: "mcp", version: "1.0.0" }));
      this.startHeartbeat();
      const w = this.waiters;
      this.waiters = [];
      w.forEach((f) => f());
    });

    ws.on("message", (data) => this.onMessage(data.toString()));

    ws.on("close", () => {
      if (this.ws === ws) this.handleDisconnect();
    });

    ws.on("error", (err) => {
      // 'close' follows; avoid noisy logs while Godot is not open
      if ((err as NodeJS.ErrnoException).code !== "ECONNREFUSED") log("socket error:", err.message);
    });
  }

  private handleDisconnect(): void {
    if (this.heartbeat) clearInterval(this.heartbeat);
    this.heartbeat = null;
    for (const [id, p] of this.pending) {
      clearTimeout(p.timer);
      p.reject(new GodotCallError({
        code: "DISCONNECTED",
        message: "Connection to Godot was lost while the command was running.",
        suggestion: "The editor may have crashed or been closed. Reopen it; the server reconnects automatically.",
      }));
      this.pending.delete(id);
    }
    if (this.closed) return;
    const delay = this.backoff;
    this.backoff = Math.min(this.backoff * 2, this.maxBackoff);
    this.reconnectTimer = setTimeout(() => this.connect(), delay);
  }

  private startHeartbeat(): void {
    if (this.heartbeat) clearInterval(this.heartbeat);
    this.heartbeat = setInterval(() => {
      if (!this.connected) return;
      if (Date.now() - this.lastPong > 25000) {
        log("heartbeat lost, reconnecting");
        this.ws?.terminate();
        return;
      }
      this.ws!.send(JSON.stringify({ type: "ping", t: Date.now() }));
    }, 10000);
  }

  private onMessage(raw: string): void {
    let msg: any;
    try {
      msg = JSON.parse(raw);
    } catch {
      log("invalid JSON from Godot");
      return;
    }
    if (msg.type === "pong") {
      this.lastPong = Date.now();
      return;
    }
    if (msg.type === "welcome") {
      this.godotInfo = msg.info ?? {};
      this.lastPong = Date.now();
      return;
    }
    if (msg.type === "ping") {
      this.ws?.send(JSON.stringify({ type: "pong", t: msg.t }));
      return;
    }
    const p = this.pending.get(msg.id);
    if (!p) return;
    this.lastPong = Date.now();
    clearTimeout(p.timer);
    this.pending.delete(msg.id);
    if (msg.error) p.reject(new GodotCallError(msg.error));
    else p.resolve(msg.result);
  }

  private waitForConnection(ms: number): Promise<boolean> {
    if (this.connected) return Promise.resolve(true);
    // If we're sitting in a long backoff, try right away.
    if (this.reconnectTimer && this.ws?.readyState !== WebSocket.CONNECTING) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
      this.connect();
    }
    return new Promise((resolve) => {
      const t = setTimeout(() => {
        this.waiters = this.waiters.filter((f) => f !== done);
        resolve(false);
      }, ms);
      const done = () => {
        clearTimeout(t);
        resolve(true);
      };
      this.waiters.push(done);
    });
  }

  async call(method: string, params: Record<string, unknown>, timeoutMs = 30000): Promise<unknown> {
    if (!(await this.waitForConnection(4000))) {
      throw new GodotCallError({
        code: "NOT_CONNECTED",
        message: `Godot editor is not connected (${this.url}).`,
        suggestion: "Open your project in Godot 4.7+ and enable the plugin in Project Settings > Plugins > Godot MCP. Check that port 6505 is free (or set GODOT_MCP_PORT to match the plugin setting godot_mcp/port).",
      });
    }
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new GodotCallError({
          code: "TIMEOUT",
          message: `Godot did not answer '${method}' within ${Math.round(timeoutMs / 1000)}s.`,
          suggestion: "The editor may be busy (importing, a modal dialog open, or a long-running script). Check the Godot window and retry.",
        }));
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timer });
      this.ws!.send(JSON.stringify({ id, method, params }));
    });
  }
}
