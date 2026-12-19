// Unit tesztek a Firebase-független logikára.
// Futtatás: flutter test
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:petpal/app_toast.dart';
import 'package:petpal/utils/api.dart';
import 'package:petpal/utils/task_logic.dart';

void main() {
  group('xpForCategory', () {
    test('az AI kategóriák XP-je', () {
      expect(xpForCategory('vet'), 100);
      expect(xpForCategory('medication'), 100);
      expect(xpForCategory('walk'), 50);
      expect(xpForCategory('play'), 50);
      expect(xpForCategory('training'), 50);
      expect(xpForCategory('feeding'), 10);
      expect(xpForCategory('watering'), 10);
      expect(xpForCategory('grooming'), 20);
      expect(xpForCategory('not_understood'), 20);
    });
    test('régi kategóriák is működnek', () {
      expect(xpForCategory('health'), 100);
      expect(xpForCategory('activity'), 50);
      expect(xpForCategory('food'), 10);
      expect(xpForCategory(' WALK '), 50);
    });
  });

  group('fallbackCategory', () {
    test('ismert AI kategóriát nem írja felül', () {
      expect(fallbackCategory('grooming', 'séta a parkban'), 'grooming');
    });
    test('not_understood esetén kulcsszavak alapján dönt', () {
      expect(fallbackCategory('not_understood', 'Esti séta'), 'walk');
      expect(fallbackCategory('not_understood', 'Oltás az orvosnál'), 'vet');
      expect(fallbackCategory('not_understood', 'Etetés reggel'), 'feeding');
      expect(fallbackCategory('other_pet_related', 'Fürdetés'), 'grooming');
      expect(fallbackCategory('not_understood', 'xyz'), 'not_understood');
    });
  });

  group('parseTaskDate', () {
    test('különböző formátumok', () {
      final d = DateTime(2026, 12, 19, 10, 30);
      expect(parseTaskDate(Timestamp.fromDate(d)), d);
      expect(parseTaskDate(d), d);
      expect(parseTaskDate('2026-12-19'), DateTime(2026, 12, 19));
      expect(parseTaskDate('nem dátum'), isNull);
      expect(parseTaskDate(null), isNull);
      expect(parseTaskDate(42.5), isNull);
    });
  });

  test('parseXp', () {
    expect(parseXp(50), 50);
    expect(parseXp(50.0), 50);
    expect(parseXp('30'), 30);
    expect(parseXp(null), 20);
    expect(parseXp(null, fallback: 0), 0);
  });

  group('parseAddTaskCommand', () {
    final now = DateTime(2026, 12, 19, 9);
    test('helyes parancs', () {
      final c = parseAddTaskCommand('/addtask Esti séta a parkban 2026-12-20 Bodri',
          now: now)!;
      expect(c.description, 'Esti séta a parkban');
      expect(c.date, DateTime(2026, 12, 20, 12));
      expect(c.petName, 'Bodri');
    });
    test('ma / holnap', () {
      expect(parseAddTaskCommand('/addtask Etetés ma Bodri', now: now)!.date,
          DateTime(2026, 12, 19, 12));
      expect(
          parseAddTaskCommand('/addtask Etetés holnap Bodri', now: now)!.date,
          DateTime(2026, 12, 20, 12));
    });
    test('hibás formátum', () {
      expect(parseAddTaskCommand('/addtask Bodri', now: now), isNull);
      expect(parseAddTaskCommand('/addtask séta tegnapelőtt Bodri', now: now),
          isNull);
      expect(parseAddTaskCommand('szia', now: now), isNull);
    });
    test('többszörös szóköz', () {
      final c = parseAddTaskCommand('/addtask   séta   ma   Bodri', now: now)!;
      expect(c.description, 'séta');
      expect(c.petName, 'Bodri');
    });
  });

  test('isSameDay', () {
    expect(isSameDay(DateTime(2026, 1, 1, 1), DateTime(2026, 1, 1, 23)), isTrue);
    expect(isSameDay(DateTime(2026, 1, 1), DateTime(2026, 1, 2)), isFalse);
  });

  test('isFirebaseStorageUrl', () {
    expect(
        isFirebaseStorageUrl(
            'https://firebasestorage.googleapis.com/v0/b/x/o/pet_images%2Fa.jpg?alt=media'),
        isTrue);
    expect(isFirebaseStorageUrl('https://images.unsplash.com/x.jpg'), isFalse);
    expect(isFirebaseStorageUrl(null), isFalse);
  });

  test('AppToast.getAuthErrorMessage', () {
    expect(
        AppToast.getAuthErrorMessage(
            FirebaseAuthException(code: 'invalid-credential')),
        'Incorrect email or password');
    expect(
        AppToast.getAuthErrorMessage(
            Exception('[firebase_auth/email-already-in-use] already used')),
        'An account already exists with this email');
    expect(AppToast.getAuthErrorMessage(Exception('boom')),
        'Something went wrong. Please try again');
  });
}
