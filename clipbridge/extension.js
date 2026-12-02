// Clipboard bridge: unix socket <-> vscode.env.clipboard (which reaches the real browser clipboard).
// Protocol (one request per connection, newline terminated):
//   "C<base64>\n" -> write text to the clipboard, replies "OK\n"
//   "P\n"         -> replies with the clipboard text as base64 + "\n"
const vscode = require("vscode");
const net = require("net");
const fs = require("fs");

const SOCK = process.env.CLIPBRIDGE_SOCK || "/tmp/clipbridge.sock";

async function handle(line) {
  if (line[0] === "C") {
    await vscode.env.clipboard.writeText(Buffer.from(line.slice(1), "base64").toString("utf8"));
    return "OK\n";
  }
  if (line[0] === "P") {
    const text = await vscode.env.clipboard.readText();
    return Buffer.from(text, "utf8").toString("base64") + "\n";
  }
  return "";
}

exports.activate = (ctx) => {
  try { fs.unlinkSync(SOCK); } catch {}
  const server = net.createServer((sock) => {
    let buf = "";
    sock.on("error", () => {});
    sock.on("data", (d) => {
      buf += d;
      const i = buf.indexOf("\n");
      if (i < 0) return;
      const line = buf.slice(0, i);
      buf = "";
      handle(line).then((r) => sock.end(r), () => sock.end());
    });
  });
  server.on("error", () => {});
  server.listen(SOCK, () => { try { fs.chmodSync(SOCK, 0o600); } catch {} });
  ctx.subscriptions.push({ dispose: () => { server.close(); try { fs.unlinkSync(SOCK); } catch {} } });
};

exports.deactivate = () => {};
