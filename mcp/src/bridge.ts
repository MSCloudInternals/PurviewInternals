import { spawn, type ChildProcessWithoutNullStreams } from "node:child_process";
import { fileURLToPath } from "node:url";
import { z } from "zod";

const responseSchema = z.discriminatedUnion("ok", [
    z.object({ id: z.string(), ok: z.literal(true), data: z.unknown() }).strict(),
    z.object({ id: z.string(), ok: z.literal(false), error: z.string() }).strict(),
]);
type Response = z.infer<typeof responseSchema>;
export type Arguments = Record<string, number>;

export class BridgeError extends Error {
    constructor(readonly code: string) {
        super(code);
    }
}

export class ReadOnlyBridge {
    private child?: ChildProcessWithoutNullStreams;
    private childClosed: Promise<void> = Promise.resolve();
    private closed = false;
    private outstanding = 0;
    private nextId = 0;
    private queue: Promise<void> = Promise.resolve();
    private pending?: {
        id: string;
        resolve: (response: Response) => void;
        reject: (error: Error) => void;
        timer: NodeJS.Timeout;
    };

    constructor(
        private readonly childEnv: NodeJS.ProcessEnv = process.env,
        private readonly hostPath = fileURLToPath(new URL("../bridge/ReadOnlyHost.ps1", import.meta.url)),
        private readonly modulePath?: string,
        private readonly timeoutMs = 60_000,
    ) {}

    private start(): ChildProcessWithoutNullStreams {
        if (this.closed) throw new BridgeError("session_lost");
        if (this.child) return this.child;
        const args = ["-NoLogo", "-NoProfile", "-NonInteractive", "-File", this.hostPath];
        if (this.modulePath) args.push("-ModulePath", this.modulePath);
        const child = spawn("pwsh", args, {
            stdio: ["pipe", "pipe", "pipe"],
            windowsHide: true,
            env: this.childEnv,
        });
        this.child = child;
        this.childClosed = new Promise<void>((resolve) => child.once("close", resolve));
        let buffer = "";
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", (chunk: string) => {
            buffer += chunk;
            let newline: number;
            while ((newline = buffer.indexOf("\n")) !== -1) {
                const line = buffer.slice(0, newline);
                buffer = buffer.slice(newline + 1);
                if (Buffer.byteLength(line, "utf8") > 256 * 1024) {
                    this.stop("invalid_response");
                    return;
                }
                let response: Response;
                try {
                    response = responseSchema.parse(JSON.parse(line));
                } catch {
                    this.stop("invalid_response");
                    return;
                }
                const pending = this.pending;
                if (!pending || pending.id !== response.id) {
                    this.stop("invalid_response");
                    return;
                }
                clearTimeout(pending.timer);
                this.pending = undefined;
                pending.resolve(response);
            }
            if (Buffer.byteLength(buffer, "utf8") > 256 * 1024) this.stop("invalid_response");
        });
        // PowerShell diagnostics can contain cookies or upstream response bodies.
        child.stderr.resume();
        child.stdin.on("error", () => this.stop("session_lost"));
        child.on("error", () => this.stop("session_lost"));
        child.on("exit", () => this.stop("session_lost"));
        return child;
    }

    private stop(code: string): void {
        this.closed = true;
        const child = this.child;
        this.child = undefined;
        child?.kill();
        if (this.pending) {
            clearTimeout(this.pending.timer);
            this.pending.reject(new BridgeError(code));
            this.pending = undefined;
        }
    }

    async invoke(operation: string, args: Arguments, signal?: AbortSignal): Promise<unknown> {
        if (this.closed) throw new BridgeError("session_lost");
        if (signal?.aborted) throw new BridgeError("request_cancelled");
        if (this.outstanding >= 8) throw new BridgeError("server_busy");
        const startup = !this.child && this.outstanding === 0;
        const deadline = Date.now() + (startup && this.timeoutMs === 60_000 ? 180_000 : this.timeoutMs);
        this.outstanding++;
        const run = async () => {
            if (signal?.aborted) throw new BridgeError("request_cancelled");
            if (this.closed) throw new BridgeError("session_lost");
            const remaining = deadline - Date.now();
            if (remaining <= 0) throw new BridgeError("session_timed_out");
            const child = this.start();
            const id = String(++this.nextId);
            const cancel = () => this.stop("request_cancelled");
            signal?.addEventListener("abort", cancel, { once: true });
            try {
                const response = await new Promise<Response>((resolve, reject) => {
                    const timer = setTimeout(() => this.stop("session_timed_out"), remaining);
                    this.pending = { id, resolve, reject, timer };
                    child.stdin.write(`${JSON.stringify({ id, operation, args })}\n`, (error) => {
                        if (error) this.stop("session_lost");
                    });
                });
                if (!response.ok) throw new BridgeError(response.error);
                return response.data;
            } finally {
                signal?.removeEventListener("abort", cancel);
            }
        };
        const result = this.queue.then(run);
        this.queue = result.then(() => {}, () => {});
        return result.finally(() => { this.outstanding--; });
    }

    close(): Promise<void> {
        this.stop("session_lost");
        return this.childClosed;
    }
}
