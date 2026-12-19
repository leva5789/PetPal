// Futtatás: cd functions && npm test
// A Firebase-t és az OpenAI-t mockoljuk, így nem kell hálózat vagy kulcs.
const test = require("node:test");
const assert = require("node:assert");
const path = require("path");
const { Readable } = require("stream");

const FN = path.join(__dirname, "..");
const R = (m) => require.resolve(m, { paths: [FN] });
const inject = (m, exports) => {
  require.cache[R(m)] = { id: R(m), filename: R(m), loaded: true, exports };
};

let axiosImpl;
let lastAxios;
inject("axios", { post: async (...a) => { lastAxios = a; return axiosImpl(...a); } });

const files = {};
inject("firebase-admin", {
  initializeApp() {},
  auth: () => ({
    verifyIdToken: async (t) => {
      if (t === "valid-token") return { uid: "user1" };
      throw new Error("invalid token");
    },
  }),
  storage: () => ({
    bucket: () => ({
      file: (p) => ({
        exists: async () => [p in files],
        createReadStream: () => Readable.from([files[p]]),
      }),
    }),
  }),
});
const registeredOptions = {};
inject("firebase-functions", {
  https: {
    onRequest: (opts, handler) => {
      const h = handler || opts;
      h.__opts = handler ? opts : {};
      return h;
    },
  },
});

const ex = require(path.join(FN, "index.js"));
const helpers = require(path.join(FN, "helpers.js"));

function call(fn, { method = "POST", body = {}, query = {}, token = "valid-token" } = {}) {
  return new Promise((resolve) => {
    const headers = { origin: "https://petpal-9e193.web.app" };
    if (token) headers.authorization = `Bearer ${token}`;
    const req = { method, body, query, headers, url: "/" };
    const { PassThrough } = require("stream");
    const res = new PassThrough();
    res.statusCode = 200;
    res._h = {};
    res.setHeader = (k, v) => { res._h[k.toLowerCase()] = v; };
    res.getHeader = (k) => res._h[k.toLowerCase()];
    res.removeHeader = () => {};
    res.set = (k, v) => { res.setHeader(k, v); return res; };
    res.status = (c) => { res.statusCode = c; return res; };
    const chunks = [];
    let finished = false;
    const done = (b) => { if (!finished) { finished = true; resolve({ status: res.statusCode, body: b }); } };
    res.on("data", (c) => chunks.push(c));
    res.json = done;
    res.send = done;
    res.end = (b) => done(b ?? Buffer.concat(chunks).toString());
    res.on("finish", () => done(Buffer.concat(chunks).toString()));
    fn(req, res);
  });
}

const reply = (content) => async () => ({ data: { choices: [{ message: { content } }] } });

test.beforeEach(() => {
  process.env.OPENAI_API_KEY = "test-key";
  axiosImpl = reply("ok");
  console.error = () => {};
  console.warn = () => {};
});

test("minden HTTP függvény nyilvánosan meghívható (invoker: public)", () => {
  for (const name of ["petpalChat", "categorizeTask", "generatePetInfo", "generateDailyTip", "getStorageImage"]) {
    assert.strictEqual(ex[name].__opts.invoker, "public", name);
  }
});

test("AI végpontok token nélkül 401-et adnak és nem hívják az OpenAI-t", async () => {
  for (const name of ["petpalChat", "categorizeTask", "generatePetInfo", "generateDailyTip"]) {
    lastAxios = null;
    const r = await call(ex[name], { body: { message: "x", description: "x", breed: "Beagle" }, token: null });
    assert.strictEqual(r.status, 401, name);
    assert.strictEqual(lastAxios, null, name);
    const r2 = await call(ex[name], { body: { message: "x", description: "x", breed: "Beagle" }, token: "rossz" });
    assert.strictEqual(r2.status, 401, name);
  }
});

