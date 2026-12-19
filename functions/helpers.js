// Tiszta segédfüggvények (unit-tesztelhetők Firebase nélkül)

function parseJsonFromModel(text) {
  const cleaned = text.replace(/```json/gi, "").replace(/```/g, "").trim();
  try {
    return JSON.parse(cleaned);
  } catch (_) {
    const start = cleaned.indexOf("{");
    const end = cleaned.lastIndexOf("}");
    if (start >= 0 && end > start) return JSON.parse(cleaned.slice(start, end + 1));
    throw new Error("Model did not return JSON");
  }
}

// Csak ezekből a mappákból szolgálunk ki képet a proxyn keresztül.
const ALLOWED_IMAGE_PREFIXES = ["milestone_images/", "pet_images/"];

function isAllowedImagePath(p) {
  if (typeof p !== "string" || p.length > 500) return false;
  if (p.includes("..") || p.includes("\\") || p.startsWith("/")) return false;
  return ALLOWED_IMAGE_PREFIXES.some((prefix) => p.startsWith(prefix));
}

module.exports = { parseJsonFromModel, isAllowedImagePath, ALLOWED_IMAGE_PREFIXES };
