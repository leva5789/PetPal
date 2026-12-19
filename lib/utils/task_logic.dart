// Tiszta (Firebase-független) logika a feladatokhoz, hogy unit-tesztelhető legyen.
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// Az AI kategorizáló (Cloud Function `categorizeTask`) által visszaadott
/// kulcsokból XP jutalmat számol. A régi kliens kategóriákat
/// (food / activity / health) is kezeli a visszafelé kompatibilitás miatt.
int xpForCategory(String category) {
  switch (category.toLowerCase().trim()) {
    case 'vet':
    case 'medication':
    case 'health':
      return 100;
    case 'walk':
    case 'play':
    case 'training':
    case 'multi_pet':
    case 'activity':
      return 50;
    case 'feeding':
    case 'watering':
    case 'food':
      return 10;
    default:
      return 20;
  }
}

/// Ha az AI nem érti a leírást (vagy nem elérhető), kulcsszavak alapján
/// próbál kategóriát adni. Ha semmi sem illik, az eredeti kategóriát adja vissza.
String fallbackCategory(String category, String description) {
  final clean = category.toLowerCase().trim();
  if (clean != 'not_understood' &&
      clean != 'other' &&
      clean != 'other_pet_related' &&
      clean.isNotEmpty) {
    return clean;
  }
  final d = description.toLowerCase();
  bool any(List<String> words) => words.any(d.contains);
  if (any(['orvos', 'oltás', 'gyógyszer', 'vet', 'vaccin', 'medic'])) {
    return 'vet';
  }
  if (any(['séta', 'sétál', 'walk', 'futás', 'run'])) return 'walk';
  if (any(['játék', 'játsz', 'play'])) return 'play';
  if (any(['etet', 'food', 'táp', 'feed', 'reggeli', 'vacsora'])) {
    return 'feeding';
  }
  if (any(['víz', 'itat', 'water'])) return 'watering';
  if (any(['fürd', 'fésül', 'karom', 'groom', 'bath', 'brush'])) {
    return 'grooming';
  }
  return clean.isEmpty ? 'not_understood' : clean;
}

/// Feladat dátumát olvassa ki bármilyen tárolt formátumból
/// (Timestamp, DateTime, 'yyyy-MM-dd' vagy ISO szöveg). Hibás értékre null.
DateTime? parseTaskDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value.trim());
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  return null;
}

/// XP mező biztonságos olvasása (int vagy double is lehet Firestore-ban).
int parseXp(dynamic value, {int fallback = 20}) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class AddTaskCommand {
  final String description;
  final DateTime date;
  final String petName;

  const AddTaskCommand(this.description, this.date, this.petName);
}

/// A chat `/addtask [leírás] [dátum] [kisállat neve]` parancsát értelmezi.
/// A dátum lehet `yyyy-MM-dd`, `yyyy-MM-ddTHH:mm`, `ma`/`today` vagy `holnap`/`tomorrow`.
/// Hibás formátum esetén null-t ad.
AddTaskCommand? parseAddTaskCommand(String input, {DateTime? now}) {
  final text = input.trim();
  if (!text.startsWith('/addtask')) return null;
  final parts = text
      .substring('/addtask'.length)
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length < 3) return null;

  final petName = parts.last;
  final dateStr = parts[parts.length - 2].toLowerCase();
  final description = parts.sublist(0, parts.length - 2).join(' ');

  final base = now ?? DateTime.now();
  DateTime? date;
  if (dateStr == 'ma' || dateStr == 'today') {
    date = DateTime(base.year, base.month, base.day, 12);
  } else if (dateStr == 'holnap' || dateStr == 'tomorrow') {
    date = DateTime(base.year, base.month, base.day + 1, 12);
  } else if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateStr)) {
    final d = DateTime.tryParse(dateStr);
    if (d != null) date = DateTime(d.year, d.month, d.day, 12);
  } else {
    date = DateTime.tryParse(dateStr);
  }
  if (date == null || description.isEmpty) return null;
  return AddTaskCommand(description, date, petName);
}