test("petpalChat: validáció és normál válasz", async () => {
  assert.strictEqual((await call(ex.petpalChat, { body: {} })).status, 400);
  assert.strictEqual((await call(ex.petpalChat, { body: { message: "   " } })).status, 400);
  assert.strictEqual((await call(ex.petpalChat, { body: { message: "x".repeat(5000) } })).status, 400);
  axiosImpl = reply("Napi két séta ajánlott.");
  const r = await call(ex.petpalChat, { body: { message: "Mennyit sétáljon?" } });
  assert.deepStrictEqual(r, { status: 200, body: { reply: "Napi két séta ajánlott." } });
  assert.strictEqual(lastAxios[2].headers.Authorization, "Bearer test-key");
});

test("hiányzó kulcs esetén nem hív OpenAI-t placeholder kulccsal", async () => {
  delete process.env.OPENAI_API_KEY;
  lastAxios = null;
  const r = await call(ex.petpalChat, { body: { message: "hi" } });
  assert.strictEqual(r.status, 500);
  assert.strictEqual(lastAxios, null);
});

test("OpenAI hiba (pl. elfogyott kredit) nem szivárogtat részleteket", async () => {
  axiosImpl = async () => {
    const e = new Error("x");
    e.response = { status: 429, data: { error: { message: "You have no credits remaining" } } };
    throw e;
  };
  const r = await call(ex.petpalChat, { body: { message: "hi" } });
  assert.strictEqual(r.status, 503);
  assert.ok(!JSON.stringify(r.body).includes("credits"));
});

test("categorizeTask: modellválasz normalizálása", async () => {
  const cases = [["walk", "walk"], ["WALK\n", "walk"], ['"vet"', "vet"], ["feeding.", "feeding"], ["valami más", "not_understood"]];
  for (const [model, expected] of cases) {
    axiosImpl = reply(model);
    const r = await call(ex.categorizeTask, { body: { description: "Sétáltasd meg" } });
    assert.deepStrictEqual(r.body, { category: expected }, model);
  }
  assert.strictEqual((await call(ex.categorizeTask, { body: {} })).status, 400);
});

test("generatePetInfo: JSON kinyerése és breedName visszaadása", async () => {
  axiosImpl = reply('Sure! ```json\n{"description":"d","care_instructions":"c","fun_fact":"f"}\n```');
  const r = await call(ex.generatePetInfo, { body: { breed: "Beagle", petName: "Bodri" } });
  assert.strictEqual(r.status, 200);
  assert.strictEqual(r.body.breedName, "Beagle");
  assert.strictEqual(r.body.description, "d");
  axiosImpl = reply("nem json");
  assert.strictEqual((await call(ex.generatePetInfo, { body: { breed: "Beagle" } })).status, 500);
  assert.strictEqual((await call(ex.generatePetInfo, { body: {} })).status, 400);
});

test("generateDailyTip: hibás recentTasks típus sem okoz hibát", async () => {
  axiosImpl = reply(" Tipp. ");
  let r = await call(ex.generateDailyTip, { body: { recentTasks: "séta" } });
  assert.deepStrictEqual(r, { status: 200, body: { tip: "Tipp." } });
  r = await call(ex.generateDailyTip, { body: {} });
  assert.strictEqual(r.status, 200);
});

test("getStorageImage: csak a képmappákból szolgál ki", async () => {
  files["milestone_images/p1/a.jpg"] = "JPEG";
  files["users_private/secret.txt"] = "TITOK";
  assert.strictEqual((await call(ex.getStorageImage, { method: "GET", query: {} })).status, 400);
  assert.strictEqual((await call(ex.getStorageImage, { method: "GET", query: { path: "users_private/secret.txt" } })).status, 403);
  assert.strictEqual((await call(ex.getStorageImage, { method: "GET", query: { path: "milestone_images/../users_private/secret.txt" } })).status, 403);
  assert.strictEqual((await call(ex.getStorageImage, { method: "GET", query: { path: "milestone_images/nincs.jpg" } })).status, 404);
  const ok = await call(ex.getStorageImage, { method: "GET", query: { path: "milestone_images/p1/a.jpg" } });
  assert.ok(String(ok.body).includes("JPEG"));
});

test("helpers.isAllowedImagePath", () => {
  assert.ok(helpers.isAllowedImagePath("pet_images/a.jpg"));
  assert.ok(!helpers.isAllowedImagePath("/pet_images/a.jpg"));
  assert.ok(!helpers.isAllowedImagePath(123));
});
