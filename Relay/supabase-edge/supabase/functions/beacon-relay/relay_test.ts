// The relay's checks, with no network: run `deno test` in Relay/supabase-edge.

import {
  allowedLabels, ANSWERS, appJWT, clientAddress, type Config, dependencies, handle, loadConfig,
  MAX_ATTACHMENT_BASE64, MAX_REQUEST_BYTES, attachmentsNote, fileReport, kindOf, RateLimiter, readCapped, routeFor, safeFilename, tokenMatches,
  validatePayload,
} from "./relay.ts";

function assert(condition: unknown, message = "assertion failed"): asserts condition {
  if (!condition) throw new Error(message);
}
const equal = (actual: unknown, expected: unknown) =>
  assert(JSON.stringify(actual) === JSON.stringify(expected), `${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);

const env = (values: Record<string, string>) => (name: string) => values[name];
const base = {
  BEACON_APP_TOKEN: "secret-app-token",
  GITHUB_APP_ID: "12345",
  GITHUB_APP_PRIVATE_KEY: "unused",
  GITHUB_INSTALLATION_ID: "777",
};

const report = (overrides: Record<string, unknown> = {}) => ({
  title: "Save went white",
  body: "## What they attached\n\n- `shot.png` (3 B)\n",
  labels: ["beacon", "type:bug"],
  reference: "BN-ABC123",
  account: "anonymous-1234",
  anonymous: true,
  app: "com.example.harbour",
  contact: "sam@example.com",
  attachments: [{ filename: "shot.png", base64: "AQID" }],
  ...overrides,
});

// MARK: The app token

Deno.test("the app token must match exactly", () => {
  assert(tokenMatches("Bearer secret-app-token", "secret-app-token"));
  assert(!tokenMatches("Bearer secret-app-tokem", "secret-app-token"));
  assert(!tokenMatches("Bearer secret-app-token-and-more", "secret-app-token"));
  assert(!tokenMatches("secret-app-token", "secret-app-token"), "needs the Bearer prefix");
  assert(!tokenMatches(null, "secret-app-token"));
  assert(!tokenMatches("Bearer ", ""), "an empty secret lets nobody in");
});

// MARK: Routing

Deno.test("each app goes to its own repository, and others to the default", () => {
  const config = loadConfig(env({
    ...base,
    TARGET_OWNER: "team", TARGET_REPO: "feedback",
    TARGETS: JSON.stringify({
      "com.example.harbour": "team/harbour",
      "com.example.lighthouse": { repo: "other-org/lighthouse", installation: "888" },
    }),
  }));
  equal(routeFor("com.example.harbour", config), { owner: "team", repo: "harbour", installationId: "777" });
  equal(routeFor("com.example.lighthouse", config), { owner: "other-org", repo: "lighthouse", installationId: "888" });
  equal(routeFor("com.example.unknown", config), { owner: "team", repo: "feedback", installationId: "777" });
});

Deno.test("a bundle id that names an object's own machinery finds nothing", () => {
  const config = loadConfig(env({ ...base, TARGETS: JSON.stringify({ "com.example.harbour": "team/harbour" }) }));
  for (const app of ["__proto__", "constructor", "toString"]) equal(routeFor(app, config), null);
  assert("error" in validatePayload(report({ app: "__proto__" })), "not a bundle id");
  assert("error" in validatePayload(report({ app: "com.example/../x" })), "not a bundle id");
  assert("payload" in validatePayload(report({ app: "" })), "an app that didn't say goes to the default");
});

Deno.test("an unknown app with no default goes nowhere", () => {
  const config = loadConfig(env({ ...base, TARGETS: JSON.stringify({ "com.example.harbour": "team/harbour" }) }));
  equal(routeFor("com.example.unknown", config), null);
});

Deno.test("missing settings are named", () => {
  let message = "";
  try {
    loadConfig(env({ BEACON_APP_TOKEN: "x" }));
  } catch (error) {
    message = (error as Error).message;
  }
  assert(message.includes("GITHUB_APP_ID") && message.includes("GITHUB_APP_PRIVATE_KEY"), message);
});

// MARK: The report

Deno.test("a report the app sends is accepted as it is", () => {
  const checked = validatePayload(report());
  assert("payload" in checked);
  equal(checked.payload.app, "com.example.harbour");
  equal(checked.payload.contact, "sam@example.com");
});

Deno.test("a report of the wrong shape is refused", () => {
  for (const bad of [null, [], "text", report({ reference: "../../x" }), report({ title: "" }),
    report({ labels: "beacon" }), report({ attachments: [{ filename: "a.png", base64: "not base64!" }] }),
    report({ contact: 42 })]) {
    const checked = validatePayload(bad);
    assert("error" in checked && checked.status === 400, `accepted ${JSON.stringify(bad)}`);
  }
});

Deno.test("only Beacon's own labels are passed on", () => {
  equal(allowedLabels(["beacon", "type:bug", "impact:slowed", "area:sync-engine", "area:Sync Engine",
    "severity:critical", "anything-else", "beacon"]), ["beacon", "type:bug", "impact:slowed", "area:sync-engine"]);
  const checked = validatePayload(report({ labels: ["beacon", "made-up"] }));
  assert("payload" in checked);
  equal(checked.payload.labels, ["beacon"]);
});

Deno.test("a builder's report keeps todo or the waiting flag, and the removed labels are dropped", () => {
  equal(allowedLabels(["beacon", "type:bug", "todo", "flag:waiting-for-human"]), ["beacon", "type:bug", "todo", "flag:waiting-for-human"]);
  equal(allowedLabels(["from-builder", "hold", "severity:high", "wontfix", "test", "red-main"]), []);
});

Deno.test("the feedback-document label is passed on, with a document attached", () => {
  const checked = validatePayload(report({
    labels: ["beacon", "type:feedback-document"],
    attachments: [{ filename: "review.docx", base64: "aGVsbG8=" }],
  }));
  assert("payload" in checked);
  equal(checked.payload.labels, ["beacon", "type:feedback-document"]);
  equal(checked.payload.attachments[0].filename, "review.docx");
});

Deno.test("a body too long to take its attachment links is refused", () => {
  assert("error" in validatePayload(report({ body: "x".repeat(50_001) })));
});

Deno.test("attachments over the app's own limit are refused as too large", () => {
  const big = "A".repeat(MAX_ATTACHMENT_BASE64 + 4);
  const checked = validatePayload(report({ attachments: [{ filename: "big.mov", base64: big }] }));
  assert("error" in checked && checked.status === 413);
});

Deno.test("a filename can't climb out of the attachments folder", () => {
  equal(safeFilename("../../etc/passwd"), "__.._etc_passwd");
  equal(safeFilename("Screen Shot at 1.23 PM.png"), "Screen Shot at 1.23_PM.png");
  equal(safeFilename(""), "attachment");
});

Deno.test("nothing the reporter can be shown names GitHub", () => {
  for (const sentence of Object.values(ANSWERS)) {
    for (const word of ["github", "issue", "repositor", "label"]) {
      assert(!sentence.toLowerCase().includes(word), `${word} in: ${sentence}`);
    }
  }
});

// MARK: Rate limits

Deno.test("the limiter forgets the oldest keys instead of growing forever", () => {
  const limiter = new RateLimiter(5, () => 0, 3);
  for (const key of ["a", "b", "c", "d", "e"]) limiter.allow(key);
  equal(limiter.size, 3);
});

Deno.test("the caller's address is the hop the platform added, not one the caller wrote", () => {
  const request = new Request("https://relay.example", { headers: { "X-Forwarded-For": "1.2.3.4, 203.0.113.9" } });
  equal(clientAddress(request), "203.0.113.9");
  equal(clientAddress(new Request("https://relay.example")), "unknown");
});

Deno.test("a body is cut off at the limit even with no Content-Length", async () => {
  const stream = (size: number) => new ReadableStream<Uint8Array>({
    start(controller) {
      for (let sent = 0; sent < size; sent += 1024) controller.enqueue(new Uint8Array(1024).fill(65));
      controller.close();
    },
  });
  const request = (size: number) => new Request("https://relay.example", { method: "POST", body: stream(size), duplex: "half" } as RequestInit);
  equal(await readCapped(request(4096), 2048), null);
  equal((await readCapped(request(2048), 2048))?.length, 2048);
  assert(MAX_REQUEST_BYTES < 64 * 1024 * 1024);
});

Deno.test("a key is held to its hourly count, and freed an hour later", () => {
  let now = 0;
  const limiter = new RateLimiter(2, () => now);
  assert(limiter.allow("a") && limiter.allow("a"));
  assert(!limiter.allow("a"));
  assert(limiter.allow("b"), "another key is counted on its own");
  now = 3_600_001;
  assert(limiter.allow("a"));
});

// MARK: The request, end to end, against a pretend GitHub

const algorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
const pem = (label: string, der: Uint8Array) =>
  `-----BEGIN ${label}-----\n${btoa(String.fromCharCode(...der))}\n-----END ${label}-----`;

async function testKeyPair() {
  return await crypto.subtle.generateKey(
    { ...algorithm, modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) }, true, ["sign", "verify"]);
}

async function testKeyPEM(): Promise<string> {
  const pair = await testKeyPair();
  return pem("PRIVATE KEY", new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey)));
}

/** The PKCS#1 key inside a PKCS#8 one: the OCTET STRING after the version and algorithm. */
function pkcs1Inside(pkcs8: Uint8Array): Uint8Array {
  let i = 1 + (pkcs8[1] & 0x80 ? 1 + (pkcs8[1] & 0x7f) : 1); // outer SEQUENCE header
  i += 3 + 15 + 1; // version, algorithm, OCTET STRING tag
  const lengthBytes = pkcs8[i] & 0x80 ? pkcs8[i] & 0x7f : 0;
  let length = lengthBytes ? 0 : pkcs8[i];
  for (let k = 1; k <= lengthBytes; k++) length = (length << 8) | pkcs8[i + k];
  i += 1 + lengthBytes;
  return pkcs8.slice(i, i + length);
}

Deno.test("the app's JWT carries the app id and a short life", async () => {
  const jwt = await appJWT("12345", await testKeyPEM(), 1_000_000);
  const claims = JSON.parse(atob(jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
  equal(claims, { iat: 999_940, exp: 1_000_540, iss: "12345" });
});

Deno.test("a key in the form GitHub hands out signs a JWT that verifies", async () => {
  const pair = await testKeyPair();
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const jwt = await appJWT("12345", pem("RSA PRIVATE KEY", pkcs1Inside(pkcs8)), 1_000_000);
  const [header, claims, signature] = jwt.split(".");
  const bytes = Uint8Array.from(atob(signature.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
  assert(await crypto.subtle.verify(algorithm, pair.publicKey, bytes, new TextEncoder().encode(`${header}.${claims}`)));
});

function pretendGitHub(calls: string[]): typeof fetch {
  return (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input).replace("https://api.github.com/", "");
    calls.push(`${init?.method ?? "GET"} ${url}`);
    const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status });
    if (url === "repos/team/found/installation") return json(200, { id: 999 });
    if (url.endsWith("/access_tokens")) return json(201, { token: "installation-token", expires_at: "2999-01-01T00:00:00Z" });
    if (url.endsWith("/issues")) {
      const sent = JSON.parse(String(init?.body));
      assert(!sent.body.includes("beacon-attachments"), "no branch is named");
      assert(!sent.labels.includes("made-up"), "unknown labels are dropped");
      return json(201, { number: 42, html_url: "https://example.com/issues/42" });
    }
    return json(404, { message: "Not Found" });
  }) as typeof fetch;
}

async function testConfig(): Promise<Config> {
  return loadConfig(env({ ...base, GITHUB_APP_PRIVATE_KEY: await testKeyPEM(), TARGET_OWNER: "team", TARGET_REPO: "feedback" }));
}

const post = (body: unknown, token = "secret-app-token") =>
  new Request("https://relay.example/beacon-relay", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "X-Forwarded-For": "203.0.113.9" },
    body: JSON.stringify(body),
  });

Deno.test("a report is filed with its attachment held, and the issue says so", async () => {
  const calls: string[] = [];
  const held: string[] = [];
  const hold = (path: string) => { held.push(path); return Promise.resolve("stored" as const); };
  const deps = { ...dependencies(await testConfig(), pretendGitHub(calls)), log: () => {}, hold };
  const response = await handle(post(report()), deps);
  equal(response.status, 201);
  equal(await response.json(), { issue_number: 42, html_url: "https://example.com/issues/42" });
  equal(held, ["BN-ABC123/shot.png"]);
  assert(!calls.some((c) => c.includes("/contents/") || c.includes("/git/")), "nothing is committed: " + calls.join("\n"));
});

Deno.test("the issue lists held files with their kinds, and files it could not hold", () => {
  const note = attachmentsNote(["shot.png", "clip.mov"], [{ name: "huge.pdf", why: "over the board's 32 MiB limit per file" }]);
  assert(note.includes("`shot.png` (picture)"));
  assert(note.includes("`clip.mov` (video)"));
  assert(note.includes("`huge.pdf` (PDF): over the board's 32 MiB limit per file"));
  equal(kindOf("notes.md"), "text or document");
});

Deno.test("a relay with no place to hold files still files the report and says the files were not kept", async () => {
  let body = "";
  const fetchFn = (async (input: string | URL | Request, init?: RequestInit) => {
    if (String(input).endsWith("/issues")) body = JSON.parse(String(init?.body)).body;
    return new Response(JSON.stringify({ number: 1, html_url: "https://example.com/1" }), { status: 201 });
  }) as typeof fetch;
  const payload = { title: "t", body: "b", labels: [], reference: "BN-ABC123", account: "a", app: "",
    attachments: [{ filename: "shot.png", base64: "AQID" }] };
  const target = { owner: "team", repo: "feedback", installationId: "1" };
  await fileReport(payload, target, "t", fetchFn);
  assert(body.includes("no place to hold files"), body);
  assert(!body.includes("beacon-attachments"));
});

Deno.test("a file the hold refuses to take is reported as kept on the device", async () => {
  let body = "";
  const fetchFn = (async (input: string | URL | Request, init?: RequestInit) => {
    if (String(input).endsWith("/issues")) body = JSON.parse(String(init?.body)).body;
    return new Response(JSON.stringify({ number: 1, html_url: "https://example.com/1" }), { status: 201 });
  }) as typeof fetch;
  const payload = { title: "t", body: "b", labels: [], reference: "BN-ABC123", account: "a", app: "",
    attachments: [{ filename: "shot.png", base64: "AQID" }] };
  const target = { owner: "team", repo: "feedback", installationId: "1" };
  await fileReport(payload, target, "t", fetchFn, () => Promise.reject(new Error("bucket down")));
  assert(body.includes("could not hold it"), body);
});

Deno.test("with no installation id set, the repository's installation is looked up", async () => {
  const calls: string[] = [];
  const { GITHUB_INSTALLATION_ID: _, ...noInstallation } = base;
  const config = loadConfig(env({
    ...noInstallation, GITHUB_APP_PRIVATE_KEY: await testKeyPEM(), TARGET_OWNER: "team", TARGET_REPO: "found",
  }));
  const deps = { ...dependencies(config, pretendGitHub(calls)), log: () => {} };
  equal((await handle(post(report()), deps)).status, 201);
  assert(calls.includes("POST app/installations/999/access_tokens"), calls.join("\n"));
});

Deno.test("a wrong token files nothing", async () => {
  const calls: string[] = [];
  const deps = { ...dependencies(await testConfig(), pretendGitHub(calls)), log: () => {} };
  const response = await handle(post(report(), "guess"), deps);
  equal(response.status, 401);
  equal(calls.length, 0);
});

Deno.test("one device sending too much is slowed down", async () => {
  const config = { ...await testConfig(), perDevicePerHour: 1 };
  const deps = { ...dependencies(config, pretendGitHub([])), log: () => {} };
  equal((await handle(post(report()), deps)).status, 201);
  const second = await handle(post(report()), deps);
  equal(second.status, 429);
  equal(await second.json(), { error: ANSWERS.tooMany });
});

function browserPost(origin: string, method = "POST") {
  const request = method === "OPTIONS" ? post(report()) : post(report());
  const headers = new Headers(request.headers);
  headers.set("Origin", origin);
  return new Request(request.url, { method, headers, body: method === "POST" ? request.body : undefined });
}

Deno.test("a browser on a listed site is answered with CORS headers, and preflight is allowed", async () => {
  const config = { ...await testConfig(), allowedOrigins: ["https://site.test"] };
  const deps = { ...dependencies(config, pretendGitHub([])), log: () => {} };
  const preflight = await handle(browserPost("https://site.test", "OPTIONS"), deps);
  equal(preflight.status, 204);
  equal(preflight.headers.get("Access-Control-Allow-Origin"), "https://site.test");
  const sent = await handle(browserPost("https://site.test"), deps);
  equal(sent.status, 201);
  equal(sent.headers.get("Access-Control-Allow-Origin"), "https://site.test");
});

Deno.test("a browser on any other site is refused before anything is read", async () => {
  const calls: string[] = [];
  const config = { ...await testConfig(), allowedOrigins: ["https://site.test"] };
  const deps = { ...dependencies(config, pretendGitHub(calls)), log: () => {} };
  const response = await handle(browserPost("https://evil.test"), deps);
  equal(response.status, 403);
  equal(calls.length, 0);
  const none = await handle(browserPost("https://site.test"), { ...deps, config: { ...config, allowedOrigins: [] } });
  equal(none.status, 403);
});

Deno.test("a host's own address function is what the address limit counts", async () => {
  const config = { ...await testConfig(), perIPPerHour: 1 };
  const deps = {
    ...dependencies(config, pretendGitHub([])), log: () => {},
    clientAddressOf: (request: Request) => request.headers.get("X-Test-Caller") ?? "none",
  };
  const from = (caller: string, account: string) => {
    const request = post(report({ account }));
    request.headers.set("X-Test-Caller", caller);
    return handle(request, deps);
  };
  equal((await from("a", "one")).status, 201);
  equal((await from("a", "two")).status, 429);
  equal((await from("b", "three")).status, 201);
});
