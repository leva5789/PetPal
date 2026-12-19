const functions = require("firebase-functions");
const axios = require("axios");
const cors = require("cors")({ origin: true });
const admin = require("firebase-admin");
const { parseJsonFromModel, isAllowedImagePath } = require("./helpers");

admin.initializeApp();

// Az OpenAI kulcs Secret Managerből jön:
//   firebase functions:secrets:set OPENAI_API_KEY
// SOHA ne írd bele a kódba!
const HTTP_OPTIONS = {
  invoker: "public", // a Cloud Run szolgáltatás nyilvánosan hívható legyen (a hitelesítést mi végezzük)
  secrets: ["OPENAI_API_KEY"],
};
const OPENAI_MODEL = "gpt-4.1-mini";

// Kategória kulcsok, amikkel dolgozunk
const CATEGORY_KEYS = [
  "walk",              // séta, mozgatás
  "vet",               // állatorvos, oltás, kontroll
  "feeding",           // etetés
  "watering",          // itatás
  "grooming",          // fürdetés, szőr/karma ápolás
  "training",          // tanítás, tréning
  "play",              // játék
  "medication",        // gyógyszeres kezelés
  "cleaning",          // fekhely/tál tisztítása
  "shopping",          // kutya cuccok vásárlása
  "multi_pet",         // több állatot érintő dolog
  "other_pet_related", // egyéb állatos feladat
  "not_understood",    // értelmezhetetlen / random szöveg
];

const MAX_INPUT_LENGTH = 2000;

function getOpenAIKey() {
  const key = process.env.OPENAI_API_KEY;
  return key && key.trim() ? key.trim() : null;
}

/**
 * Ellenőrzi a Firebase ID tokent (Authorization: Bearer <token>).
 * Csak bejelentkezett felhasználók hívhatják az OpenAI-t használó végpontokat,
 * így idegenek nem tudják elhasználni a kreditet.
 */
async function requireUser(req, res) {
  const header = req.headers.authorization || "";
  const match = header.match(/^Bearer (.+)$/);
  if (!match) {
    res.status(401).json({ error: "Unauthorized" });
    return null;
  }
  try {
    return await admin.auth().verifyIdToken(match[1]);
  } catch (e) {
    res.status(401).json({ error: "Unauthorized" });
    return null;
  }
}

async function callOpenAI(messages, temperature) {
  const key = getOpenAIKey();
  if (!key) {
    const err = new Error("Missing OpenAI key");
    err.code = "missing_key";
    throw err;
  }
  const body = { model: OPENAI_MODEL, messages };
  if (temperature !== undefined) body.temperature = temperature;
  const openaiRes = await axios.post("https://api.openai.com/v1/chat/completions", body, {
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
    timeout: 30000,
  });
  return (openaiRes.data?.choices?.[0]?.message?.content || "").trim();
}

// Hiba naplózása a szerveren, a kliens csak általános üzenetet kap (nem szivárog ki az OpenAI válasza).
function sendError(res, err, publicMessage, extra = {}) {
  const status = err.response?.status;
  console.error(publicMessage, err.code || "", status || "", err.response?.data || err.message);
  let code = 500;
  if (err.code === "missing_key") code = 500;
  else if (status === 429) code = 503; // pl. elfogyott a kredit / rate limit
  else if (status) code = 502;
  res.status(code).json({ error: publicMessage, ...extra });
}

function isNonEmptyString(v) {
  return typeof v === "string" && v.trim().length > 0;
}

exports.petpalChat = functions.https.onRequest(HTTP_OPTIONS, (req, res) => {
  return cors(req, res, async () => {
    if (!(await requireUser(req, res))) return;
    const userMessage = req.body?.message;
    if (!isNonEmptyString(userMessage) || userMessage.length > MAX_INPUT_LENGTH) {
      res.status(400).json({ error: "Missing or invalid 'message' field" });
      return;
    }
    try {
      const aiText = await callOpenAI([
        {
          role: "system",
          content:
            "You are a helpful assistant specialized in pet care and solving pet-related problems. Please answer only questions related to pet care. Answer in the language of the user.",
        },
        { role: "user", content: userMessage },
      ]);
      res.status(200).json({ reply: aiText });
    } catch (err) {
      sendError(res, err, "OpenAI request failed");
    }
  });
});

