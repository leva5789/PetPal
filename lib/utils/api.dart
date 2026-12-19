import 'package:firebase_auth/firebase_auth.dart';

/// A Cloud Functions végpontok címei.
class PetPalApi {
  static const String chatUrl = 'https://petpalchat-md6ydt4via-uc.a.run.app';
  static const String categorizeUrl =
      'https://categorizetask-md6ydt4via-uc.a.run.app';
  static const String petInfoUrl =
      'https://generatepetinfo-md6ydt4via-uc.a.run.app';
  static const String dailyTipUrl =
      'https://generatedailytip-md6ydt4via-uc.a.run.app';
  static const String storageProxyUrl =
      'https://getstorageimage-md6ydt4via-uc.a.run.app';

  /// JSON fejlécek a bejelentkezett felhasználó Firebase ID tokenjével.
  /// A szerver ezzel ellenőrzi, hogy csak a PetPal felhasználói hívhassák az AI-t.
  static Future<Map<String, String>> authHeaders() async {
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=UTF-8',
    };
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token != null) headers['Authorization'] = 'Bearer $token';
    return headers;
  }
}

/// Firebase Storage letöltési URL-e-e (ezeket lehet refFromURL-lel törölni).
bool isFirebaseStorageUrl(String? url) =>
    url != null &&
    (url.contains('firebasestorage.googleapis.com') ||
        url.contains('.firebasestorage.app') ||
        url.startsWith('gs://'));

const String defaultPetImageUrl =
    'https://images.unsplash.com/photo-1543466835-00a7907e9de1?auto=format&fit=crop&q=80&w=1000';
