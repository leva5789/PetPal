import 'dart:typed_data';

/// Nem webes platformon (Android/iOS) a böngészős letöltés nem érhető el.
/// Visszatérési érték: sikerült-e a letöltés.
bool downloadBytes(Uint8List bytes, String fileName, String mimeType) => false;