exports.categorizeTask = functions.https.onRequest(HTTP_OPTIONS, (req, res) => {
  return cors(req, res, async () => {
    if (!(await requireUser(req, res))) return;
    const description = req.body?.description;
    if (!isNonEmptyString(description) || description.length > MAX_INPUT_LENGTH) {
      res.status(400).json({ error: "Missing or invalid 'description' field" });
      return;
    }

    const prompt = `
You are a classifier for dog-care tasks.

You receive a short Hungarian or English description about a dog-related task.
Your job is to choose EXACTLY ONE category key from this list:

- walk: walking the dog, going for a walk, running, park walk, exercise outside
- vet: vet visit, vaccination, check-up, medical examination
- feeding: feeding the dog, giving food, breakfast/dinner, treats if it's mainly feeding
- watering: giving water, refilling water bowl
- grooming: bathing, brushing fur, nail cutting, grooming, hair trimming
- training: obedience training, trick training, school, learning commands
- play: playing with the dog, playing ball, tug of war, general playtime
- medication: giving medicine, drops, ointment, pills, ongoing treatment
- cleaning: washing dog bed, cleaning bowls, cleaning crate, cleaning dog items
- shopping: buying dog food, buying toys, buying accessories
- multi_pet: task that clearly involves multiple pets (e.g. walking all dogs)
- other_pet_related: dog-care related task that does not clearly fit the above categories
- not_understood: description is nonsense, unrelated, or cannot be interpreted (e.g. "afsfhjdasfsb")

Rules:
- Answer with ONLY the category key (e.g. walk, vet, not_understood).
- No extra text, no explanation.
- If the description looks random or not understandable, use "not_understood".

Description: ${JSON.stringify(description)}
`;

    try {
      const raw = await callOpenAI(
        [
          { role: "system", content: "You are a strict classifier. You answer with one category key only." },
          { role: "user", content: prompt },
        ],
        0
      );
      let category = raw.toLowerCase().replace(/["'`.\s]/g, "");
      if (!CATEGORY_KEYS.includes(category)) {
        console.warn("Model returned unknown category:", raw);
        category = "not_understood";
      }
      res.status(200).json({ category });
    } catch (err) {
      sendError(res, err, "OpenAI categorizeTask failed", { categoryFallback: "not_understood" });
    }
  });
});

exports.generatePetInfo = functions.https.onRequest(HTTP_OPTIONS, (req, res) => {
  return cors(req, res, async () => {
    if (!(await requireUser(req, res))) return;
    const { breed, petName } = req.body || {};
    if (!isNonEmptyString(breed) || breed.length > 100) {
      res.status(400).json({ error: "Missing 'breed' field" });
      return;
    }
    const name = isNonEmptyString(petName) ? petName.slice(0, 100) : "the dog";
    const prompt = `Create a detailed, engaging profile for a ${JSON.stringify(breed)} named ${JSON.stringify(name)}. Structure the response as a JSON object with the string fields: description, care_instructions, fun_fact. Language: English.`;
    try {
      const content = await callOpenAI(
        [
          { role: "system", content: "You are a helpful pet expert. Respond in pure JSON format." },
          { role: "user", content: prompt },
        ],
        0.7
      );
      const info = parseJsonFromModel(content);
      res.status(200).json({
        breedName: breed,
        petName: name,
        description: String(info.description || ""),
        care_instructions: String(info.care_instructions || ""),
        fun_fact: String(info.fun_fact || ""),
      });
    } catch (err) {
      sendError(res, err, "Failed to generate info");
    }
  });
});

exports.generateDailyTip = functions.https.onRequest(HTTP_OPTIONS, (req, res) => {
  return cors(req, res, async () => {
    if (!(await requireUser(req, res))) return;
    const { petName, recentTasks } = req.body || {};
    const tasks = Array.isArray(recentTasks)
      ? recentTasks.filter((t) => typeof t === "string").slice(0, 10).map((t) => t.slice(0, 200))
      : [];
    const tasksStr = tasks.length > 0 ? tasks.join(", ") : "no specific tasks recently";
    const name = isNonEmptyString(petName) ? petName.slice(0, 100) : "Buddy";
    const prompt = `Generate a daily care tip for dog ${JSON.stringify(name)}. Context (recent tasks): ${tasksStr}. One sentence.`;
    try {
      const tip = await callOpenAI(
        [
          { role: "system", content: "You are a friendly dog care companion." },
          { role: "user", content: prompt },
        ],
        0.7
      );
      res.status(200).json({ tip });
    } catch (err) {
      sendError(res, err, "Failed to generate tip");
    }
  });
});

// Proxy a Firebase Storage képekhez (CORS megkerülése weben)
exports.getStorageImage = functions.https.onRequest({ invoker: "public" }, (req, res) => {
  return cors(req, res, async () => {
    try {
      const filePath = req.query.path;
      if (!filePath) {
        res.status(400).send("Missing path");
        return;
      }
      if (!isAllowedImagePath(filePath)) {
        res.status(403).send("Forbidden");
        return;
      }

      const bucket = admin.storage().bucket();
      const file = bucket.file(filePath);

      const [exists] = await file.exists();
      if (!exists) {
        res.status(404).send("File not found");
        return;
      }

      res.set("Cache-Control", "public, max-age=31536000, s-maxage=31536000");

      const readStream = file.createReadStream();
      readStream.on("error", (err) => {
        console.error("Stream error:", err);
        res.status(500).end();
      });
      readStream.pipe(res);
    } catch (error) {
      console.error("Proxy error:", error);
      res.status(500).send("Internal Server Error");
    }
  });
});

